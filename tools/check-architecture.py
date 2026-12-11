#!/usr/bin/env python3
import os
import re
import sys
from collections import defaultdict

DECL = re.compile(
    r"^\s*(?:public |internal |private |fileprivate |final |open |@\w+\s+)*"
    r"(struct|class|enum|protocol|actor)\s+([A-Za-z_]\w*)"
)

LAYER = {
    "APP/Extensions": 0,
    "APP/Helpers": 0,
    "APP/Services/Archive": 0,
    "APP/Services/Concurrency": 0,
    "APP/Services/Diagnostics": 0,
    "APP/Services/Persistence": 0,
    "APP/Services/Storage": 0,
    "APP/Services/Cache": 0,
    "APP/Services/Text": 0,
    "APP/Services/Rendering": 0,
    "APP/Services/Runtime": 0,
    "APP/Services/Logging": 0,
    "APP/Services/Network": 1,
    "APP/Services/Resources": 1,
    "APP/Services/LiveActivity": 1,
    "APP/Services/Download": 2,
    "APP/Services/Signing": 2,
    "APP/Services/Decrypt": 2,
    "APP/Services/Store": 2,
    "APP/Services/TestFlight": 2,
    "APP/Services/Web": 2,
    "APP/Services/Preloading": 2,
    "APP/Services/UI": 3,
    "APP/TF": 2,
    "APP/Views": 3,
    "APP/App": 4,
    "APPWidget": 3,
}

FEATURE_OF = {
    "APP/Services/Download": "download",
    "APP/Views/Download": "download",
    "APP/Services/Signing": "signing",
    "APP/Views/Signing": "signing",
    "APP/Services/Decrypt": "decrypt",
    "APP/Views/Decrypt": "decrypt",
    "APP/Services/TestFlight": "testflight",
    "APP/Views/TestFlight": "testflight",
    "APP/TF": "testflight",
    "APP/Services/Store": "store",
    "APP/Views/AppStore": "store",
    "APP/Views/Purchased": "store",
}

NOISE = {
    "Result", "Key", "State", "Error", "Value", "Apple", "Account", "AppStore",
    "Index", "Element", "ID", "Task", "Body", "Content", "Item", "Entry", "Kind",
    "Config", "Options", "Status", "Phase", "Step", "Mode", "Type", "Data",
}


def is_noise(name):
    return name in NOISE or len(name) <= 4


def group_of(path):
    parts = path.split(os.sep)
    if parts[0] == "APPWidget":
        return "APPWidget"
    if len(parts) >= 3 and parts[1] in ("Services", "Views"):
        return f"{parts[0]}/{parts[1]}/{parts[2]}"
    if len(parts) >= 2:
        return f"{parts[0]}/{parts[1]}"
    return parts[0]


def strip_noise(text):
    text = re.sub(r"/\*[\s\S]*?\*/", " ", text)
    text = re.sub(r"//[^\n]*", " ", text)
    text = re.sub(r'"(?:[^"\\]|\\.)*"', '""', text)
    return text


def main():
    root = sys.argv[1] if len(sys.argv) > 1 else "."
    os.chdir(root)

    files = []
    for base in ("APP", "APPWidget"):
        for dirpath, _, names in os.walk(base):
            for name in names:
                if name.endswith(".swift"):
                    files.append(os.path.join(dirpath, name))

    owners = defaultdict(set)
    for path in files:
        g = group_of(path)
        with open(path, encoding="utf-8") as fh:
            for line in strip_noise(fh.read()).splitlines():
                m = DECL.match(line)
                if m:
                    owners[m.group(2)].add(g)

    exclusive = {n: next(iter(gs)) for n, gs in owners.items() if len(gs) == 1}

    upward = defaultdict(list)
    lateral = defaultdict(list)

    for path in files:
        g = group_of(path)
        g_layer = LAYER.get(g)
        if g_layer is None:
            continue
        with open(path, encoding="utf-8") as fh:
            for idx, line in enumerate(fh, 1):
                if line.strip().startswith("//"):
                    continue
                for tok in set(re.findall(r"[A-Za-z_]\w*", strip_noise(line))):
                    owner = exclusive.get(tok)
                    if not owner or owner == g or is_noise(tok):
                        continue
                    o_layer = LAYER.get(owner)
                    if o_layer is None:
                        continue
                    if o_layer > g_layer:
                        upward[g].append((path, idx, tok, owner))
                    elif o_layer == g_layer:
                        fa, fb = FEATURE_OF.get(g), FEATURE_OF.get(owner)
                        if fa and fb and fa != fb:
                            lateral[g].append((path, idx, tok, owner))

    total_up = sum(len(v) for v in upward.values())
    total_lat = sum(len(v) for v in lateral.values())

    print(f"向上依赖 {total_up} 处")
    for g in sorted(upward):
        print(f"  {g} -> {len(upward[g])} 处")
        seen = set()
        for path, idx, tok, owner in upward[g]:
            if (owner, tok) in seen:
                continue
            seen.add((owner, tok))
            print(f"    {path}:{idx}  {tok} <- {owner}")

    print("")
    print(f"同层跨 feature {total_lat} 处")
    for g in sorted(lateral):
        print(f"  {g} -> {len(lateral[g])} 处")
        seen = set()
        for path, idx, tok, owner in lateral[g]:
            if (owner, tok) in seen:
                continue
            seen.add((owner, tok))
            print(f"    {path}:{idx}  {tok} <- {owner}")

    return 0 if total_up == 0 and total_lat == 0 else 1


if __name__ == "__main__":
    sys.exit(main())
