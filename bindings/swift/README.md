# Swift Package Manager

The Swift package lives in `bindings/swift`. Use the same typed file API on macOS, iOS and Linux.

## macOS and iOS

Targets arm64 on macOS 11+, iOS 13+ and the iOS simulator. On Apple silicon with Xcode, Swift 5.9+ and Rust, run from the repository root.

```sh
rustup target add aarch64-apple-darwin aarch64-apple-ios aarch64-apple-ios-sim
./bindings/swift/build-xcframework.sh
swift test --package-path bindings/swift -j 2
```

In Xcode, add `bindings/swift` as a local package and select **WinkTransfer**. For a Swift package next to this checkout, add these entries to its manifest.

```swift
// Package dependencies
.package(name: "WinkTransfer", path: "../wink-transfer/bindings/swift")

// Target dependencies
.product(name: "WinkTransfer", package: "WinkTransfer")
```

## Linux

The source package links the Rust library through its C interface. The release XCFramework and the optional ImageIO and AVFoundation conversions are specific to Apple platforms. Tested with Swift 6.4 on Linux ARM64.

From the repository root, build the shared library and run the file and bridge tests.

```sh
CARGO_TARGET_DIR="$PWD/target-linux" cargo build --locked --release
lib="$PWD/target-linux/release"
export LD_LIBRARY_PATH="$lib${LD_LIBRARY_PATH:+:$LD_LIBRARY_PATH}"
swift test --package-path bindings/swift -Xlinker "-L$lib"
```

For a local SwiftPM dependency, use the same path and product shown above. Pass the library search path when building your app and make `libwink_transfer.so` available at runtime.

## Run the example

The [Swift Testing example](Tests/FileTests/PNGExample.swift) checks that the packet is smaller for [this PNG](Tests/FileTests/Stripes.png) and that every restored pixel matches. Use Xcode 16+ on Apple silicon.

With the [prebuilt Swift package](../../docs/INSTALLATION.md#swift), run the test from your project root.

```sh
swift test --package-path vendor/WinkTransfer --filter pngRoundTrip
```

From a source checkout, build the XCFramework above and run the same test.

```sh
swift test --package-path bindings/swift --filter pngRoundTrip
```

## Transfer a PNG

Use absolute local URLs and fresh output paths. Call these synchronous methods off the UI thread.

```swift
import Foundation
import WinkTransfer

func roundTrip(imageURL: URL, packetURL: URL, newDirectoryURL: URL) throws -> Media {
    let packet = try WinkTransfer.compress(.png(imageURL), to: packetURL)
    return try WinkTransfer.restore(packet, to: newDirectoryURL)
}
```

Send `packet.file` with your transport. On receipt, pass `TransferPacket(file: receivedURL)` to `restore`. Match `case let .png(file, _)` to get the image URL.

## Choose a codec

| Media | Additional codec choices beyond `.auto` and `.original` |
|---|---|
| `.png(image)` | `.webPLossless` for eligible RGB8 or RGBA8 images, `.deltaBrotli6` for eligible RGBA16 |
| `.jpeg(file)`, `.heic(file)`, `.webp(file)`, `.wav(file)`, `.mov(file)` | `.brotli9` on the entire file, restored byte for byte |
| `.audio(voice)` | `.brotli9` on M4A |
| `.videoWithAudio(movie, audio: voice)` | `.brotli9` on the separate M4A track |
| `.video(movie)`, `.raw(file)` | None |

Omit `codec:` for automatic selection. To force a codec, use the same options and unchanged files for measurement and compression.

```swift
let peer: Receiver = [.original, .webPLossless]
let source = Media.png(imageURL)
let bytes = try WinkTransfer.packetSize(for: source, codec: .webPLossless, receiver: peer)
let packet = try WinkTransfer.compress(source, to: packetURL, codec: .webPLossless, receiver: peer)
```

`packetSize` includes all headers. For combined input over 64 MiB the file API streams automatically in 4 MiB blocks. PNG files above this threshold travel unchanged.

An incompatible input or receiver throws `CodecError.codecUnavailable`. A forced transform that saves no space throws `CodecError.noGain`.

## Opt in to lossy conversion

On macOS 13+ and iOS 16+, `compressLossy` packages a converted file. **Restoration returns the converted file.** Keep the original and check that the recipient can play the result.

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

Use JPEG quality 0–1 with a single ImageIO frame up to 32 megapixels without an alpha channel. WAV requires one decodable audio track. For M4A playback duration, use the valid sample count from `AVAudioFile.length` because encoded AAC packets can include priming and padding. MOV requires one even-sized video track and at most one audio track. Device codec support varies. Catch `ImagePreparationError` or `PreparationError` for conversion failures.
