#!/usr/bin/env python3
import argparse
import os
import re
import sys

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
SOURCE = os.path.join(ROOT, "APP", "Resources")
TARGET = os.path.join(ROOT, "APPWidget", "Resources")
ENTRY = re.compile(r'^"((?:[^"\\]|\\.)*)"\s*=\s*"((?:[^"\\]|\\.)*)"\s*;\s*$')
KEYS = [
    "tab_downloads",
    "tab_sign",
    "tab_decrypt",
    "tab_search",
    "tab_testflight",
    "tab_settings",
    "storage",
    "widget_quick_launch_name",
    "widget_quick_launch_desc",
    "widget_storage_desc",
    "widget_storage_available",
    "widget_storage_used",
    "widget_entries_unit",
    "widget_activity_stale",
    "widget_open",
    "widget_cancel",
    "widget_pause",
    "widget_resume",
    "widget_retry",
]


def read_table(path):
    table = {}
    with open(path, encoding="utf-8-sig") as handle:
        for line in handle:
            match = ENTRY.match(line.rstrip("\n"))
            if match:
                table[match.group(1)] = match.group(2)
    return table


def render(table, language):
    missing = [key for key in KEYS if key not in table]
    if missing:
        raise SystemExit(f"{language}: Localizable.strings lacks {', '.join(missing)}")
    return "".join(f'"{key}" = "{table[key]}";\n' for key in KEYS)


def main():
    parser = argparse.ArgumentParser()
    parser.add_argument("--check", action="store_true")
    args = parser.parse_args()

    stale = []
    count = 0
    for name in sorted(os.listdir(SOURCE)):
        folder = os.path.join(SOURCE, name)
        if not name.endswith(".lproj") or not os.path.isdir(folder):
            continue
        count += 1
        output = render(read_table(os.path.join(folder, "Localizable.strings")), name[:-6]).encode("utf-8")
        path = os.path.join(TARGET, name, "Localizable.strings")
        if args.check:
            if not os.path.isfile(path) or open(path, "rb").read() != output:
                stale.append(name[:-6])
        else:
            os.makedirs(os.path.dirname(path), exist_ok=True)
            with open(path, "wb") as handle:
                handle.write(output)
    if args.check and stale:
        raise SystemExit("widget strings out of date for " + ", ".join(stale) + " (run make l10n-widget)")
    print(f"widget strings: {len(KEYS)} keys x {count} languages" + (" in sync" if args.check else " written"))


if __name__ == "__main__":
    main()
