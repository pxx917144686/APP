#!/bin/sh
set -eu

DIR=$(cd "$(dirname "$0")" && pwd)
ROOT=$(cd "$DIR/../.." && pwd)
BUILD="$DIR/.build"
TMP="$BUILD/tmp"

rm -rf "$TMP"
mkdir -p "$TMP/base/Payload/App.app" "$TMP/work/Payload/App.app"

python3 - "$TMP" <<'PY'
import os, random, shutil, sys
root = sys.argv[1]
random.seed(23)

def write(path, size):
    with open(path, 'wb') as handle:
        handle.write(random.randbytes(size))

base = os.path.join(root, 'base', 'Payload', 'App.app')
work = os.path.join(root, 'work', 'Payload', 'App.app')

write(os.path.join(base, 'App'), 6 * 1024 * 1024)
write(os.path.join(base, 'Assets.car'), 2 * 1024 * 1024)
write(os.path.join(base, 'keep.bin'), 512 * 1024)
with open(os.path.join(base, 'removed.txt'), 'w') as handle:
    handle.write('this file disappears in the new version')
os.makedirs(os.path.join(base, 'Frameworks'))
write(os.path.join(base, 'Frameworks', 'Extra.dylib'), 64 * 1024)
os.symlink('Extra.dylib', os.path.join(base, 'Frameworks', 'Current'))
os.symlink('Assets.car', os.path.join(base, 'AssetsLink'))

shutil.copytree(base, work, symlinks=True, dirs_exist_ok=True)

binary = os.path.join(work, 'App')
data = bytearray(open(binary, 'rb').read())
data[2000000:2003000] = random.randbytes(3000)
open(binary, 'wb').write(data)

os.remove(os.path.join(work, 'removed.txt'))
write(os.path.join(work, 'added.bin'), 128 * 1024)
os.symlink('Extra.dylib', os.path.join(work, 'Frameworks', 'Latest'))
PY

(cd "$TMP/base" && zip -qry "$TMP/base.ipa" Payload)

mkdir -p "$BUILD/mod"
swiftc -O -emit-module -emit-library -module-name ZIPFoundation \
    -emit-module-path "$BUILD/mod/ZIPFoundation.swiftmodule" \
    -o "$BUILD/mod/libZIPFoundation.dylib" \
    "$ROOT"/Vendor/ZIPFoundation/Sources/ZIPFoundation/*.swift

CPATH="$ROOT/APP/Vendor/FairPlayedCore:$ROOT/APP/Vendor/Minizip" \
swiftc -O -import-objc-header "$ROOT/APP/Vendor/AppBridging.h" \
    -I "$BUILD/mod" -L "$BUILD/mod" -lZIPFoundation \
    -o "$BUILD/packtest" \
    "$DIR/main.swift" \
    "$ROOT/APP/Services/Decrypt/IncrementalPackager.swift" \
    "$ROOT"/APP/Vendor/FairPlayedCore/*.c "$ROOT"/APP/Vendor/Minizip/*.c -lz

DYLD_LIBRARY_PATH="$BUILD/mod" "$BUILD/packtest" "$TMP/work" "$TMP/base.ipa" "$TMP/out.ipa" \
    "Payload/App.app/Assets.car" "Payload/App.app/keep.bin" \
    "Payload/App.app/Frameworks/Current" "Payload/App.app/AssetsLink"

mkdir -p "$TMP/verify"
unzip -q "$TMP/out.ipa" -d "$TMP/verify"
unzip -t "$TMP/out.ipa" > /dev/null

if [ -e "$TMP/verify/Payload/App.app/removed.txt" ]; then
    echo "removed file still present" >&2
    exit 1
fi

if [ ! -L "$TMP/verify/Payload/App.app/AssetsLink" ]; then
    echo "reused symlink lost" >&2
    exit 1
fi

if [ "$(readlink "$TMP/verify/Payload/App.app/AssetsLink")" != "Assets.car" ]; then
    echo "reused symlink target wrong" >&2
    exit 1
fi

if [ ! -L "$TMP/verify/Payload/App.app/Frameworks/Latest" ]; then
    echo "new symlink lost" >&2
    exit 1
fi

diff -r "$TMP/work" "$TMP/verify"
echo "pack test passed"
