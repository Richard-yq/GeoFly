#!/bin/bash
# Builds the Rust core for the iPhone, the simulator and the Mac pairing tool into ios/build.
set -euo pipefail
cd "$(dirname "$0")/.."
export PATH="/opt/homebrew/opt/rustup/bin:$HOME/.cargo/bin:$PATH"
export IPHONEOS_DEPLOYMENT_TARGET=17.4
# Keep this Mac's folder names out of the library.
export RUSTFLAGS="--remap-path-prefix=$HOME=/build"
export CFLAGS="-ffile-prefix-map=$HOME=/build"
target="${CARGO_TARGET_DIR:-$PWD/core/target}"
cargo build --manifest-path core/Cargo.toml --target-dir "$target" --lib --release \
  --target aarch64-apple-ios --target aarch64-apple-ios-sim &
cargo build --manifest-path core/Cargo.toml --target-dir "$target-mac" --release \
  --features probe --bin geofly-probe
wait $!
mkdir -p build/iphoneos build/iphonesimulator build/macos
cp "$target/aarch64-apple-ios/release/libgeofly_core.a" build/iphoneos/
cp "$target/aarch64-apple-ios-sim/release/libgeofly_core.a" build/iphonesimulator/
cp "$target-mac/release/geofly-probe" build/macos/
strip -S -x build/iphoneos/libgeofly_core.a build/iphonesimulator/libgeofly_core.a build/macos/geofly-probe 2>/dev/null
