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

## Run the example

After building the XCFramework above, run the [SwiftPM example](example/Sources/main.swift) from the repository root.

```sh
swift run --package-path bindings/swift/example -j 2 PNGExample
```

The example creates a one-pixel grayscale PNG, packs it, restores it and checks that this pass-through image is byte-for-byte identical. It prints `PNG OK` and removes its temporary files.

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
| `.jpeg(file)`, `.heic(file)`, `.webp(file)`, `.wav(file)`, `.mov(file)` | `.brotli9` on the entire file, restored byte for byte |
| `.audio(voice)` | `.brotli9` on M4A |
| `.videoWithAudio(movie, audio: voice)` | `.brotli9` on the separate M4A track |
| `.video(movie)`, `.raw(file)` | None |

Omit `codec:` for automatic selection. To force a codec, pass the same `Codec` to both calls and keep the input unchanged. The example below requires an eligible PNG and a receiver that supports lossless WebP.

```swift
let peer: Receiver = [.original, .webPLossless]
let source = Media.png(imageURL)
let bytes = try WinkTransfer.packetSize(for: source, codec: .webPLossless, receiver: peer)
let packet = try WinkTransfer.compress(source, to: packetURL, codec: .webPLossless, receiver: peer)
```

The size includes the 36-byte header. Automatic selection can keep the original when permitted. An incompatible input or receiver throws `CodecError.codecUnavailable`. A forced transform that saves no space throws `CodecError.noGain`. A separate `codec:` argument takes precedence over a codec embedded in older `Media` calls.

For example, `try WinkTransfer.compress(.mov(movieURL), to: packetURL, codec: .brotli9)` compresses the entire MOV file without transcoding. Match `case let .mov(file)` after restoration.

[Bridge internals and standalone Linux smoke test](BRIDGE.md)

## Opt in to lossy conversion

On macOS 13+ and iOS 16+, call `compressLossy` only when the recipient can play the converted format. This async operation makes a temporary derivative and packages it. Restoration returns **the derivative**. Retain the source if you need the original. Ordinary `compress` never selects these conversions.

```swift
let packet = try await WinkTransfer.compressLossy(
    .heic(photoURL), to: packetURL, codec: .jpeg(quality: 0.8)
)
let converted = try WinkTransfer.restore(packet, to: newDirectoryURL)
guard case let .jpeg(photo) = converted else { throw CodecError.codecUnavailable }
```

| Input | Explicit choice | Restored file |
|---|---|---|
| `.jpeg`, `.heic`, `.webp` | `.jpeg(quality: 0.8)` | `.jpeg` with orientation, other metadata may be lost |
| `.wav` | `.aac32` | `.audio` containing mono AAC in M4A, 24 kHz, target 32 kbit/s |
| `.mov` | `.hevc900` | `.video` containing HEVC in MP4, target 900 kbit/s, optional embedded mono AAC |

JPEG quality ranges from 0 to 1. ImageIO must support the source, with one frame, no alpha channel and at most 32 megapixels. AVFoundation requires one audio track for WAV or one video track with even dimensions and at most one audio track for MOV. Device codec support varies. Catch `ImagePreparationError` or `PreparationError` for conversion failures. An incompatible pairing throws `CodecError.codecUnavailable`. Packet size and playback quality depend on the input. The packet receiver options concern WNKT1 compression only.
