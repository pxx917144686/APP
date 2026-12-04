#!/bin/sh
# IPAInspector 宿主侧回归：生成合成 IPA → 编译 → 跑断言
# 用法: ./run.sh [真实.ipa...]   （额外参数只做只读摘要，用于看耗时和结果）
set -eu

DIR=$(cd "$(dirname "$0")" && pwd)
ROOT=$(cd "$DIR/../.." && pwd)
BUILD="$DIR/.build"
TMP="$BUILD/tmp"
MOD="$BUILD/mod"

rm -rf "$TMP"
mkdir -p "$BUILD" "$TMP" "$MOD"

python3 -I - "$TMP" <<'PY'
import json, os, plistlib, random, shutil, struct, sys, zipfile, zlib
from datetime import datetime

root = sys.argv[1]
random.seed(7)

def png(width, height, rgb, note=b""):
    def chunk(kind, body):
        return struct.pack(">I", len(body)) + kind + body + struct.pack(">I", zlib.crc32(kind + body) & 0xFFFFFFFF)
    rows = b"".join(b"\x00" + bytes(rgb) * width for _ in range(height))
    body = b"\x89PNG\r\n\x1a\n" + chunk(b"IHDR", struct.pack(">IIBBBBB", width, height, 8, 2, 0, 0, 0))
    if note:
        body += chunk(b"tEXt", b"Comment\0" + note)
    return body + chunk(b"IDAT", zlib.compress(rows)) + chunk(b"IEND", b"")

def version(text):
    major, minor, patch = (int(part) for part in (text.split(".") + ["0", "0"])[:3])
    return major << 16 | minor << 8 | patch

def macho(crypt=None, build=None, version_min=None, libs=(), tail=4096, cpu=(0x0100000C, 0)):
    commands = []
    if crypt is not None:
        commands.append(struct.pack("<IIIIII", 0x2C, 24, crypt[0], crypt[1], crypt[2], 0))
    if build is not None:
        commands.append(struct.pack("<IIIIII", 0x32, 24, 2, version(build[0]), version(build[1]), 0))
    if version_min is not None:
        commands.append(struct.pack("<IIIII", 0x25, 20, version(version_min[0]), version(version_min[1]), 0))
    for command, name in libs:
        label = name.encode() + b"\0"
        label += b"\0" * (-len(label) % 8)
        commands.append(struct.pack("<IIIIII", command, 24 + len(label), 24, 0, 0, 0) + label)
    body = b"".join(commands)
    # mach_header_64: magic, cputype, cpusubtype, filetype, ncmds, sizeofcmds, flags, reserved
    header = struct.pack("<IiiIIIII", 0xFEEDFACF, cpu[0], cpu[1], 2, len(commands), len(body), 0, 0)
    return header + body + random.randbytes(tail)

def fat(slices, far_from=None):
    # slices: [(bytes, cputype, cpusubtype)]; far_from 把该切片推到 3MB 处，越过 1MB 预览窗口
    offset = 0x4000
    layout = []
    for index, (blob, cputype, cpusubtype) in enumerate(slices):
        if far_from == index:
            offset = 0x4000 + 3 * 1024 * 1024
        layout.append((offset, blob, cputype, cpusubtype))
        offset += len(blob)
    data = bytearray(layout[-1][0] + len(layout[-1][1]))
    for offset, blob, _, _ in layout:
        data[offset:offset + len(blob)] = blob
    table = struct.pack(">II", 0xBEBAFECA, len(layout))
    for offset, blob, cputype, cpusubtype in layout:
        table += struct.pack(">IIIII", cputype, cpusubtype, offset, len(blob), 14)
    return table + bytes(data[len(table):])

DEFLATED, STORED = zipfile.ZIP_DEFLATED, zipfile.ZIP_STORED

def write(path, entries, directories=()):
    with zipfile.ZipFile(path, "w") as archive:
        for name in directories:
            info = zipfile.ZipInfo(name, (2026, 1, 1, 0, 0, 0))
            info.external_attr = (0o40755 << 16) | 0x10
            info.compress_type = STORED
            archive.writestr(info, b"")
        for name, data, method in entries:
            info = zipfile.ZipInfo(name, (2026, 1, 1, 0, 0, 0))
            info.external_attr = 0o100644 << 16
            info.compress_type = method
            archive.writestr(info, data)

def summary(path, entries, prefix, icon):
    return {
        "fileCount": sum(1 for name, _, _ in entries if name.startswith(prefix)),
        "totalSize": sum(len(data) for name, data, _ in entries if name.startswith(prefix)),
        "ipaSize": os.path.getsize(path),
        "icon": icon,
    }

x86 = (0x01000007, 3)

# --- main.ipa: 图标键、加密、fat 远切片、弱链接、描述文件、目录项之外的杂项 ---
app = "Payload/App.app/"
icons = {
    "CFBundleIcons": {"CFBundlePrimaryIcon": {"CFBundleIconFiles": ["AppIcon60x60"], "CFBundleIconName": "AppIcon"}},
    "CFBundleIcons~ipad": {"CFBundlePrimaryIcon": {"CFBundleIconFiles": ["AppIcon60x60", "AppIcon76x76"], "CFBundleIconName": "AppIcon"}},
}
info = {
    "CFBundleDisplayName": "Display App", "CFBundleName": "Inner Name", "CFBundleIdentifier": "com.example.app",
    "CFBundleShortVersionString": "1.2.3", "CFBundleVersion": "456", "MinimumOSVersion": "16.0",
    "UIDeviceFamily": [1, 2], "CFBundleExecutable": "App", **icons,
}
profile = plistlib.dumps({
    "Name": "Synthetic Profile", "TeamIdentifier": ["TEAM1234"], "TeamName": "Example Team",
    "ExpirationDate": datetime(2027, 1, 1),
    "ProvisionedDevices": ["00008010-0001", "00008110-0002"],
    "Entitlements": {
        "com.apple.security.application-groups": ["group.com.example"],
        "get-task-allow": False,
        "team-identifier": "TEAM1234",
    },
})
ipad = png(152, 152, (30, 30, 200), b"x" * 2048)
main_entries = [
    ("iTunesMetadata.plist", plistlib.dumps({"itemName": "Display App", "itemId": 123}), DEFLATED),
    (app + "Info.plist", plistlib.dumps(info), DEFLATED),
    (app + "AppIcon60x60@2x.png", png(120, 120, (200, 30, 30)), DEFLATED),
    (app + "AppIcon76x76@2x~ipad.png", ipad, DEFLATED),
    (app + "App", macho(crypt=(16384, 32768, 1), build=("16.0", "18.0"), libs=[
        (0xC, "/usr/lib/libSystem.B.dylib"),
        (0xC, "@rpath/Foo.framework/Foo"),
        (0x80000018, "/System/Library/Frameworks/WebKit.framework/WebKit"),
    ], tail=300_000), DEFLATED),
    (app + "Assets.car", random.randbytes(1000), DEFLATED),
    (app + "notreally", macho(tail=0), STORED),
    (app + "classfile", b"\xca\xfe\xba\xbe\x00\x00\x00\x34" + random.randbytes(200), STORED),
    (app + "embedded.mobileprovision", b"\x30\x82\x01\x00cms" + profile + b"\x00\x00\x02", DEFLATED),
    (app + "SC_Info/App.sinf", random.randbytes(64), STORED),
    (app + "Frameworks/Foo.framework/Info.plist", plistlib.dumps({"CFBundleIdentifier": "com.example.foo"}), DEFLATED),
    (app + "Frameworks/Foo.framework/Foo", macho(build=("15.0", "18.0"), tail=100_000), DEFLATED),
    (app + "Frameworks/Fat.framework/Fat", fat([
        (macho(build=("15.0", "18.0"), tail=8192), 0x0100000C, 0),
        (macho(crypt=(16384, 32768, 1), build=("15.0", "18.0"), cpu=x86, tail=8192), x86[0], x86[1]),
    ], far_from=1), DEFLATED),
    (app + "Frameworks/Legacy.dylib", macho(version_min=("15.0.1", "18.0"), tail=20_000), STORED),
    (app + "PlugIns/Share.appex/Info.plist", plistlib.dumps({"CFBundleIdentifier": "com.example.app.share", "CFBundleExecutable": "Share"}), DEFLATED),
    (app + "PlugIns/Share.appex/Share", macho(crypt=(16384, 32768, 1), build=("16.0", "18.0"), tail=200_000), STORED),
]
write(os.path.join(root, "main.ipa"), main_entries)
shutil.copyfile(os.path.join(root, "main.ipa"), os.path.join(root, "main-cut.ipa"))

# --- nomins.ipa: 没有 MinimumOSVersion → 读 load command；旧式图标键；二进制 plist；含目录项；fat 主程序 ---
bare = "Payload/Bare.app/"
icon2x = png(120, 120, (10, 200, 10))
plain_info = {
    "CFBundleIdentifier": "com.example.bare", "CFBundleShortVersionString": "0.9", "CFBundleVersion": "1",
    "CFBundleName": "Inner Name", "CFBundleExecutable": "Bare", "UIDeviceFamily": [1], "CFBundleIconFiles": ["Icon"],
}
nomins_entries = [
    (bare + "Info.plist", plistlib.dumps(plain_info, fmt=plistlib.FMT_BINARY), DEFLATED),
    (bare + "Icon@2x.png", icon2x, DEFLATED),
    (bare + "Bare", fat([
        (macho(build=("17.4.2", "18.0"), tail=8192), 0x0100000C, 0),
        (macho(build=("17.4.2", "18.0"), cpu=x86, tail=8192), x86[0], x86[1]),
    ]), STORED),
    (bare + "Frameworks/Lib.dylib", macho(version_min=("15.0.1", "18.0"), tail=20_000), DEFLATED),
]
write(os.path.join(root, "nomins.ipa"), nomins_entries, directories=["Payload/", bare, bare + "Frameworks/"])

# --- bare.ipa: 没有任何名称 → 回退到 .app 目录名 ---
bare_entries = [
    (bare + "Info.plist", plistlib.dumps({"CFBundleIdentifier": "com.example.plain", "CFBundleExecutable": "Bare"}), DEFLATED),
    (bare + "Bare", macho(tail=65536), DEFLATED),
]
write(os.path.join(root, "bare.ipa"), bare_entries)

# --- nopayload.ipa: 不是 IPA ---
write(os.path.join(root, "nopayload.ipa"), [("readme.txt", b"hello", DEFLATED)])

open(os.path.join(root, "ipad.png"), "wb").write(ipad)
open(os.path.join(root, "icon2x.png"), "wb").write(icon2x)
expect = {
    "main.ipa": summary(os.path.join(root, "main.ipa"), main_entries, app, "ipad.png"),
    "nomins.ipa": summary(os.path.join(root, "nomins.ipa"), nomins_entries, bare, "icon2x.png"),
    "bare.ipa": summary(os.path.join(root, "bare.ipa"), bare_entries, bare, None),
}
with open(os.path.join(root, "expect.json"), "w") as handle:
    json.dump(expect, handle)
PY

swiftc -O -emit-module -emit-library -module-name ZIPFoundation \
    -emit-module-path "$MOD/ZIPFoundation.swiftmodule" \
    -o "$MOD/libZIPFoundation.dylib" \
    "$ROOT"/Vendor/ZIPFoundation/Sources/ZIPFoundation/*.swift

swiftc -O -parse-as-library -I "$MOD" -L "$MOD" -lZIPFoundation -o "$BUILD/inspecttest" \
    "$DIR/main.swift" \
    "$ROOT/APP/Services/Decrypt/IPAInspector.swift" \
    "$ROOT/APP/Services/Decrypt/MachOPrefix.swift" \
    "$ROOT/APP/Services/Download/ZipArchive.swift"

DYLD_LIBRARY_PATH="$MOD" "$BUILD/inspecttest" "$TMP" "$TMP/expect.json" "$@"
