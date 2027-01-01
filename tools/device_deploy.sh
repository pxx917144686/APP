#!/bin/bash
set -uo pipefail

PROJECT="/Users/pxx917144686/Documents/案例/APP"
DEVICE="00008140-000C610434EA801C"
BUNDLE_ID="com.pxx917144686.App"
IDENTITY="CF6EC28D87EDD960DEF0771579624EAECFACD265"
PROFILE="/tmp/cert/描述文件.mobileprovision"
ENTS="/tmp/sign/ent.plist"
WORK="/tmp/sign_new/work"
IPA_DIR="/tmp/sign_new/ipa"
BUILD_LOG="/tmp/settings_build.log"

DO_BUILD=1
for arg in "$@"; do
  case "$arg" in
    --no-build) DO_BUILD=0 ;;
    *) echo "unknown option: $arg"; exit 2 ;;
  esac
done

if [ "$DO_BUILD" -eq 1 ]; then
  cd "$PROJECT" || exit 1
  xcodebuild -quiet -project APP.xcodeproj -scheme APP -configuration Release \
    -sdk iphoneos -destination "generic/platform=iOS" -derivedDataPath build \
    -disableAutomaticPackageResolution CODE_SIGNING_ALLOWED=NO \
    OTHER_SWIFT_FLAGS='$(inherited) -disable-sandbox' 2>&1 | tee "$BUILD_LOG"
  status=${PIPESTATUS[0]}
  echo "EXIT=$status" | tee -a "$BUILD_LOG"
  if [ "$status" -ne 0 ]; then
    echo "build failed, see $BUILD_LOG"
    exit "$status"
  fi
fi

SRC="$PROJECT/build/Build/Products/Release-iphoneos/APP.app"
[ -d "$SRC" ] || { echo "missing build: $SRC"; exit 1; }
[ -f "$PROFILE" ] || { echo "missing profile: $PROFILE"; exit 1; }
[ -f "$ENTS" ] || { echo "missing entitlements: $ENTS"; exit 1; }
security find-identity -v -p codesigning 2>/dev/null | grep -q "$IDENTITY" || { echo "signing identity not in keychain: $IDENTITY"; exit 1; }

rm -rf "$WORK" && mkdir -p "$WORK"
/usr/bin/python3 -I -c 'import shutil,sys; shutil.copytree(sys.argv[1], sys.argv[2])' "$SRC" "$WORK/APP.app" || exit 1
cd "$WORK/APP.app" || exit 1

rm -rf PlugIns Watch _CodeSignature embedded.mobileprovision
/usr/libexec/PlistBuddy -c "Set :CFBundleIdentifier $BUNDLE_ID" Info.plist >/dev/null
SERIAL=$(xcrun devicectl device info details --device "$DEVICE" 2>/dev/null | awk -F': ' '/Serial Number:/ {print $2; exit}')
if [ -n "$SERIAL" ]; then
  /usr/libexec/PlistBuddy -c "Set :DeviceSerialFallback $SERIAL" Info.plist >/dev/null 2>&1 \
    || /usr/libexec/PlistBuddy -c "Add :DeviceSerialFallback string $SERIAL" Info.plist >/dev/null
fi
cp "$PROFILE" embedded.mobileprovision

for f in Frameworks/*.framework; do
  [ -d "$f" ] || continue
  codesign --force --deep --timestamp=none --sign "$IDENTITY" "$f" || exit 1
done
find . -name "*.dylib" -print0 | while IFS= read -r -d '' f; do
  codesign --force --timestamp=none --sign "$IDENTITY" "$f" || exit 1
done
codesign --force --timestamp=none --sign "$IDENTITY" --entitlements "$ENTS" "$WORK/APP.app" || exit 1
codesign --verify --deep --strict "$WORK/APP.app" || { echo "codesign verify failed"; exit 1; }
echo "codesign verify: OK"

xcrun devicectl device install app --device "$DEVICE" "$WORK/APP.app" 2>&1 | grep -E "App installed|bundleID|installationURL|ERROR|error" || true

mkdir -p "$IPA_DIR"
rm -rf "$IPA_DIR/Payload" "$IPA_DIR/APP-signed.ipa.new"
mkdir -p "$IPA_DIR/Payload"
cp -R "$WORK/APP.app" "$IPA_DIR/Payload/APP.app"
(cd "$IPA_DIR" && zip -qry APP-signed.ipa.new Payload && mv APP-signed.ipa.new APP-signed.ipa && rm -rf Payload) || exit 1
echo "signed ipa: $IPA_DIR/APP-signed.ipa"
