#!/bin/zsh
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/../.." && pwd)"
WORK="$ROOT/tools/orderfile"
DD="$ROOT/build_orderfile"
APP_BIN="$DD/Build/Products/Release-iphoneos/APP.app/APP"
PROFRAW_DIR="$WORK/profraw"
PROFDATA="$WORK/coverage.profdata"
ORDER="$ROOT/APP/launch.order"

usage() {
    cat <<'EOF'
usage: collect.sh build          构建插桩包（Release + -profile-generate）
       collect.sh gen [profraw...] 合并采样并生成 app.order

采集流程：
  1. collect.sh build
  2. 给 build_orderfile/Build/Products/Release-iphoneos/APP.app 签名并装到真机
  3. 冷启动一次，退出（首帧后 3 个 VSync 会自动落盘）
  4. 从 App 沙盒 Documents/coverage.profraw 取出，放进 tools/orderfile/profraw/
  5. collect.sh gen
  6. make ipa（APP/launch.order 已在工程里挂好 -order_file，直接生效）
EOF
}

build() {
    rm -rf "$DD"
    xcodebuild -project "$ROOT/APP.xcodeproj" -scheme APP -configuration Release -sdk iphoneos \
        -derivedDataPath "$DD" \
        CODE_SIGNING_ALLOWED=NO \
        SWIFT_ACTIVE_COMPILATION_CONDITIONS='$(inherited) ORDERFILE_COLLECT' \
        OTHER_SWIFT_FLAGS='$(inherited) -disable-sandbox -profile-generate' \
        build
    print ""
    print "插桩产物: $DD/Build/Products/Release-iphoneos/APP.app"
    print "签名装机后冷启动一次，从 Documents 取 coverage.profraw"
}

gen() {
    local files=("$@")
    if (( ${#files} == 0 )); then
        files=("$PROFRAW_DIR"/*.profraw(N))
    fi
    if (( ${#files} == 0 )); then
        print -u2 "没有找到 profraw，请放到 $PROFRAW_DIR/"
        exit 1
    fi
    print "合并 ${#files} 个采样文件"
    xcrun llvm-profdata merge -o "$PROFDATA" "${files[@]}"
    if [[ -f "$ORDER" ]]; then
        cp "$ORDER" "$ORDER.bak"
    fi
    local args=("$PROFDATA" -o "$ORDER" --limit 6000)
    if [[ -f "$ORDER.bak" ]]; then
        args+=(-m "$ORDER.bak")
    fi
    if [[ -f "$APP_BIN" ]]; then
        args+=(-b "$APP_BIN")
    fi
    python3 "$WORK/gen_order.py" "${args[@]}"
    print "重排文件: $ORDER"
}

case "${1:-}" in
    build) build ;;
    gen) shift; gen "$@" ;;
    *) usage; exit 1 ;;
esac
