#!/usr/bin/env bash
# Run the same driver against an AAR on a designated arm64 Android test target.
set -euo pipefail
: "${ANDROID_HOME:?Set ANDROID_HOME to the Android SDK}"
: "${ANDROID_SERIAL:?Select an arm64 test device or emulator with ANDROID_SERIAL}"
: "${WINK_AAR:?Set WINK_AAR to the release AAR}"
[[ $# == 3 && $1 == /* && $2 =~ ^(encode|decode)$ && $3 =~ ^[a-zA-Z0-9_-]+$ ]] ||
    { echo "Usage: $0 /absolute/corpus encode|decode ID" >&2; exit 2; }
root=$1
mode=$2
id=$3
here=$(cd "$(dirname "$0")" && pwd)
d8=${D8:-$ANDROID_HOME/build-tools/36.1.0/d8}
platform=${ANDROID_JAR:-$ANDROID_HOME/platforms/android-36.1/android.jar}
adb_target() { "$ANDROID_HOME/platform-tools/adb" -s "$ANDROID_SERIAL" "$@"; }
[[ $(adb_target shell getprop ro.product.cpu.abi | tr -d '\r') == arm64-v8a ]] ||
    { echo "Expected arm64-v8a" >&2; exit 2; }
[[ ! -e "$root/packets/$id" || $mode == decode ]] || { echo "Packet directory exists" >&2; exit 2; }
[[ ! -e "$root/restored/$id" || $mode == encode ]] || { echo "Restore directory exists" >&2; exit 2; }

work=$(mktemp -d)
guest=
cleanup() {
    if [[ $guest =~ ^/data/local/tmp/wink-[[:alnum:]]+$ ]]; then
        adb_target shell "rm -rf '$guest'" || true
    fi
    rm -rf "$work"
}
trap cleanup EXIT
unzip -p "$WINK_AAR" classes.jar > "$work/classes.jar"
unzip -p "$WINK_AAR" jni/arm64-v8a/libwink_transfer_jni.so > "$work/libwink_transfer_jni.so"
"${KOTLINC:-kotlinc}" -cp "$work/classes.jar" "$here/Conformance.kt" -include-runtime -d "$work/driver.jar"
"$d8" --min-api 24 --lib "$platform" --output "$work" "$work/classes.jar" "$work/driver.jar"

guest=$(adb_target shell 'mktemp -d /data/local/tmp/wink-XXXXXXXX' | tr -d '\r')
[[ $guest =~ ^/data/local/tmp/wink-[[:alnum:]]+$ ]] || exit 1
adb_target push "$work/classes.dex" "$work/libwink_transfer_jni.so" "$guest/"
if [[ $mode == encode ]]; then
    adb_target push "$root/input" "$guest/"
    result=packets
else
    adb_target shell "mkdir '$guest/input'"
    adb_target push "$root/input/cases.tsv" "$guest/input/"
    adb_target push "$root/packets" "$guest/"
    result=restored
fi
adb_target shell "CLASSPATH=$guest/classes.dex LD_LIBRARY_PATH=$guest app_process -Djava.io.tmpdir=$guest $guest ConformanceKt $guest $mode $id"
mkdir -p "$root/$result"
adb_target pull "$guest/$result/$id" "$root/$result/"
