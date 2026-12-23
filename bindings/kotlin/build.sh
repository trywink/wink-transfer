#!/bin/sh
set -eu
: "${JAVA_HOME:?Set JAVA_HOME to a JDK with JNI headers}"
KOTLINC=${KOTLINC:-kotlinc}
CC=${CC:-cc}
HERE=$(CDPATH= cd -- "$(dirname -- "$0")" && pwd)
ROOT=$(CDPATH= cd -- "$HERE/../.." && pwd)
export CARGO_TARGET_DIR="${WINK_JVM_TARGET_DIR:-$ROOT/target}"
# As the Swift package. Without it the library asks for the macOS of the machine that built it.
[ "$(uname -s)" != Darwin ] || export MACOSX_DEPLOYMENT_TARGET=11.0
cargo build --manifest-path "$ROOT/Cargo.toml" --locked --release --features simd -j2
OUT="${WINK_JVM_BUILD_DIR:-$HERE/build}"
mkdir -p "$OUT"
case $(uname -s) in
 Darwin) JNI_OS=darwin; LIB=libwink_transfer_jni.dylib; LINK=-dynamiclib; STRIP=-x; LDFLAGS='-Wl,-fatal_warnings,-install_name,@rpath/libwink_transfer_jni.dylib,-dead_strip,-exported_symbol,_Java_dev_trywink_transfer_NativeFiles_*'; SYSTEM_LIBS='-lpthread -ldl -lm' ;;
 Linux) JNI_OS=linux; LIB=libwink_transfer_jni.so; LINK=-shared; STRIP=--strip-unneeded; LDFLAGS='-Wl,--gc-sections,--exclude-libs,ALL'; SYSTEM_LIBS='-lpthread -ldl -lm' ;;
 *) echo 'Supported desktop hosts: Linux and macOS' >&2; exit 1 ;;
esac
"$CC" -std=c11 -Os -Wall -Wextra -Werror -fPIC "$LINK" \
 -I"$JAVA_HOME/include" -I"$JAVA_HOME/include/$JNI_OS" -I"$ROOT/include" \
 "$HERE/wink_transfer_jni.c" "$CARGO_TARGET_DIR/release/libwink_transfer.a" "$LDFLAGS" \
 $SYSTEM_LIBS -o "$OUT/$LIB"
strip "$STRIP" "$OUT/$LIB"
"$KOTLINC" "$HERE/WinkTransfer.kt" "$HERE/NativeFiles.kt" "$HERE/LossyProfile.kt" "$HERE/DesktopTransfer.kt" "$HERE/FFmpeg.kt" -d "$OUT/wink-transfer.jar"
"$KOTLINC" -cp "$OUT/wink-transfer.jar" "$HERE/Smoke.kt" -include-runtime -d "$OUT/smoke.jar"
"$JAVA_HOME/bin/java" -Djava.library.path="$OUT" -cp "$OUT/wink-transfer.jar:$OUT/smoke.jar" SmokeKt
