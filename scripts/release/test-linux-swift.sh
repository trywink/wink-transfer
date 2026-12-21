#!/bin/bash
# Test the local equivalent of the tagged SwiftPM dependency without a Rust toolchain.
set -euo pipefail
archive=${1:?path to the Linux artifact bundle ZIP}
stage=$(mktemp -d)
trap 'rm -rf "$stage"' EXIT
mkdir -p "$stage/package/bindings/swift" "$stage/driver" "$stage/corpus/input"
cp "$archive" "$stage/package/"
cp -R bindings/swift/{Sources,Tests} "$stage/package/bindings/swift/"
python3 scripts/release/swift-manifest.py --local 0.0.0 "$archive" >"$stage/package/Package.swift"
cp -R conformance/swift/Driver/{Sources,Package.swift} "$stage/driver/"
cp conformance/recordings/{voice.m4a,movie.mp4} "$stage/corpus/input/"
printf 'voice\taudio\tvoice.m4a\t-\nmovie\tvideo\tmovie.mp4\t-\n' >"$stage/corpus/input/cases.tsv"
# Swift 6.4.4, multi-architecture Linux image.
docker run --rm --network none -v "$stage:/input:ro" \
    swift@sha256:59c13ac6d7906b5e6ce9a8c2173c561ff8e21b9a0da3273a4953d880b3c89b1e \
    bash -euc '
        cp -R /input /tmp/test
        cd /tmp/test
        swift test --package-path package -j 2
        export WINK_SWIFT_PACKAGE="$PWD/package"
        swift build --package-path driver -j 2 -c release
        driver=.build/release/TransferConformance
        "driver/$driver" "$PWD/corpus" encode linux
        "driver/$driver" "$PWD/corpus" decode linux
        cmp corpus/input/voice.m4a corpus/restored/linux/linux/voice/main
        cmp corpus/input/movie.mp4 corpus/restored/linux/linux/movie/main
    '
