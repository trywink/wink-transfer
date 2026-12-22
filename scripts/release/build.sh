#!/bin/bash
set -euo pipefail
platform=${1:?platform}
version=${2:?version}
out=${3:?output directory}
[[ "$out" == /* && "$version" =~ ^(0|[1-9][0-9]*)\.(0|[1-9][0-9]*)\.(0|[1-9][0-9]*)$ ]] || exit 2
cd "$(dirname "$0")/../.."
export CARGO_PROFILE_RELEASE_OPT_LEVEL=s
export CARGO_PROFILE_RELEASE_LTO=fat
export CARGO_PROFILE_RELEASE_CODEGEN_UNITS=1
export CARGO_PROFILE_RELEASE_PANIC=unwind
export CARGO_PROFILE_RELEASE_STRIP=debuginfo
export RUSTFLAGS="--remap-path-prefix=$HOME=/build --remap-path-prefix=$PWD=/source"
# The C ABI reports a panic as error 5, which only works if this profile unwinds.
if [[ "$platform" != web ]]; then
    CARGO_TARGET_DIR="$PWD/target/panic-check" cargo run --locked --release --example panic -j2
fi
case "$platform" in
    swift) scripts/release/apple.sh "$out" ;;
    swift-linux-arm64|swift-linux-x86_64)
        export CARGO_TARGET_DIR="${CARGO_TARGET_DIR:-$PWD/target/swift-linux}"
        cargo build --locked --release --features simd -j2
        python3 scripts/release/linux-swift.py "$out" "$version" "${platform#swift-linux-}" \
            "$CARGO_TARGET_DIR/release/libwink_transfer.a" ;;
    web) scripts/release/web.sh "$out" "$version" ;;
    android) scripts/release/android.sh "$out" "$version" ;;
    macos-arm64|macos-x86_64|linux-arm64|linux-x86_64)
        scripts/release/jvm.sh "$out" "$version" "$platform" ;;
    *) echo "Unsupported platform: $platform" >&2; exit 2 ;;
esac
