#!/usr/bin/env python3
import argparse
import pathlib
import subprocess
import sys


def load_profdata(profdata):
    proc = subprocess.run(
        ["xcrun", "llvm-profdata", "show", "--all-functions", "--counts", str(profdata)],
        capture_output=True,
        text=True,
    )
    if proc.returncode != 0:
        sys.exit("llvm-profdata failed: " + proc.stderr.strip())

    counts = {}
    current = None
    for line in proc.stdout.splitlines():
        stripped = line.strip()
        if stripped.startswith("Function count:"):
            if current is not None:
                try:
                    counts[current] = int(stripped.split(":", 1)[1].strip())
                except ValueError:
                    pass
            continue
        if line.startswith("  ") and not line.startswith("    ") and stripped.endswith(":") and ":" in stripped:
            current = stripped[:-1].rsplit(":", 1)[-1]
    return counts


def load_defined_symbols(binary):
    proc = subprocess.run(["nm", "-n", str(binary)], capture_output=True, text=True)
    if proc.returncode != 0:
        sys.exit("nm failed: " + proc.stderr.strip())
    defined = set()
    for line in proc.stdout.splitlines():
        parts = line.split()
        if len(parts) >= 3 and parts[-2] in {"T", "t", "D", "d", "S", "s"}:
            defined.add(parts[-1])
    return defined


def load_order(path):
    if not path or not path.exists():
        return []
    out = []
    for line in path.read_text().splitlines():
        name = line.strip()
        if name and not name.startswith("#"):
            out.append(name)
    return out


def main():
    parser = argparse.ArgumentParser()
    parser.add_argument("profdata", type=pathlib.Path)
    parser.add_argument("-o", "--output", type=pathlib.Path, default=pathlib.Path("app.order"))
    parser.add_argument("-b", "--binary", type=pathlib.Path)
    parser.add_argument("-m", "--merge", type=pathlib.Path)
    parser.add_argument("-l", "--limit", type=int, default=6000)
    args = parser.parse_args()

    counts = load_profdata(args.profdata)
    if not counts:
        sys.exit("no function counts found in profdata")

    ranked = sorted(counts.items(), key=lambda kv: (-kv[1], kv[0]))
    measured = ["_" + name for name, _ in ranked]

    tail = load_order(args.merge) if args.merge else []
    seen = set(measured)
    merged = list(measured)
    for name in tail:
        if name not in seen:
            seen.add(name)
            merged.append(name)

    dropped = 0
    if args.binary:
        defined = load_defined_symbols(args.binary)
        kept = [s for s in merged if s in defined]
        dropped = len(merged) - len(kept)
        merged = kept

    if args.limit:
        merged = merged[: args.limit]

    args.output.write_text("\n".join(merged) + "\n")
    print(f"measured: {len(measured)}  merged: {len(merged)}  not in binary: {dropped}")
    print(f"wrote {args.output}")


if __name__ == "__main__":
    main()
