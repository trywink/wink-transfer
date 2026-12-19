#!/bin/sh
set -eu
HERE=$(CDPATH= cd -- "$(dirname -- "$0")" && pwd)
ROOT=$(CDPATH= cd -- "$HERE/../.." && pwd)
export CARGO_TARGET_DIR="$ROOT/target-apple"
mkdir -p "$HERE/Apple/Artifacts" "$HERE/Apple/Sources/WinkTransfer"
cp -f "$HERE/WinkTransfer.swift" "$HERE/Apple/Sources/WinkTransfer/WinkTransfer.swift"
work=$(mktemp -d "$HERE/Apple/Artifacts/.build-XXXXXXXX")
trap 'rm -rf "$work"' EXIT
mkdir "$work/headers"
cp -f "$ROOT/include/wink_transfer.h" "$work/headers/"
printf 'module CWinkTransfer { header "wink_transfer.h" export * }\n' > "$work/headers/module.modulemap"
for target in aarch64-apple-ios aarch64-apple-ios-sim aarch64-apple-darwin; do
  cargo build --manifest-path "$ROOT/Cargo.toml" --locked --features simd --release --target "$target" -j2
done
xcodebuild -create-xcframework \
 -library "$CARGO_TARGET_DIR/aarch64-apple-ios/release/libwink_transfer.a" -headers "$work/headers" \
 -library "$CARGO_TARGET_DIR/aarch64-apple-ios-sim/release/libwink_transfer.a" -headers "$work/headers" \
 -library "$CARGO_TARGET_DIR/aarch64-apple-darwin/release/libwink_transfer.a" -headers "$work/headers" \
 -output "$work/CWinkTransfer.xcframework"
dest="$HERE/Apple/Artifacts/CWinkTransfer.xcframework"
rm -rf "$dest"
mv -f "$work/CWinkTransfer.xcframework" "$dest"
