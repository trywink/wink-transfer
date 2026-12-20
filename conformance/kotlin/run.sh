#!/usr/bin/env bash
set -euo pipefail
: "${WINK_JAR:?Set WINK_JAR to the packaged JAR for this host}"
here=$(cd "$(dirname "$0")" && pwd)
work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT
"${KOTLINC:-kotlinc}" -cp "$WINK_JAR" "$here/Conformance.kt" -include-runtime -d "$work/driver.jar"
"${JAVA_HOME:+$JAVA_HOME/bin/}java" -cp "$work/driver.jar:$WINK_JAR" ConformanceKt "$@"
