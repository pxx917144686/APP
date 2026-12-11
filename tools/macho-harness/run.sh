#!/bin/sh
set -eu

DIR=$(cd "$(dirname "$0")" && pwd)
ROOT=$(cd "$DIR/../.." && pwd)
BUILD="$DIR/.build"
OBJ="$BUILD/obj"
TMP="$BUILD/tmp"

rm -rf "$OBJ" "$TMP"
mkdir -p "$OBJ" "$TMP"

SDK=$(xcrun --sdk macosx --show-sdk-path)
CHOMA="$ROOT/APP/Vendor/ChOma"

for file in "$CHOMA"/*.c; do
    clang -c -isysroot "$SDK" -fblocks -O1 -I "$CHOMA" -o "$OBJ/$(basename "$file" .c).o" "$file"
done

printf '#include "ChOmaBridge.h"\n' > "$BUILD/bridge.h"

swiftc -O -import-objc-header "$BUILD/bridge.h" -I "$CHOMA" \
    -o "$BUILD/machoharness" \
    "$DIR/main.swift" \
    "$ROOT/APP/Services/MachO/MachOToolkit.swift" \
    "$ROOT/APP/Services/MachO/TrustCacheBuilder.swift" \
    "$OBJ"/*.o \
    -framework CoreFoundation

"$BUILD/machoharness" "$TMP"
