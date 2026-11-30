#!/usr/bin/env python3
import argparse
import os
import re
import subprocess
import sys

TEXT_LINE = re.compile(r"^([0-9a-fA-F]{16}) \(__TEXT,__text\)[^(]*\((.*)$")

PRIORITY = [
    "main",
    "App",
    "AppDelegate",
    "LaunchScreenView",
    "TabbarView",
    "TabEnum",
    "TabOrderStore",
    "TabRouter",
    "ThemeManager",
    "AppTheme",
    "TabBarStyleManager",
    "LanguageManager",
    "AppStore",
    "SettingsView",
    "SettingsSection",
    "SettingsSoftBadge",
    "AppCache",
    "AppImagePipeline",
    "AsyncRasterizer",
    "PixelBufferBitmap",
    "FrameCommitScheduler",
    "AsyncArtworkImage",
    "ArtworkView",
    "LayerTransactionOptimizer",
    "AppRenderOptimizer",
    "AppQoS",
    "RasterSpec",
    "AppFontResolver",
    "AppFont",
    "AppCorner",
    "CrashLogger",
    "MetricKitMonitor",
    "SoundEffects",
    "AppPrewarmer",
    "AppRouting",
    "AppDeepLink",
    "GlassStyle",
    "GlassSkin",
    "GlassSurface",
    "GlassGlossOverlay",
    "LiquidGlassBackdrop",
    "GlassBackdropLayer",
    "LiquidGlassSurfaceModifier",
    "LiquidGlassTheme",
    "HDRColor",
    "Color",
    "ThemeColor",
]

HOT_KEYWORDS = [
    ("4body", 900),
    ("4init", 820),
    ("ACycfC", 800),
    ("Ma", 720),
    ("vg", 640),
    ("13_themeManager", 600),
    ("10$observation", 560),
    ("13configuration", 520),
    ("13defaultValues", 500),
    ("4main", 480),
]

COLD_KEYWORDS = [
    ("20_Previews", -4000),
    ("7preview", -3000),
    ("9debugMenu", -2000),
    ("8selftest", -2000),
    ("6SELFTEST", -2000),
]


def symbol_lines(binary):
    out = subprocess.run(["nm", "-nm", binary], capture_output=True, text=True)
    if out.returncode != 0:
        sys.stderr.write(out.stderr)
        raise SystemExit(1)
    for line in out.stdout.splitlines():
        if "(__TEXT,__text)" not in line:
            continue
        body = line.split("(__TEXT,__text)", 1)[1].strip()
        parts = body.split(" ")
        name = parts[-1].strip()
        if not name.startswith("_"):
            continue
        yield name


def score(name):
    total = 0
    for index, type_name in enumerate(PRIORITY):
        needle = "_$s3APP%d%s" % (len(type_name), type_name)
        if needle in name:
            total += (len(PRIORITY) - index) * 10000
            break
    for keyword, weight in HOT_KEYWORDS:
        if keyword in name:
            total += weight
            break
    for keyword, weight in COLD_KEYWORDS:
        if keyword in name:
            total += weight
            break
    if "_$s3APP" in name:
        total += 200
    if total < 0:
        return 0
    return total


def main():
    parser = argparse.ArgumentParser()
    parser.add_argument("--binary", required=True)
    parser.add_argument("--out", required=True)
    parser.add_argument("--limit", type=int, default=6000)
    parser.add_argument("--per-type", type=int, default=900)
    args = parser.parse_args()

    if not os.path.exists(args.binary):
        raise SystemExit("binary not found: " + args.binary)

    scored = []
    has_main = False
    for name in symbol_lines(args.binary):
        if name == "_main":
            has_main = True
        value = score(name)
        if value > 0:
            scored.append((value, name))

    scored.sort(key=lambda item: (-item[0], item[1]))

    per_type = {}
    selected = []
    for value, name in scored:
        key = name
        for type_name in PRIORITY:
            if "_$s3APP%d%s" % (len(type_name), type_name) in name:
                key = type_name
                break
        used = per_type.get(key, 0)
        if used >= args.per_type:
            continue
        per_type[key] = used + 1
        selected.append(name)
        if len(selected) >= args.limit:
            break

    if has_main:
        selected = ["_main"] + [s for s in selected if s != "_main"]

    with open(args.out, "w") as handle:
        handle.write("\n".join(selected))
        handle.write("\n")

    stats = ", ".join("%s=%d" % (k, v) for k, v in sorted(per_type.items(), key=lambda i: -i[1])[:12])
    print("order file: %s" % args.out)
    print("symbols: %d / candidates: %d" % (len(selected), len(scored)))
    print("top types: %s" % stats)


if __name__ == "__main__":
    main()
