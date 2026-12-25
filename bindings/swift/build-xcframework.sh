#!/bin/sh
set -eu
HERE=$(CDPATH= cd -- "$(dirname -- "$0")" && pwd)
ROOT=$(CDPATH= cd -- "$HERE/../.." && pwd)
# Match the minimum versions in Package.swift when compiling C dependencies.
export MACOSX_DEPLOYMENT_TARGET=11.0
export IPHONEOS_DEPLOYMENT_TARGET=13.0
export CARGO_TARGET_DIR="$ROOT/target-apple"
mkdir -p "$HERE/Artifacts"
work=$(mktemp -d "$HERE/Artifacts/.build-XXXXXXXX")
trap 'rm -rf "$work"' EXIT
mkdir "$work/headers"
cp -f "$ROOT/include/wink_transfer.h" "$work/headers/"
printf 'module CWinkTransfer { header "wink_transfer.h" export * }\n' > "$work/headers/module.modulemap"
# In one command, Cargo builds the four at the same time.
cargo build --manifest-path "$ROOT/Cargo.toml" --locked --features simd --release -j3 \
 --target aarch64-apple-ios --target aarch64-apple-ios-sim --target aarch64-apple-darwin \
 --target x86_64-apple-darwin
# Mac Catalyst, on its own: its first version for Apple silicon is 14.0, the one of macOS 11.
IPHONEOS_DEPLOYMENT_TARGET=14.0 cargo build --manifest-path "$ROOT/Cargo.toml" --locked --features simd --release -j3 \
 --target aarch64-apple-ios-macabi --target x86_64-apple-ios-macabi
# On Intel, macOS has two of each of these functions, and the plain name is the old one, with another layout. Rust asks for
# the new ones when it builds for macOS and not for Mac Catalyst, where it would read a wrong size for every file.
objcopy="$(rustc --print target-libdir)/../bin/rust-objcopy"
intel="$CARGO_TARGET_DIR/x86_64-apple-ios-macabi/release/libwink_transfer.a"
for name in stat fstat lstat fstatat statfs fstatfs opendir fdopendir readdir readdir_r; do
    set -- "$@" --redefine-sym "_$name=_$name\$INODE64"
done
"$objcopy" "$@" "$intel" "$work/intel.a"
# One library for every Mac, and another for the iPad apps that run on them with Mac Catalyst.
for platform in darwin ios-macabi; do
    mkdir "$work/$platform"
    lipo -create "$CARGO_TARGET_DIR/aarch64-apple-$platform/release/libwink_transfer.a" \
     "$CARGO_TARGET_DIR/x86_64-apple-$platform/release/libwink_transfer.a" -output "$work/$platform/libwink_transfer.a"
done
lipo "$work/ios-macabi/libwink_transfer.a" -replace x86_64 "$work/intel.a" -output "$work/ios-macabi/libwink_transfer.a"
xcodebuild -create-xcframework \
 -library "$CARGO_TARGET_DIR/aarch64-apple-ios/release/libwink_transfer.a" -headers "$work/headers" \
 -library "$CARGO_TARGET_DIR/aarch64-apple-ios-sim/release/libwink_transfer.a" -headers "$work/headers" \
 -library "$work/darwin/libwink_transfer.a" -headers "$work/headers" \
 -library "$work/ios-macabi/libwink_transfer.a" -headers "$work/headers" \
 -output "$work/CWinkTransfer.xcframework"
dest="$HERE/Artifacts/CWinkTransfer.xcframework"
rm -rf "$dest"
mv -f "$work/CWinkTransfer.xcframework" "$dest"
