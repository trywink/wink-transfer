#!/bin/sh
set -eu
: "${ANDROID_NDK_HOME:?Set ANDROID_NDK_HOME to an installed NDK r28 or newer}"
: "${JAVA_HOME:?Set JAVA_HOME to a JDK}"
KOTLINC=${KOTLINC:-kotlinc}
cd "$(dirname "$0")/../.."
if [ -z "${ANDROID_JAR:-}" ]; then
  : "${ANDROID_HOME:?Set ANDROID_HOME or ANDROID_JAR}"
  ANDROID_JAR=$(find "$ANDROID_HOME/platforms" -name android.jar -type f | LC_ALL=C sort | tail -1)
fi
[ -f "$ANDROID_JAR" ] || { echo "Install an Android SDK platform or set ANDROID_JAR" >&2; exit 2; }
case $(uname -s) in
 Darwin) host=darwin-x86_64 ;;
 Linux) host=linux-x86_64 ;;
 *) exit 2 ;;
esac
bin="$ANDROID_NDK_HOME/toolchains/llvm/prebuilt/$host/bin"
cc="$bin/aarch64-linux-android24-clang"
export CARGO_TARGET_AARCH64_LINUX_ANDROID_LINKER="$cc"
export CARGO_TARGET_DIR="${WINK_ANDROID_TARGET_DIR:-$PWD/target}"
cargo build --locked --release --features simd --target aarch64-linux-android -j2
out="$CARGO_TARGET_DIR/android"
work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT
mkdir -p "$out" "$work/jni/arm64-v8a"
# Android's platform zlib may emit different Deflate bytes. Use the same
# locked stock implementation as the other exact PNG encoders.
zlib=$(cargo metadata --locked --format-version 1 | python3 -c '
import json, pathlib, sys
package = next(p for p in json.load(sys.stdin)["packages"] if p["name"] == "libz-sys")
print(pathlib.Path(package["manifest_path"]).parent / "src" / "zlib")
')
set --
for source in adler32 crc32 deflate inflate inftrees inffast trees zutil; do
    set -- "$@" "$zlib/$source.c"
done
"$cc" -std=c11 -Oz -DZ_SOLO -DSTDC -DNULL=0 -ffunction-sections -fdata-sections -fvisibility=hidden -fPIC -shared \
  "$@" -Wall -Wextra -Werror -Iinclude bindings/kotlin/wink_transfer_jni.c "$CARGO_TARGET_DIR/aarch64-linux-android/release/libwink_transfer.a" -Wl,--gc-sections -Wl,--exclude-libs,ALL -Wl,-z,defs -Wl,-z,max-page-size=16384 -Wl,-soname,libwink_transfer_jni.so -ldl -llog -lm -o "$work/jni/arm64-v8a/libwink_transfer_jni.so"
"$bin/llvm-strip" --strip-unneeded "$work/jni/arm64-v8a/libwink_transfer_jni.so"
"$KOTLINC" bindings/kotlin/WinkTransfer.kt bindings/kotlin/NativeFiles.kt \
  bindings/kotlin/LossyProfile.kt bindings/kotlin/AndroidTransfer.kt bindings/kotlin/AndroidCodecs.kt \
  -cp "$ANDROID_JAR" -jvm-target 1.8 -d "$work/classes.jar"
mkdir -p "$work/META-INF"
cp LICENSE "$work/META-INF/"
if [ -f THIRD_PARTY_NOTICES.md ]; then
    cp THIRD_PARTY_NOTICES.md "$work/META-INF/"
fi
cp bindings/kotlin/consumer-rules.pro "$work/proguard.txt"
echo '<manifest xmlns:android="http://schemas.android.com/apk/res/android" package="dev.trywink.transfer"><uses-sdk android:minSdkVersion="24"/></manifest>' >"$work/AndroidManifest.xml"
"$JAVA_HOME/bin/jar" cf "$out/wink-transfer.aar" -C "$work" .
