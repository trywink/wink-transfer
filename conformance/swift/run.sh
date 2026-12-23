#!/bin/bash
set -eu
here=$(cd "$(dirname "$0")" && pwd)
if [[ $# != 3 || $1 != /* || ( $2 != encode && $2 != decode ) ]]; then
    echo "Usage: $0 /absolute/root encode|decode ID" >&2
    exit 2
fi
if [[ -n ${WINK_SWIFT_PACKAGE:-} ]]; then
    WINK_SWIFT_PACKAGE=$(cd "$WINK_SWIFT_PACKAGE" && pwd)
    export WINK_SWIFT_PACKAGE
fi
cd "$here/Driver"
if [[ -z ${WINK_SIMULATOR_UDID:-} ]]; then
    exec swift run -c release -j 2 TransferConformance "$@"
fi
sdk=$(xcrun --sdk iphonesimulator --show-sdk-path)
flags=(-c release -j 2 --sdk "$sdk" --triple arm64-apple-ios16.0-simulator --scratch-path .build/ios)
swift build "${flags[@]}" --product TransferConformance
bin=$(swift build "${flags[@]}" --show-bin-path)
# Standalone: the device does not need to be started.
exec xcrun simctl spawn --standalone "$WINK_SIMULATOR_UDID" "$bin/TransferConformance" "$@"
