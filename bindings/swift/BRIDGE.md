# Swift bridge internals

These examples target the low-level `WinkTransferBridge` test module or the standalone Swift adapter. For applications, use the [SwiftPM file API](README.md).

Run `./build-xcframework.sh` before adding the Apple subdirectory as a local Swift Package dependency. The script builds the locked Rust static library for iOS arm64, iOS Simulator arm64 and macOS arm64 with `cargo -j2`, then creates `Artifacts/CWinkTransfer.xcframework`. Requires Xcode and those three installed Rust targets. No simulator is booted or modified. Run `swift test` in Apple afterward.

## WNKT1 packets

Choose a transform at the call site. A request expressed as `WinkTransfer.Selection<URL>` can be reused for sizing and writing. Pass the same receiver capabilities to both calls and keep the files stable.

```swift
let peer: WinkTransfer.Receiver = [.original, .webPLossless]
let source = WinkTransfer.Selection<URL>.png(screenshot, codec: .webPLossless)
let bytes = try WinkTransfer.packetSize(for: source, receiver: peer)
try WinkTransfer.compress(source, to: packet, receiver: peer)
let kind = try WinkTransfer.decompress(packet, to: newDirectory)
```

`packetSize` includes the 36-byte header and creates no file. The URL overloads pass only UTF-8 paths to Rust. Unchanged video streams through the core. Decompression creates a new directory containing `main` and optional `audio`. Use stable, absolute local file URLs in app-controlled directories. Rust refuses existing outputs with `WinkError.native(7)` and reports I/O failures as `.native(6)`.

In-memory calls accept the same selections. `Data` and scoped `UnsafeRawBufferPointer` inputs are borrowed synchronously. Returned `Data` takes ownership of native output and calls `wt_free` once. Foundation may inline tiny values and release the allocation immediately.

```swift
let packet = try WinkTransfer.compress(.audio(voiceData, codec: .brotli9))
let another = try imageData.withUnsafeBytes { bytes in
    try WinkTransfer.compress(.png(bytes, codec: .auto), receiver: [.original, .webPLossless])
}
if case .audio(let restored) = try WinkTransfer.restore(packet) {
    // Use the original voice bytes.
}
```

| Input | Supported choices beyond `.auto` and `.original` |
|---|---|
| `.raw(data)`, `.video(movie)` | None |
| `.png(image)` | `.webPLossless` for plain RGB8 or RGBA8, `.deltaBrotli6` for plain RGBA16 |
| `.audio(voice)` | `.brotli9` on the prepared audio bytes |
| `.video(movie, audio: voice)` | `.brotli9` on the separate audio bytes only |

`.auto` uses a compatible transform when it shortens the affected component. It can keep the original only if the receiver accepts `.original`. An explicit transform never falls back. An incompatible receiver or input, including a PNG with ancillary chunks, gives `WinkTransfer.CodecError.codecUnavailable` for a forced transform. `WinkTransfer.CodecError.noGain` means that no permitted transform shortened its component and keeping the original was disallowed. A smaller component can still produce a larger complete packet once the header is included. Check the measured size against your limit.

Omitting `codec:` keeps the existing `Media` cases and selects `.auto`. Omitting `receiver:` assumes `.all`. An empty set allows no encoding. Codec errors are separate so existing exhaustive switches over `WinkError` continue to compile. The original `kind:`, `pack`, `unpack` and `restore` signatures remain available. Link this adapter with the matching header and native library, which add codec selection exports to ABI version 1.

## Native recording preparation on Apple platforms

The Apple package provides a separate async `native:` overload on macOS 13 and iOS 16 or later. AVFoundation transcodes a local recording to a new playable file, using lossy codecs. Provide a fresh `.mp4` file for video or `.m4a` for audio.

```swift
try await WinkTransfer.compress(native: .video(recording, codec: .hevc900GOP5, audio: .aac32),
                                to: movie, receiver: [.hevc, .aac])
try await WinkTransfer.compress(native: .audio(voiceRecording, codec: .aac16),
                                to: voice, receiver: [.aac])
```

| Input | Output | Receiver requirements |
|---|---|---|
| One video, no audio | Silent HEVC MP4 | `.hevc` |
| One video with one audio track | HEVC MP4 with embedded mono AAC | `.hevc` and `.aac` |
| One audio track, no video | Mono AAC in M4A | `.aac` |

`NativeVideoCodec.auto` selects `.hevc900`, targeting 900 kbit/s. The experimental `.hevc900GOP5` requests a five-second maximum keyframe interval at the same rate. `NativeAudioCodec.auto` selects `.aac16` at 16 kbit/s and 16 kHz. `.aac32` targets 32 kbit/s and 24 kHz. Actual bit rates depend on the material. AAC priming and padding can affect reported audio duration.

`NativeReceiver` describes playback capabilities and defaults to `.all`. A missing required codec throws `WinkTransfer.CodecError.codecUnavailable`. Silent video ignores the audio profile. The source must be a nonempty regular file. The destination is published with mode 0600 after validation and never replaces an existing path.

The HEVC profiles require even coded dimensions from 2 through 16384, an integral presentation size and a full-frame clean aperture. A particular device may support a smaller range. The encoder must preserve coded and displayed dimensions, pixel aspect ratio and the preferred transform. The output must match the source track count and presentation time ranges. The timing tolerance is 2% of each range, with a 1 ms minimum and a 100 ms maximum. Use precise presentation duration when applying a recording limit. Some probes include AAC encoder priming and padding in standalone M4A lengths.

`WinkTransfer.PreparationError` reports native preparation failures without embedding source paths. An unreadable source gives `.invalidInput`. Multiple audio tracks and mismatched input kinds give `.unsupportedTracks`. An unrepresentable source geometry gives `.unsupportedDimensions`. Other failures are classified by phase as `.decoding`, `.encoding`, `.pipeline`, `.invalidOutput` or `.outputIO`. Invalid paths and existing destinations retain `WinkError.invalidPath` and `WinkError.native(7)`. Cancellation propagates as `CancellationError`.

Compare the result with your size budget before using it. To send a WNKT1 packet, call `try WinkTransfer.compress(.video(movie), to: packet)` or `try WinkTransfer.compress(.audio(voice), to: packet)` as a separate step. A movie with embedded sound is carried intact. `packetSize` measures prepared input only.

## Linux smoke

From the Rust crate directory, with Swift installed:

```sh
CARGO_TARGET_DIR=target-linux cargo build --locked --release -j2
swiftc -I bindings/swift bindings/swift/WinkTransfer.swift bindings/swift/smoke.swift -L target-linux/release -lwink_transfer -o target-linux/swift-smoke
LD_LIBRARY_PATH="$PWD/target-linux/release${LD_LIBRARY_PATH:+:$LD_LIBRARY_PATH}" target-linux/swift-smoke
```

The module map references the crate header directly. Linux SwiftPM cannot consume Apple's XCFramework binary target; use the commands above. Linux commands are documented, not executed on this macOS host.
