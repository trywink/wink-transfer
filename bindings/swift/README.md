# Swift Package Manager

Build on Apple silicon with Xcode, Swift 5.9 or later and Rust. The package supports arm64 on macOS 11+, iOS 13+ and the iOS simulator.

From the repository root, build the local package before adding it to Xcode or SwiftPM.

```sh
rustup target add aarch64-apple-darwin aarch64-apple-ios aarch64-apple-ios-sim
./bindings/swift/build-xcframework.sh
swift test --package-path bindings/swift/Apple -j 2
```

In Xcode, add `bindings/swift/Apple` as a local package and select **WinkTransfer**. For a Swift package next to this checkout, add these entries to its manifest.

```swift
// Package dependencies
.package(name: "WinkTransfer", path: "../wink-transfer/bindings/swift/Apple")

// Target dependencies
.product(name: "WinkTransfer", package: "WinkTransfer")
```

## Transfer a PNG

Use absolute local file URLs. The input must exist. Choose a new packet file and a new output directory. Run this synchronous work off the UI thread.

```swift
import Foundation
import WinkTransfer

func roundTrip(imageURL: URL, packetURL: URL, newDirectoryURL: URL) throws -> Media {
    let packet = try WinkTransfer.compress(.png(imageURL), to: packetURL)
    return try WinkTransfer.restore(packet, to: newDirectoryURL)
}
```

Send `packet.file` through your transport. At the receiving end, wrap the downloaded file with `TransferPacket(file: receivedURL)`. Restoration checks the packet and returns the reconstructed files as `Media`. For example, match `case let .png(file, _)` to read the image URL.

| Media | Additional codec choices beyond `.auto` and `.original` |
|---|---|
| `.png(image)` | `.webPLossless` for eligible RGB8 or RGBA8 images, `.deltaBrotli6` for eligible RGBA16 |
| `.audio(voice)` | `.brotli9` on M4A |
| `.videoWithAudio(movie, audio: voice)` | `.brotli9` on the separate M4A track |
| `.video(movie)`, `.raw(file)` | None |

For a restricted receiver, use the same options and unchanged files when measuring and writing.

```swift
let peer: Receiver = [.original, .webPLossless]
let source = Media.png(imageURL, codec: .auto)
let bytes = try WinkTransfer.packetSize(for: source, receiver: peer)
let packet = try WinkTransfer.compress(source, to: packetURL, receiver: peer)
```

The size includes the 36-byte header. Automatic selection can keep the original when permitted. A forced codec can throw `CodecError.codecUnavailable` or `CodecError.noGain`.

[Bridge internals and standalone Linux smoke test](BRIDGE.md)
