set -e
cd "$(dirname "$0")"
source "$HOME/.cargo/env" 2>/dev/null || true
rustup target add aarch64-apple-ios
B=~/.cargo/registry/src/index.crates.io-*/rquickjs-sys-0.14.0/src/bindings
if [ ! -f "$B/aarch64-apple-ios.rs" ]; then
  cp "$B/aarch64-apple-darwin.rs" "$B/aarch64-apple-ios.rs"
fi
cargo build --release --target aarch64-apple-ios
cp target/aarch64-apple-ios/release/libmdm_bridge.a ../Vendor/MDMEngine/libmdm_bridge.a
echo "built and copied libmdm_bridge.a"
