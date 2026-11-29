#!/usr/bin/env python3
import re
import sys
from pathlib import Path

PROJECT = Path("APP.xcodeproj/project.pbxproj")

HEADER = re.compile(
    r'^\s*[0-9A-Za-z]{24} /\* (XCRemoteSwiftPackageReference|XCLocalSwiftPackageReference) "([^"]+)" \*/ = \{'
)


def identity(location):
    tail = location.rstrip("/").split("/")[-1]
    if tail.endswith(".git"):
        tail = tail[: -len(".git")]
    return tail.lower()


def parse(lines):
    entries = []
    current = None
    depth = 0
    for number, line in enumerate(lines, 1):
        if current is None:
            match = HEADER.match(line)
            if not match:
                continue
            current = {"label": match.group(2), "line": number, "url": None, "path": None, "req": "local"}
            depth = 0
        depth += line.count("{") - line.count("}")
        if not current["url"] and not current["path"]:
            match = re.search(r'repositoryURL = "([^"]+)"', line)
            if match:
                current["url"] = match.group(1)
            match = re.search(r'relativePath = "?([^";]+)"?;', line)
            if match:
                current["path"] = match.group(1).strip()
        kind = re.search(r'\bkind = (\w+);', line)
        if kind:
            current["req_kind"] = kind.group(1)
        value = re.search(r'\b(?:minimumVersion|version|branch|revision) = "?([^";]+)"?;', line)
        if value:
            current["req_value"] = value.group(1).strip()
        if current.get("req_kind") and current.get("req_value"):
            current["req"] = f"{current['req_kind']} {current['req_value']}"
        if depth <= 0:
            entries.append(current)
            current = None
    return entries


def main():
    lines = PROJECT.read_text(encoding="utf-8").splitlines()
    entries = parse(lines)

    groups = {}
    for entry in entries:
        location = entry["url"] or entry["path"] or entry["label"]
        groups.setdefault(identity(location), []).append((location, entry["req"], entry["line"]))

    duplicates = {key: value for key, value in groups.items() if len(value) > 1}
    if duplicates:
        for key, value in sorted(duplicates.items()):
            detail = "，".join(f"{loc}（{req}，第 {line} 行）" for loc, req, line in value)
            print(f"::error file={PROJECT}::{key} 被声明了 {len(value)} 次：{detail}")
        print("同一仓库只能保留一条 SwiftPM 引用，版本范围冲突会导致依赖无法解析。")
        return 1

    for key, value in sorted(groups.items()):
        location, req, _ = value[0]
        print(f"{key:24} {req:34} {location}")
    print(f"package references ok ({len(groups)} unique)")
    return 0


if __name__ == "__main__":
    sys.exit(main())
