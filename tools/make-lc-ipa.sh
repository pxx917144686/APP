#!/bin/zsh
set -e

BASEDIR="$(cd "$(dirname "$0")/.." && pwd)"
IN="${1:-$BASEDIR/APP.ipa}"
OUT="${2:-$BASEDIR/APP-LC.ipa}"

[ -f "$IN" ] || { echo "!! 找不到输入 IPA: $IN（先 make）"; exit 1; }

WORK=$(mktemp -d /tmp/lcipa.XXXXXX)
trap 'rm -rf "$WORK"' EXIT

echo "==> 解包 $IN"
unzip -qo "$IN" -d "$WORK"

APP=$(ls -d "$WORK"/Payload/*.app 2>/dev/null | head -1) || true
[ -n "$APP" ] || { echo "!! IPA 里没有 Payload/*.app"; exit 1; }

if [ -d "$APP/PlugIns" ]; then
  echo "==> 移除 PlugIns（LC 无法加载扩展，未签名 appex 会卡死导入）"
  rm -rf "$APP/PlugIns"
fi

echo "==> 校验主二进制"
EXE=$(/usr/libexec/PlistBuddy -c "Print :CFBundleExecutable" "$APP/Info.plist")
[ -f "$APP/$EXE" ] || { echo "!! 主二进制缺失: $EXE"; exit 1; }
MINOS=$(/usr/libexec/PlistBuddy -c "Print :MinimumOSVersion" "$APP/Info.plist" 2>/dev/null || echo "?")
echo "    BundleID: $(/usr/libexec/PlistBuddy -c 'Print :CFBundleIdentifier' "$APP/Info.plist")  最低 iOS: $MINOS"

rm -f "$OUT"
(cd "$WORK" && zip -qry "$OUT" Payload)
echo "完成: $OUT ($(du -h "$OUT" | cut -f1))"
