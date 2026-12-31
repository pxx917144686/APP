#!/usr/bin/env python3
import plistlib
import re
import shutil
import subprocess
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
RESOURCES = ROOT / "APP" / "Resources"
SOURCE_DIRS = ["APP", "APPWidget"]
SOURCE_EXTS = {".swift", ".m", ".mm", ".h"}
SKIP_DIRS = {"Vendor", "build", ".build", "DerivedData", "Pods", "SourcePackages", ".git"}
TABLES = ["Localizable", "InfoPlist"]
SOURCE_LANG = "en"
KEY_LABELS = {"titleKey", "subtitleKey", "displayNameKey", "authorKey", "hintKey", "nameKey", "labelKey", "textKey", "messageKey"}

ENTRY = re.compile(r'^"((?:[^"\\]|\\.)*)"\s*=\s*"((?:[^"\\]|\\.)*)"\s*;\s*$')
LITERAL = r'"((?:[^"\\\n]|\\.)*)"'
DIRECT = [
    re.compile(LITERAL + r'\s*\.\s*localized\b'),
    re.compile(r'LanguageManager\s*\.\s*localized\s*\(\s*' + LITERAL),
    re.compile(r'NSLocalizedString\s*\(\s*(?:key:\s*)?' + LITERAL + r'\s*,\s*comment'),
    re.compile(r'String\s*\(\s*localized:\s*' + LITERAL),
]
GROUP_LOCALIZED = re.compile(r'\(((?:[^()"\\]|\\.|"[^"\\]*")*)\)\s*\.\s*localized\b')
KEY_ARG = re.compile(r'(?<![\w.])(\w*(?:Key|Keys|key|keys))\s*[:=]\s*' + LITERAL)
SECTION_ARG = re.compile(r'\bsettingsSection\s*\(\s*' + LITERAL)
INDIRECT = re.compile(r'LanguageManager\s*\.\s*localized\s*\(\s*[^"\s]')
IDENT = re.compile(r"[a-z][a-z0-9]*(?:_[a-z0-9]+)*")
FORMAT = re.compile(r"%(?:\d+\$)?[-+ #0]*\d*(?:\.\d+)?(?:l|ll|h|hh|z|j|t|L)?[@dioxXufeEgGcCsSaAp]")
LANG_CASE = re.compile(r'^\s*case\s+\w+\s*=\s*"([^"]+)"\s*$', re.M)
WIDGET_ROOT = "APPWidget"
WIDGET_RESOURCES = ROOT / "APPWidget" / "Resources"
WIDGET_VIEW = [
    re.compile(r"\bText\s*\(\s*" + LITERAL),
    re.compile(r"\b(?:LocalizedStringKey|LocalizedStringResource)\s*\(\s*" + LITERAL),
    re.compile(r"\.(?:configurationDisplayName|description)\s*\(\s*" + LITERAL),
]
UI_TITLES = re.compile(r"\b(?:Text|Button|Label|Toggle|TextField|SecureField|Section|Menu|Picker|Stepper|NavigationLink)\s*\(\s*" + LITERAL)
INTERPOLATION = re.compile(r"\\\((?:[^()]|\([^()]*\))*\)")
LETTERS = re.compile(r"[^\W\d_]")
CJK = re.compile(r"[\u3040-\u30ff\u3400-\u4dbf\u4e00-\u9fff\uac00-\ud7af]")


def unescape(value):
    def replace(match):
        token = match.group(1)
        if token == "n":
            return "\n"
        if token == "t":
            return "\t"
        if token[:1] in "Uu":
            return chr(int(token[1:], 16))
        return token
    return re.sub(r"\\(U[0-9a-fA-F]{4}|u[0-9a-fA-F]{4}|n|t|.)", replace, value)


def read_table(path):
    errors = []
    values = {}
    text = path.read_bytes().decode("utf-8-sig")
    if "\r" in text:
        errors.append(f"{path.relative_to(ROOT)}: contains CR line endings")
    lines = text.split("\n")
    index = 0
    while index < len(lines):
        number = index + 1
        line = lines[index].strip()
        index += 1
        if not line or line.startswith("//") or line.startswith("/*"):
            continue
        block = line
        while not block.endswith(";") and index < len(lines):
            block += "\n" + lines[index].strip()
            index += 1
        match = ENTRY.match(block)
        if not match:
            errors.append(f"{path.relative_to(ROOT)}:{number}: unparsable entry {block[:60]!r}")
            continue
        key = unescape(match.group(1))
        if key in values:
            errors.append(f"{path.relative_to(ROOT)}:{number}: duplicate key {key}")
            continue
        values[key] = unescape(match.group(2))
    return values, errors


def strip_comment(line):
    out = []
    quote = None
    i = 0
    while i < len(line):
        ch = line[i]
        if quote:
            out.append(ch)
            if ch == "\\" and i + 1 < len(line):
                out.append(line[i + 1])
                i += 2
                continue
            if ch == quote:
                quote = None
            i += 1
            continue
        if line.startswith("//", i):
            break
        if line.startswith("/*", i):
            end = line.find("*/", i + 2)
            if end == -1:
                break
            i = end + 2
            continue
        if ch in "\"'":
            quote = ch
        out.append(ch)
        i += 1
    return "".join(out)


def paren_depth(code):
    depth = 0
    quote = False
    i = 0
    while i < len(code):
        ch = code[i]
        if quote:
            if ch == "\\":
                i += 2
                continue
            if ch == '"':
                quote = False
        elif ch == '"':
            quote = True
        elif ch == "(":
            depth += 1
        elif ch == ")":
            depth -= 1
        i += 1
    return depth


def logical_lines(text):
    """Yields (line, code, in_string). Multi-line literals (HTML/JS pages) are
    yielded whole and flagged so callers can treat them more conservatively."""
    lines = text.split("\n")
    index = 0
    while index < len(lines):
        if lines[index].count('"""') % 2 == 1:
            start = index
            body = [lines[index]]
            index += 1
            while index < len(lines) and '"""' not in lines[index]:
                body.append(lines[index])
                index += 1
            if index < len(lines):
                body.append(lines[index])
            index += 1
            yield start + 1, "\n".join(body), True
            continue
        start = index
        code = strip_comment(lines[index])
        index += 1
        while index < len(lines) and code and (paren_depth(code) > 0 or lines[index].lstrip().startswith(".")):
            code += " " + strip_comment(lines[index]).strip()
            index += 1
        yield start + 1, code, False


def is_key_label(label):
    return label in KEY_LABELS


def collect_usage():
    required = {}
    referenced = set()
    hardcoded = []
    for name in SOURCE_DIRS:
        base = ROOT / name
        if not base.is_dir():
            continue
        for path in sorted(base.rglob("*")):
            if not path.is_file() or path.suffix not in SOURCE_EXTS:
                continue
            if SKIP_DIRS & set(path.relative_to(ROOT).parts):
                continue
            relative = path.relative_to(ROOT).as_posix()
            for number, code, in_string in logical_lines(path.read_text(encoding="utf-8")):
                if in_string:
                    # Keys interpolated into HTML/JS pages are still user-visible text.
                    # Only the unambiguous direct forms count here, so embedded script
                    # (`key: "..."`) can't produce false requirements.
                    for pattern in DIRECT:
                        for match in pattern.finditer(code):
                            required.setdefault(match.group(1), []).append(f"{relative}:{number}")
                    referenced.update(
                        value for value in re.findall(LITERAL, code) if IDENT.fullmatch(value)
                    )
                    continue
                found = set()
                literals = [match.group(1) for match in re.finditer(LITERAL, code)]
                referenced.update(value for value in literals if IDENT.fullmatch(value))
                for pattern in DIRECT:
                    for match in pattern.finditer(code):
                        found.add(match.group(1))
                for match in SECTION_ARG.finditer(code):
                    found.add(match.group(1))
                for match in KEY_ARG.finditer(code):
                    if is_key_label(match.group(1)):
                        found.add(match.group(2))
                for match in GROUP_LOCALIZED.finditer(code):
                    found.update(value for value in re.findall(LITERAL, match.group(1)) if IDENT.fullmatch(value))
                for match in UI_TITLES.finditer(code):
                    if CJK.search(INTERPOLATION.sub("", match.group(1))):
                        hardcoded.append(f"{relative}:{number}: hardcoded {match.group(1)!r}")
                if name == WIDGET_ROOT:
                    for pattern in WIDGET_VIEW:
                        for match in pattern.finditer(code):
                            value = match.group(1)
                            if IDENT.fullmatch(value):
                                found.add(value)
                            elif LETTERS.search(INTERPOLATION.sub("", value)):
                                hardcoded.append(f"{relative}:{number}: hardcoded {value!r}")
                for key in found:
                    required.setdefault(key, []).append(f"{relative}:{number}")
    return required, referenced, hardcoded


def formats(value):
    return sorted(re.sub(r"^%\d+\$", "%", item) for item in FORMAT.findall(value))


def info_plist_keys():
    with open(ROOT / "APP" / "Info.plist", "rb") as handle:
        return {key for key in plistlib.load(handle) if key.endswith("UsageDescription")}


def main():
    errors = []
    notes = []
    tables = {}
    languages = sorted(path.name[:-6] for path in RESOURCES.glob("*.lproj") if path.is_dir())
    if SOURCE_LANG not in languages:
        print(f"source language {SOURCE_LANG!r} has no .lproj in {RESOURCES}")
        return 1
    for language in languages:
        for table in TABLES:
            path = RESOURCES / f"{language}.lproj" / f"{table}.strings"
            if not path.is_file():
                continue
            values, problems = read_table(path)
            errors.extend(problems)
            tables[(language, table)] = values
            if shutil.which("plutil"):
                lint = subprocess.run(["plutil", "-lint", str(path)], capture_output=True, text=True)
                if lint.returncode != 0:
                    errors.append(lint.stdout.strip() or lint.stderr.strip())

    manager = ROOT / "APP" / "Views" / "Settings" / "LanguageManager.swift"
    if manager.is_file():
        selectable = set(LANG_CASE.findall(manager.read_text(encoding="utf-8")))
        for language in sorted(selectable - {"system"} - set(languages)):
            errors.append(f"{language}: selectable in LanguageManager but has no .lproj")

    source = tables.get((SOURCE_LANG, "Localizable"), {})
    required, referenced, hardcoded = collect_usage()
    errors.extend(hardcoded)
    for key in sorted(required):
        if key not in source:
            errors.append(f"{SOURCE_LANG}: missing key {key!r} used at {required[key][0]}")

    widget_keys = {key for key, locations in required.items() if any(location.startswith(WIDGET_ROOT + "/") for location in locations)}
    widget_tables = {}
    if widget_keys and WIDGET_RESOURCES.is_dir():
        for folder in sorted(WIDGET_RESOURCES.glob("*.lproj")):
            path = folder / "Localizable.strings"
            if path.is_file():
                values, problems = read_table(path)
                errors.extend(problems)
                widget_tables[folder.name[:-6]] = values
        for language in sorted(set(languages) - set(widget_tables)):
            errors.append(f"{language}: {WIDGET_ROOT} has no Localizable.strings")
        for language, values in sorted(widget_tables.items()):
            for key in sorted(widget_keys - set(values)):
                errors.append(f"{language}: {WIDGET_ROOT} missing key {key}")
            for key in sorted(widget_keys & set(values)):
                if formats(source[key]) != formats(values[key]):
                    errors.append(f"{language}: {WIDGET_ROOT} format specifiers differ for {key}: {formats(source[key])} vs {formats(values[key])}")

    for (language, table), values in sorted(tables.items()):
        base = tables.get((SOURCE_LANG, table), {})
        for key in sorted(set(base) - set(values)):
            errors.append(f"{language}: {table} missing key {key}")
        for key in sorted(set(values) - set(base)):
            errors.append(f"{language}: {table} has extra key {key}")
        for key in sorted(set(base) & set(values)):
            if formats(base[key]) != formats(values[key]):
                errors.append(f"{language}: {table} format specifiers differ for {key}: {formats(base[key])} vs {formats(values[key])}")
            if not values[key].strip():
                errors.append(f"{language}: {table} empty value for {key}")
            if re.search(r"[\x00-\x08\x0b\x0c\x0e-\x1f\x7f]", values[key]):
                errors.append(f"{language}: {table} control character in {key}")

    plist_keys = info_plist_keys()
    english_plist = tables.get((SOURCE_LANG, "InfoPlist"), {})
    for key in sorted(plist_keys - set(english_plist)):
        notes.append(f"InfoPlist.strings lacks {key} declared in Info.plist")

    identical = {}
    for language in languages:
        values = tables.get((language, "Localizable"), {})
        identical[language] = sum(1 for key, value in values.items() if language != SOURCE_LANG and key in source and value == source[key] and not FORMAT.search(value))
    notes.append("values identical to " + SOURCE_LANG + ": " + ", ".join(f"{language} {count}" for language, count in sorted(identical.items())))

    orphans = sorted(key for key in source if key not in required and key not in referenced)
    notes.append(f"{SOURCE_LANG}: {len(orphans)} keys never referenced in source (e.g. {', '.join(orphans[:6])})")

    print(f"l10n audit: {len(languages)} languages, {len(source)} {SOURCE_LANG} keys, {len(required)} keys referenced in source, {len(widget_keys)} widget keys x {len(widget_tables)} languages")
    shown = errors[:60]
    for line in shown:
        print("ERROR " + line)
    if len(errors) > len(shown):
        print(f"... {len(errors) - len(shown)} more errors")
    for line in notes:
        print("note  " + line)
    print("RESULT: OK" if not errors else f"RESULT: {len(errors)} problem(s)")
    return 1 if errors else 0


if __name__ == "__main__":
    sys.exit(main())
