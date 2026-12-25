#!/bin/sh
set -eu

case "${1:-}" in
    /*) out=$1 ;;
    *) echo "Usage: $0 /absolute/output/directory" >&2; exit 2 ;;
esac
root=$(CDPATH= cd -- "$(dirname -- "$0")/../.." && pwd)
swift_dir="$root/bindings/swift"
mkdir -p "$out"
stage=$(mktemp -d "$out/.apple-XXXXXXXX")
trap 'rm -rf "$stage"' EXIT

# Keep standalone builds consistent with the shared release profile.
export CARGO_PROFILE_RELEASE_OPT_LEVEL=s
export CARGO_PROFILE_RELEASE_LTO=fat
export CARGO_PROFILE_RELEASE_CODEGEN_UNITS=1
export CARGO_PROFILE_RELEASE_PANIC=unwind
export CARGO_PROFILE_RELEASE_STRIP=debuginfo

"$swift_dir/build-xcframework.sh"
# Cargo's profile does not strip debug symbols from prebuilt Rust libraries.
# Strip only the distribution copy and retain all external linker symbols.
cp -R "$swift_dir/Artifacts/CWinkTransfer.xcframework" "$stage/"
for library in "$stage"/CWinkTransfer.xcframework/*/libwink_transfer.a; do
    xcrun strip -S -x "$library"
done

archive=CWinkTransfer.xcframework.zip
(
    cd "$stage"
    # SwiftPM expects the XCFramework directly at the archive root.
    # Normalize file order and dates so repacking the same binaries is stable.
    export TZ=UTC
    find CWinkTransfer.xcframework -type f -exec touch -t 200001010000 {} +
    find CWinkTransfer.xcframework -type f | LC_ALL=C sort | /usr/bin/zip -q -9 -X "$archive" -@
)
unzip -tq "$stage/$archive"
# Package the same tracked Swift sources as the remote manifest.
package="$stage/package"
mkdir -p "$package/bindings/swift"
cp "$root/LICENSE" "$root/THIRD_PARTY_NOTICES.md" "$stage/$archive" "$package/"
mkdir -p "$package/bindings/swift/Sources"
cp -R "$swift_dir/Sources/WinkTransfer" "$swift_dir/Sources/WinkTransferBridge" "$package/bindings/swift/Sources/"
cp -R "$swift_dir/Tests" "$package/bindings/swift/"
python3 "$root/scripts/release/swift-manifest.py" --local 0.0.0 "$stage/$archive" > "$package/Package.swift"

bundle=WinkTransfer-SwiftPM.zip
(
    cd "$package"
    export TZ=UTC
    find . -type f -exec touch -t 200001010000 {} +
    find . -type f | LC_ALL=C sort | /usr/bin/zip -q -9 -X "$stage/$bundle" -@
)
# Run from the extracted download so tests exercise the optimized binary.
unzip -q "$stage/$bundle" -d "$stage/consumer"
swift test --package-path "$stage/consumer" -j 2
# The same tests as an iPad app runs on a Mac. Only Xcode builds for Mac Catalyst.
(
    cd "$stage/consumer"
    xcodebuild test -quiet -scheme WinkTransfer -destination 'platform=macOS,variant=Mac Catalyst' \
        -derivedDataPath "$stage/catalyst" -jobs 2 CODE_SIGN_IDENTITY=-
)
swift package compute-checksum "$stage/$archive"
mv -f "$stage/$archive" "$stage/$bundle" "$out/"
