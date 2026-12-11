#!/bin/bash
set -euo pipefail

DIR=$(cd "$(dirname "$0")" && pwd)
ROOT=$(cd "$DIR/../.." && pwd)
BUILD="$DIR/.build"
TMP="$BUILD/tmp"
MOD="$BUILD/mod"

rm -rf "$TMP"
mkdir -p "$TMP/src1/Payload/App.app/SC_Info" "$TMP/src2/Payload/App.app/SC_Info" \
         "$TMP/dec1/Payload/App.app" "$TMP/dec2/Payload/App.app" \
         "$TMP/dec" "$TMP/work" "$TMP/work2" "$MOD"

python3 - "$TMP" <<'PY'
import os, sys
root = sys.argv[1]
info = b'''<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
<key>CFBundleIdentifier</key><string>com.demo.app</string>
<key>CFBundleName</key><string>App</string>
<key>CFBundleExecutable</key><string>App</string>
<key>CFBundleShortVersionString</key><string>1.0.0</string>
<key>CFBundleVersion</key><string>10</string>
</dict></plist>'''
for name, binary, sinf in [
    ('src1', b'\xEC' + b'encrypted-v1', b'sinf-v1'),
    ('src2', b'\xEC' + b'encrypted-v2', b'sinf-v2'),
]:
    app = os.path.join(root, name, 'Payload', 'App.app')
    os.makedirs(os.path.join(app, 'SC_Info'), exist_ok=True)
    open(os.path.join(app, 'Info.plist'), 'wb').write(info)
    open(os.path.join(app, 'App'), 'wb').write(binary)
    open(os.path.join(app, 'Assets.car'), 'wb').write(b'assets-shared')
    open(os.path.join(app, 'SC_Info', 'App.sinf'), 'wb').write(sinf)
for name, binary in [
    ('dec1', b'\xCF' + b'plain-v1'),
    ('dec2', b'\xCF' + b'plain-v2'),
]:
    app = os.path.join(root, name, 'Payload', 'App.app')
    os.makedirs(app, exist_ok=True)
    open(os.path.join(app, 'Info.plist'), 'wb').write(info)
    open(os.path.join(app, 'App'), 'wb').write(binary)
    open(os.path.join(app, 'Assets.car'), 'wb').write(b'assets-shared')
PY

(cd "$TMP/src1" && zip -qry "$TMP/com.demo.app_1.0.0.ipa" Payload)
(cd "$TMP/src2" && zip -qry "$TMP/com.demo.app_1.1.0.ipa" Payload)
(cd "$TMP/dec1" && zip -qry "$TMP/dec/com.demo.app_1.0.0-decrypted.ipa" Payload)
(cd "$TMP/dec2" && zip -qry "$TMP/dec/com.demo.app_1.1.0-decrypted.ipa" Payload)
cp "$TMP/dec/com.demo.app_1.1.0-decrypted.ipa" "$TMP/dec/alt-A-decrypted.ipa"
cp "$TMP/dec/com.demo.app_1.1.0-decrypted.ipa" "$TMP/dec/alt-B-decrypted.ipa"
cp "$TMP/dec/com.demo.app_1.1.0-decrypted.ipa" "$TMP/dec/com.demo.app_1.1.0-PARTIAL.ipa"
cp "$TMP/com.demo.app_1.0.0.ipa" "$TMP/dec/"
cp "$TMP/com.demo.app_1.1.0.ipa" "$TMP/dec/"
cp -r "$TMP/src2/Payload" "$TMP/work/"
cp -r "$TMP/src2/Payload" "$TMP/work2/"

swiftc -O -emit-module -emit-library -module-name ZIPFoundation \
    -emit-module-path "$MOD/ZIPFoundation.swiftmodule" \
    -o "$MOD/libZIPFoundation.dylib" \
    "$ROOT"/Vendor/ZIPFoundation/Sources/ZIPFoundation/*.swift

CPATH="$ROOT/APP/Vendor/FairPlayedCore:$ROOT/APP/Vendor/Minizip" swiftc -O \
    -import-objc-header "$ROOT/APP/Vendor/AppBridging.h" \
    -I "$MOD" -L "$MOD" -lZIPFoundation -o "$BUILD/reusetest" \
    "$DIR/main.swift" \
    "$ROOT/APP/Services/Archive/IncrementalPackager.swift" \
    "$ROOT/APP/Services/Archive/FileIO.swift" \
    "$ROOT/APP/Services/Archive/ZipArchive.swift" \
    "$ROOT/APP/Services/Decrypt/DecryptArtifactIndex.swift" \
    "$ROOT/APP/Services/Decrypt/DecryptReuse.swift" \
    "$ROOT"/APP/Vendor/FairPlayedCore/*.c "$ROOT"/APP/Vendor/Minizip/*.c -lz

DYLD_LIBRARY_PATH="$MOD" "$BUILD/reusetest" "$TMP"

mkdir -p "$TMP/verify"
unzip -q "$TMP/out.ipa" -d "$TMP/verify"
unzip -t "$TMP/out.ipa" > /dev/null
diff -r "$TMP/work/Payload" "$TMP/verify/Payload"
echo "decrypt reuse test passed"
