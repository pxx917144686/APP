set -e
cd "$(dirname "$0")"
source "$HOME/.cargo/env" 2>/dev/null || true
export PATH="$HOME/.cargo/bin:$PATH"
rustup target add aarch64-apple-ios
rustup target add aarch64-apple-ios-sim
export IPHONEOS_DEPLOYMENT_TARGET=17.0
BINDINGS=$(find "$HOME/.cargo/registry/src" -maxdepth 2 -type d -name "rquickjs-sys-0.14.0" 2>/dev/null | head -1)
if [ -n "$BINDINGS" ]; then
  BINDINGS="$BINDINGS/src/bindings"
  for target in aarch64-apple-ios aarch64-apple-ios-sim; do
    if [ ! -f "$BINDINGS/$target.rs" ] && [ -f "$BINDINGS/aarch64-apple-darwin.rs" ]; then
      cp "$BINDINGS/aarch64-apple-darwin.rs" "$BINDINGS/$target.rs"
    fi
  done
fi
cargo build --release --target aarch64-apple-ios
cp target/aarch64-apple-ios/release/libmdm_bridge.a ../Vendor/MDMEngine/libmdm_bridge.a
cargo build --release --target aarch64-apple-ios-sim
cp target/aarch64-apple-ios-sim/release/libmdm_bridge.a ../Vendor/MDMEngine/Simulator/libmdm_bridge.a
echo "built and copied libmdm_bridge.a (device + simulator)"
