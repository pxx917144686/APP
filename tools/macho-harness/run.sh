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
VENDOR="$ROOT/APP/Vendor"

for file in "$CHOMA"/*.c; do
    clang -c -isysroot "$SDK" -fblocks -O1 -I "$CHOMA" -o "$OBJ/$(basename "$file" .c).o" "$file"
done

# MachOToolkit routes ChOma calls through CrashGuard (sigsetjmp guard), so the
# harness needs the same vendored crash guard the app links.
clang -c -isysroot "$SDK" -fobjc-arc -fblocks -O1 -I "$VENDOR" \
    -o "$OBJ/CrashGuard.o" "$VENDOR/CrashGuard.m"

printf '#include "ChOmaBridge.h"\n#import "CrashGuard.h"\n' > "$BUILD/bridge.h"

swiftc -O -import-objc-header "$BUILD/bridge.h" -I "$CHOMA" -I "$VENDOR" \
    -o "$BUILD/machoharness" \
    "$DIR/main.swift" \
    "$ROOT/APP/Services/MachO/MachOToolkit.swift" \
    "$ROOT/APP/Services/Diagnostics/CrashGuard.swift" \
    "$OBJ"/*.o \
    -framework CoreFoundation

"$BUILD/machoharness" "$TMP"
