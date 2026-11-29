#!/bin/sh
set -eu

DIR=$(cd "$(dirname "$0")" && pwd)
ROOT=$(cd "$DIR/../.." && pwd)
BUILD="$DIR/.build"
TMP="$BUILD/tmp"
MOD="$BUILD/mod"

rm -rf "$TMP"
mkdir -p "$TMP/old/Payload/App.app" "$TMP/new/Payload/App.app" "$TMP/dec" "$TMP/work/Payload/App.app" "$MOD"

python3 - "$TMP" <<'PY'
import os, random, shutil, sys
root = sys.argv[1]
random.seed(41)

def write(path, size):
    with open(path, 'wb') as handle:
        handle.write(random.randbytes(size))

old = os.path.join(root, 'old', 'Payload', 'App.app')
new = os.path.join(root, 'new', 'Payload', 'App.app')
work = os.path.join(root, 'work', 'Payload', 'App.app')

write(os.path.join(old, 'App'), 1024 * 1024)
write(os.path.join(old, 'Assets.car'), 512 * 1024)
with open(os.path.join(old, 'Info.plist'), 'w') as handle:
    handle.write('<plist>v1</plist>')

shutil.copy2(os.path.join(old, 'Assets.car'), os.path.join(new, 'Assets.car'))
shutil.copy2(os.path.join(old, 'Info.plist'), os.path.join(new, 'Info.plist'))
data = bytearray(open(os.path.join(old, 'App'), 'rb').read())
data[1000:2000] = random.randbytes(1000)
open(os.path.join(new, 'App'), 'wb').write(data)

for name in os.listdir(new):
    shutil.copy2(os.path.join(new, name), os.path.join(work, name))
PY

(cd "$TMP/old" && zip -qry "$TMP/old.ipa" Payload)
(cd "$TMP/new" && zip -qry "$TMP/new.ipa" Payload)

python3 - "$TMP" <<'PY'
import os, random, shutil, zipfile, json, sys
root = sys.argv[1]
random.seed(42)
dec = os.path.join(root, 'dec')
src = os.path.join(root, 'old', 'Payload', 'App.app')

entries = []
with zipfile.ZipFile(os.path.join(root, 'old.ipa')) as archive:
    for info in archive.infolist():
        entries.append({
            'path': info.filename,
            'crc32': info.CRC,
            'compressedSize': info.compress_size,
            'method': info.compress_type,
        })

payload = os.path.join(root, 'payload', 'Payload', 'App.app')
os.makedirs(payload)
for name in os.listdir(src):
    if name == 'App':
        open(os.path.join(payload, name), 'wb').write(random.randbytes(1024 * 1024))
    else:
        shutil.copy2(os.path.join(src, name), os.path.join(payload, name))

with zipfile.ZipFile(os.path.join(dec, 'com.demo.app_1.0.0-decrypted.ipa'), 'w', zipfile.ZIP_DEFLATED) as archive:
    for folder, _, files in os.walk(os.path.join(root, 'payload')):
        for name in files:
            full = os.path.join(folder, name)
            archive.write(full, os.path.relpath(full, os.path.join(root, 'payload')))

with open(os.path.join(dec, 'com.demo.app_1.0.0-decrypted.source.json'), 'w') as handle:
    json.dump({'schema': 1, 'stem': 'com.demo.app_1.0.0', 'entries': entries}, handle)
PY

cp "$TMP/new.ipa" "$TMP/dec/com.demo.app_1.1.0.ipa"

swiftc -O -emit-module -emit-library -module-name ZIPFoundation \
    -emit-module-path "$MOD/ZIPFoundation.swiftmodule" \
    -o "$MOD/libZIPFoundation.dylib" \
    "$ROOT"/Vendor/ZIPFoundation/Sources/ZIPFoundation/*.swift

CPATH="$ROOT/APP/Vendor/FairPlayedCore:$ROOT/APP/Vendor/Minizip" swiftc -O -import-objc-header "$ROOT/APP/Vendor/AppBridging.h" \
    -I "$MOD" -L "$MOD" -lZIPFoundation -o "$BUILD/reusetest" \
    "$DIR/main.swift" \
    "$ROOT/APP/Services/Decrypt/IncrementalPackager.swift" \
    "$ROOT/APP/Services/Decrypt/DecryptReuse.swift" \
    "$ROOT"/APP/Vendor/FairPlayedCore/*.c "$ROOT"/APP/Vendor/Minizip/*.c -lz

DYLD_LIBRARY_PATH="$MOD" "$BUILD/reusetest" \
    "$TMP/dec/com.demo.app_1.1.0.ipa" "$TMP/dec" "$TMP/work" "$TMP/out.ipa"

mkdir -p "$TMP/verify"
unzip -q "$TMP/out.ipa" -d "$TMP/verify"
unzip -t "$TMP/out.ipa" > /dev/null
diff -r "$TMP/work" "$TMP/verify"
echo "reuse test passed"
