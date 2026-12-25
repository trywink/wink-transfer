# Swift Package Manager

Use the prebuilt **WinkTransfer** library on macOS 11+ and Mac Catalyst 14+ with Apple silicon or Intel, iOS 13+ and the iOS simulator of a Mac with Apple silicon. For Linux ARM64 and x86_64, see [Swift on Linux](LINUX.md).

## macOS and iOS

The examples use [release 0.1.5](https://github.com/trywink/wink-transfer/releases/tag/0.1.5).

In Xcode, add `https://github.com/trywink/wink-transfer.git`, choose **Exact Version** and link **WinkTransfer** to your app. For Swift tools 5.9+, use these entries in `Package.swift`.

```swift
// Package dependencies
.package(url: "https://github.com/trywink/wink-transfer.git", exact: "0.1.5")

// App target dependencies
.product(name: "WinkTransfer", package: "wink-transfer")
```

SwiftPM downloads the matching XCFramework and verifies its checksum.

The package includes a [privacy manifest](Sources/WinkTransfer/PrivacyInfo.xcprivacy), and Xcode adds it to your app. It declares that Wink Transfer reads the type and size of the files you give it, and that it collects no data. The package of 0.1.3 and earlier does not have it. A static library cannot carry a manifest, so if you link `libwink_transfer.a` without this package, add the same entries to your app’s own.

## Run the example

The [Swift Testing example](Tests/FileTests/PNGExample.swift) checks that the packet is smaller for [this PNG](Tests/FileTests/Stripes.png) and that every restored pixel matches. Use Xcode 16+. Download the standalone package with its bundled test into a fresh directory.

```sh
curl -fLO https://github.com/trywink/wink-transfer/releases/download/0.1.5/WinkTransfer-SwiftPM.zip
unzip WinkTransfer-SwiftPM.zip -d WinkTransfer
swift test --package-path WinkTransfer --filter pngRoundTrip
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

Send `packet.file` with your transport. On receipt, pass `TransferPacket(file: receivedURL)` to `restore`. Match `case let .png(file)` to get the image URL.

## Choose a codec

| Media | Additional codec choices beyond `.default` and `.uncompressed` |
|---|---|
| `.png(image)` | `.webPLossless` for eligible RGB8 or RGBA8 images, `.deltaBrotli6` for eligible RGBA16, `.pngExact` for eligible PNGs with an iDOT chunk |
| `.wav(file)` | `.deltaPcm` for canonical 16-bit PCM or `.brotli9` on the entire file |
| `.jpeg(file)`, `.heic(file)`, `.webp(file)`, `.mov(file)`, `.raw(file)` | `.brotli9` on the entire file, restored byte for byte |
| `.audio(voice)` | `.brotli9` on M4A |
| `.videoWithAudio(movie, audio: voice)` | `.brotli9` on the separate M4A track |
| `.video(movie)` | None |

Use `Media` to identify the files. Both `compress` and `packetSize` use `codec: .default` when you omit the argument. To force a codec, use the same options and unchanged files for measurement and compression.

```swift
let peer: Receiver = [.uncompressed, .webPLossless]
let source = Media.png(imageURL)
let bytes = try WinkTransfer.packetSize(for: source, codec: .webPLossless, receiver: peer)
let packet = try WinkTransfer.compress(source, to: packetURL, codec: .webPLossless, receiver: peer)
```

`packetSize` includes all headers. For combined input over 64 MiB the file API streams automatically in 4 MiB blocks. Large PNGs travel unchanged and large WAVs use Brotli or unchanged blocks. Both `.pngExact` and `.deltaPcm` restore the exact source bytes and require the complete file to fit within 64 MiB. Automatic selection can use either unless you omit it from an explicit receiver list.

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
| `.mov` | `.h264900` | `.video` containing H.264 in MP4, target 900 kbit/s, optional embedded mono AAC |
| `.mov` | `.hevc900` | `.video` containing HEVC in MP4, target 900 kbit/s, optional embedded mono AAC |

### Check native encoders

Call `WinkTransfer.capabilities()` off the UI thread before offering a conversion. Its `ConversionCapabilities` result has four Boolean properties. `jpeg` checks the ImageIO destination list. `aac` checks mono encoding at 24 kHz and 32 kbit/s. `h264` and `hevc` each test a 640 × 360 encoder at 900 kbit/s.

These checks describe this device at the time of the call. Decoding the input, accepting its dimensions and track layout, and playback on another device can still fail. Handle conversion errors and keep the original file available.

For a MOV with audio, check both encoders. A silent movie only requires the video encoder. The converted MP4 keeps audio as mono AAC at 24 kHz with a 32 kbit/s target. Give the restored file an `.mp4` extension before playback with AVFoundation.

```swift
let encoders = WinkTransfer.capabilities()
guard encoders.h264 && encoders.aac else { throw CodecError.codecUnavailable }
let packet = try await WinkTransfer.compressLossy(.mov(source), to: packetURL, codec: .h264900)
let media = try WinkTransfer.restore(packet, to: newDirectoryURL)
guard case let .video(movie) = media else { throw CodecError.codecUnavailable }
try FileManager.default.moveItem(at: movie, to: movie.appendingPathExtension("mp4"))
```

Use JPEG quality 0–1 with a single ImageIO frame up to 32 megapixels without an alpha channel. WAV requires one decodable audio track. For M4A playback duration, use the valid sample count from `AVAudioFile.length` because encoded AAC packets can include priming and padding. MOV requires one even-sized video track and at most one audio track. Device codec support varies. Catch `ImagePreparationError` or `PreparationError` for conversion failures.

## Convert a recording before transfer

On macOS 13+ and iOS 16+, use AVFoundation to write a new playable file. These conversions are lossy. Keep the original and choose a fresh destination.

```swift
let voice = try await WinkTransfer.transcode(.aac16(m4aURL), to: voiceURL)
let movie = try await WinkTransfer.transcode(.h264900AAC16(mp4URL), to: movieURL)
let packet = try WinkTransfer.compress(movie, to: packetURL)
```

Use a single audio track for M4A, or one video track and at most one audio track for MP4. Silent video stays silent. The targets are mono AAC at 16 kbit/s and H.264 at 900 kbit/s. Choose `.hevc900AAC16(mp4URL)` for HEVC at the same target bitrate. Encoding depends on device support. Restoring the packet returns the converted recording.


To diagnose a failed conversion without logging a filename or system error message, call `RecordingFailureStage.classify(error)` inside `catch`. For example, `.encoding` indicates an encoder failure, `.validation` indicates that the generated file failed playback checks, and `.output` covers storage errors and existing destinations. Handle `.cancelled` separately from failures.

For the exact operation, use the `transcode(_:to:diagnostics:)` overload. The callback receives one `RecordingDiagnostic` on failure and none on cancellation. Its `stage` distinguishes malformed destination paths from input errors. The optional original `cause` can contain private paths. Keep it local and never print it. The system log contains only the codec, operation, approved error domains and numeric codes, with up to two underlying causes.
