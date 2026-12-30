#!/bin/sh
set -eu
[ "$#" -eq 3 ] || { echo "Usage: $0 OUT_DIR VERSION CLASSIFIER" >&2; exit 2; }
case "$2" in ''|*[!0-9A-Za-z._+-]*) echo "Invalid version" >&2; exit 2 ;; esac
case "$(uname -s)-$(uname -m)" in
    Darwin-arm64) host=macos-arm64; extension=dylib ;;
    Darwin-x86_64) host=macos-x86_64; extension=dylib ;;
    Linux-aarch64|Linux-arm64) host=linux-arm64; extension=so ;;
    Linux-x86_64) host=linux-x86_64; extension=so ;;
    *) echo "Unsupported JVM host" >&2; exit 2 ;;
esac
[ "$host" = "$3" ] || { echo "Run on $3, current host is $host" >&2; exit 2; }
root=$(CDPATH= cd -- "$(dirname -- "$0")/../.." && pwd)
export RUSTFLAGS="${RUSTFLAGS:-} --remap-path-prefix=$HOME=/build"
mkdir -p "$1"
out=$(CDPATH= cd -- "$1" && pwd)
stage=$(mktemp -d "$out/.jvm-XXXXXXXX")
trap 'rm -rf "$stage"' EXIT

export WINK_JVM_TARGET_DIR="${CARGO_TARGET_DIR:-$root/target/jvm-release}"
export WINK_JVM_BUILD_DIR="$stage"
"$root/bindings/kotlin/build.sh"
mkdir -p "$stage/META-INF"
cp "$root/LICENSE" "$stage/META-INF/"
if [ -f "$root/THIRD_PARTY_NOTICES.md" ]; then
    cp "$root/THIRD_PARTY_NOTICES.md" "$stage/META-INF/"
fi
resource=dev/trywink/transfer/native
mkdir -p "$stage/$resource"
mv "$stage/libwink_transfer_jni.$extension" "$stage/$resource/"
"$JAVA_HOME/bin/jar" uf "$stage/wink-transfer.jar" -C "$stage" "$resource" -C "$stage" META-INF
if [ "$extension" = dylib ]; then
    python3 "$root/scripts/release/macos_jni.py" "$host" "$stage/wink-transfer.jar"
fi
# Exercise the exact packaged resource without an external JNI search path.
"$JAVA_HOME/bin/java" -Djava.library.path="$stage" -cp "$stage/wink-transfer.jar:$stage/smoke.jar" SmokeKt
mv -f "$stage/wink-transfer.jar" "$out/wink-transfer-$2-$host.jar"
