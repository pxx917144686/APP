#!/bin/sh
set -eu

DIR=$(cd "$(dirname "$0")" && pwd)
ROOT=$(cd "$DIR/../.." && pwd)
BUILD="$DIR/.build"
TMP="$BUILD/selftest"
MOD="$BUILD/mod"

rm -rf "$TMP"
mkdir -p "$TMP/old/Payload/App.app" "$TMP/new/Payload/App.app" "$MOD"

python3 - "$TMP" <<'PY'
import os, random, shutil, sys
root = sys.argv[1]
random.seed(11)

def write(path, size):
    with open(path, 'wb') as handle:
        handle.write(random.randbytes(size))

old = os.path.join(root, 'old', 'Payload', 'App.app')
new = os.path.join(root, 'new', 'Payload', 'App.app')

write(os.path.join(old, 'App'), 6 * 1024 * 1024)
write(os.path.join(old, 'Assets.car'), 3 * 1024 * 1024)
write(os.path.join(old, 'keep.txt'), 1024 * 1024)
with open(os.path.join(old, 'Info.plist'), 'w') as handle:
    handle.write('<plist><dict><key>CFBundleVersion</key><string>100</string></dict></plist>')

for name in os.listdir(old):
    shutil.copy2(os.path.join(old, name), os.path.join(new, name))

binary = os.path.join(new, 'App')
data = bytearray(open(binary, 'rb').read())
data[3000000:3002000] = random.randbytes(2000)
open(binary, 'wb').write(data)

with open(os.path.join(new, 'Info.plist'), 'w') as handle:
    handle.write('<plist><dict><key>CFBundleVersion</key><string>110</string></dict></plist>')

write(os.path.join(new, 'NewFile.bin'), 100 * 1024)
PY

(cd "$TMP/old" && zip -qry "$TMP/old.ipa" Payload)
(cd "$TMP/new" && zip -qry "$TMP/new.ipa" Payload)

"$DIR/run.sh" "$TMP/old.ipa" "$TMP/new.ipa" 1.0 1.1 "$TMP/out"

swiftc -O -emit-module -emit-library -module-name ZIPFoundation \
    -emit-module-path "$MOD/ZIPFoundation.swiftmodule" \
    -o "$MOD/libZIPFoundation.dylib" \
    "$ROOT"/Vendor/ZIPFoundation/Sources/ZIPFoundation/*.swift

swiftc -O -I "$MOD" -L "$MOD" -lZIPFoundation -o "$BUILD/verify" \
    "$DIR/verify/main.swift" \
    "$ROOT/APP/Services/Download/FileDeltaPatch.swift" \
    "$ROOT/APP/Services/Download/PayloadPatcher.swift"

DYLD_LIBRARY_PATH="$MOD" "$BUILD/verify" "$TMP/old.ipa" "$TMP/out/delta-1.0-1.1.json" "$TMP/new" "$TMP/rebuilt.ipa"
