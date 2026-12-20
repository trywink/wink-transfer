# Swift Package Manager

Use the prebuilt **WinkTransfer** library on ARM64 Macs running macOS 11+, iOS 13+ and the ARM64 iOS simulator. On Linux, use the [prebuilt JVM package](../kotlin/README.md#kotlinjvm). [Swift on Linux](LINUX.md) is source-only.

## macOS and iOS

The examples use `1.2.3` as a placeholder. Replace it with a [published release](https://github.com/trywink/wink-transfer/releases).

In Xcode, add `https://github.com/trywink/wink-transfer.git`, choose **Exact Version** and link **WinkTransfer** to your app. For Swift tools 5.9+, use these entries in `Package.swift`.

```swift
// Package dependencies
.package(url: "https://github.com/trywink/wink-transfer.git", exact: "1.2.3")

// App target dependencies
.product(name: "WinkTransfer", package: "wink-transfer")
```

SwiftPM downloads the matching [XCFramework](https://github.com/trywink/wink-transfer/releases/download/1.2.3/CWinkTransfer.xcframework.zip) and verifies its checksum. This requires publicly accessible release assets.

### Local package

For private repositories or offline builds, download [WinkTransfer-SwiftPM.zip](https://github.com/trywink/wink-transfer/releases/download/1.2.3/WinkTransfer-SwiftPM.zip) with the authenticated GitHub CLI. Run these commands from the app project root.

```sh
gh release download 1.2.3 --repo trywink/wink-transfer --pattern WinkTransfer-SwiftPM.zip --dir vendor
unzip vendor/WinkTransfer-SwiftPM.zip -d vendor/WinkTransfer
```

In Xcode, choose **Add Local** and select `vendor/WinkTransfer`. In a SwiftPM project use `.package(path: "vendor/WinkTransfer")` and `.product(name: "WinkTransfer", package: "WinkTransfer")`.

## Run the example

The [Swift Testing example](Tests/FileTests/PNGExample.swift) checks that the packet is smaller for [this PNG](Tests/FileTests/Stripes.png) and that every restored pixel matches. Use Xcode 16+ on Apple silicon.

After extracting the [local package](#local-package), run the test from your project root.

```sh
swift test --package-path vendor/WinkTransfer --filter pngRoundTrip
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
