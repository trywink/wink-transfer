#!/bin/sh
set -eu
[ "$#" -eq 2 ] || { echo "Usage: $0 OUT_DIR VERSION" >&2; exit 2; }
case "$2" in ''|*[!0-9A-Za-z._+-]*) echo "Invalid version" >&2; exit 2 ;; esac
root=$(CDPATH= cd -- "$(dirname -- "$0")/../.." && pwd)
export RUSTFLAGS="${RUSTFLAGS:-} --remap-path-prefix=$HOME=/build"
mkdir -p "$1"
out=$(CDPATH= cd -- "$1" && pwd)
export WINK_ANDROID_TARGET_DIR="${CARGO_TARGET_DIR:-$root/target/android-release}"
"$root/bindings/kotlin/android.sh"
cp -f "$WINK_ANDROID_TARGET_DIR/android/wink-transfer.aar" "$out/wink-transfer-android-$2.aar"
