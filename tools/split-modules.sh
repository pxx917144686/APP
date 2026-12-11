#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
ROOT=$(pwd)

mk() {
    local name=$1
    shift
    local dir="$ROOT/Packages/$name"
    mkdir -p "$dir/Sources/$name"
    for src in "$@"; do
        [ -d "$ROOT/$src" ] || continue
        find "$ROOT/$src" -name "*.swift" | while read -r f; do
            rel="${f#"$ROOT/$src"/}"
            mkdir -p "$dir/Sources/$name/$(dirname "$rel")"
            mv "$f" "$dir/Sources/$name/$rel"
        done
        find "$ROOT/$src" -type d -empty -delete 2>/dev/null || true
    done
    cat > "$dir/Package.swift" <<EOF
// swift-tools-version:5.9
import PackageDescription

let package = Package(
    name: "$name",
    platforms: [.iOS(.v16)],
    products: [.library(name: "$name", targets: ["$name"])],
    dependencies: [],
    targets: [.target(name: "$name")]
)
EOF
    echo "created $name"
}

mk AppBase \
    APP/Extensions \
    APP/Helpers \
    APP/Services/Concurrency \
    APP/Services/Diagnostics \
    APP/Services/Text \
    APP/Services/Rendering \
    APP/Services/Archive

mk AppRuntime APP/Services/Runtime

mk AppStorage \
    APP/Services/Persistence \
    APP/Services/Storage \
    APP/Services/Cache

mk AppNetwork APP/Services/Network

mk AppDownload APP/Services/Download

mk AppSigning APP/Services/Signing

mk AppDecrypt APP/Services/Decrypt

mk AppStoreKit APP/Services/Store

mk AppTestFlight APP/Services/TestFlight

echo ""
echo "拆完后 Packages/ 下每个包需补 dependencies："
echo "  AppStorage    -> AppBase, GRDB"
echo "  AppNetwork    -> AppBase"
echo "  AppDownload   -> AppBase, AppRuntime, AppStorage, AppNetwork"
echo "  AppSigning    -> AppBase, AppRuntime, AppStorage, ZsignSwift"
echo "  AppDecrypt    -> AppBase, AppStorage, MachOKit, ZIPFoundation"
echo "  AppStoreKit   -> AppBase, AppNetwork"
echo "  AppTestFlight -> AppBase, AppNetwork"
echo ""
echo "顺序：AppBase -> AppRuntime/AppStorage/AppNetwork -> 业务层，每拆一个跑一次构建"
