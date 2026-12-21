# Swift on Linux

Use Swift 6.2 or newer on a native x86_64 or ARM64 Linux host with glibc. SwiftPM downloads the matching static library and checks its SHA-256 digest. The app needs neither Rust nor a separate Wink shared library at runtime.

## Add the package

Add these entries to the app’s `Package.swift`.

```swift
// Package dependencies
.package(url: "https://github.com/trywink/wink-transfer.git", exact: "0.1.1")

// Target dependencies
.product(name: "WinkTransfer", package: "wink-transfer")
```

Build with `swift build`. The [file API](README.md) supports compression, sizing and restoration. For example, restore a received packet into a new directory.

```swift
import Foundation
import WinkTransfer

func receive(_ packet: URL, into directory: URL) throws -> Media {
    try WinkTransfer.restore(TransferPacket(file: packet), to: directory)
}
```

Linux can restore the M4A and MP4 files sent by Apple clients. The optional AVFoundation and ImageIO conversions require Apple platforms.

## Test a local build

From the repository root, put the matching release archive in `bindings/swift/Artifacts/` and run `swift test --package-path bindings/swift`. Choose `CWinkTransfer-linux-arm64.artifactbundle.zip` or `CWinkTransfer-linux-x86_64.artifactbundle.zip`. Verify the archive against the release’s `SHA256SUMS` before using it locally.

To build that archive from source instead, use Rust, Python 3 and GNU binutils.

```sh
arch=$(uname -m)
if [ "$arch" = aarch64 ]; then arch=arm64; fi
scripts/release/build.sh "swift-linux-$arch" 0.0.0 "$PWD/bindings/swift/Artifacts"
swift test --package-path bindings/swift
```

Without a local archive, the source package uses the system library `libwink_transfer`. The release tag always uses prebuilt libraries.
