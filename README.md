# Wink Transfer

Transfer prepared files with the same v1 packet on Swift, Kotlin and web. Rust implements the reversible transforms, packet and C ABI. On Apple platforms a separate native overload prepares an MP4 or M4A from a local URL.

## Build and test

Use Rust with Cargo and a C compiler. Swift, Node and FFmpeg are needed only for the corresponding examples. From this directory run

```sh
cargo test --locked
cargo test --locked --features simd
cargo build --locked --release --features simd
cc -std=c11 -Iinclude examples/portable.c -Ltarget/release -lwink_transfer -o target/portable
DYLD_LIBRARY_PATH=target/release LD_LIBRARY_PATH=target/release ./target/portable
swiftc -I bindings/swift -L target/release -l wink_transfer bindings/swift/WinkTransfer.swift bindings/swift/smoke.swift -o target/swift-smoke
DYLD_LIBRARY_PATH=target/release ./target/swift-smoke
cargo build --locked --release --target wasm32-unknown-unknown
node bindings/wasm/smoke.mjs target/wasm32-unknown-unknown/release/wink_transfer.wasm
```

See [the wire format](docs/WIRE.md) and [the C header](include/wink_transfer.h). Call wt_free once for each owning buffer. Swift takes ownership of native output with Data(bytesNoCopy:). Foundation may inline small values. JavaScript and Kotlin return independent copies. Run off the UI thread. The scalar implementation is the default. The simd feature selects an internal NEON predictor on compatible ARM64 CPUs. No SIMD kernels are exposed in the public API.

## Scope

| Kind | Main input | Separate input | On unpack |
|---|---|---|---|
| 0 | Opaque bytes | None | Same bytes |
| 1 | PNG | None | Original bytes or equivalent PNG pixels and depth |
| 2 | AAC in M4A | None | Same M4A bytes |
| 3 | Video track in MP4 | Optional M4A | Same separate tracks |

The caller handles capture, transcode, mux, encryption, negotiation and network limits. The core accepts at most 64 MiB combined input, excluding the packet header. Unsupported images and images with ancillary chunks including color profiles are carried unchanged. Pixel transforms currently cover at most 16 MiB decoded. Use the original file when the complete packet including overhead does not save space and the endpoint can handle the original format. A packet checksum detects corruption. Validate peer authentication and permissions separately before unpacking. Authenticate the sender and verify the resulting media in the host before use.

The reference FFmpeg shell example generates local synthetic tracks and remuxes them. It is not a native encoder implementation. No user media or credentials are required.

## Compression API

Use these calls off the main thread to produce v1 packets from prepared tracks or PNG files. The original calls select a compatible transform automatically.

| Platform | Compress | Restore |
|---|---|---|
| Swift on iOS and macOS | `try WinkTransfer.compress(.video(video, audio: voice))` | `try WinkTransfer.restore(packet)` |
| Kotlin on Android | `WinkTransfer.compress(WinkTransfer.Media.Video(video, voice))` | `WinkTransfer.decompress(packet).asMedia()` |
| Browser | `wink.compress({kind: Kind.VIDEO, input: video, audio: voice})` | `wink.decompress(packet)` |

For Swift use [the Apple package](bindings/swift/README.md) or link the C module directly on Linux. For Kotlin see [Android and JVM](bindings/kotlin/README.md). For web serve wink.mjs and the WASM binary built above with the application. Import loadWink and Kind from wink.mjs. Initialize once with `const wink = await loadWink(await fetch('./wink_transfer.wasm'))` and use Uint8Array inputs. TypeScript declarations are included. Keep the adapter and WASM binary on the same release. Windows remains a future target.

## Choose a codec

The receiving endpoint can supply a typed set of supported formats. The default assumes all v1 formats. Auto can retain the original input when supported. An explicit codec either produces that representation or raises a typed error. `CodecUnavailable` means that the input, recipient or platform cannot use it. `NoGain` means a v1 transform failed to shrink its component. Check the final packet length, including the 36-byte header, before sending it.

### Swift

```swift
try WinkTransfer.compress(.png(file, codec: .webPLossless),
                          to: packet, receiver: [.original, .webPLossless])
```

The [Apple overload](bindings/swift/README.md) writes a playable file. The following example requests HEVC at 900 kbit/s with a five-second maximum keyframe interval, and mono AAC at 32 kbit/s if the source has audio.

```swift
try await WinkTransfer.compress(native: .video(source, codec: .hevc900GOP5, audio: .aac32),
                                to: mp4, receiver: [.hevc, .aac])
```

### Kotlin

```kotlin
import dev.trywink.transfer.WinkTransfer
import dev.trywink.transfer.WinkTransfer.Codec
import dev.trywink.transfer.WinkTransfer.Media

WinkTransfer.compress(Media.Audio(m4a, codec = Codec.Brotli9),
                      packet, receiver = setOf(Codec.Original, Codec.Brotli9))
```

### Browser

```js
import { Codec, Kind, loadWink } from "./wink.mjs"
const wink = await loadWink(await fetch("./wink_transfer.wasm"))
const packet = wink.compress({kind: Kind.PNG, input: pixelsInPng,
  codec: Codec.WEBP_LOSSLESS, receiver: [Codec.ORIGINAL, Codec.WEBP_LOSSLESS]})
```

Use a prepared PNG, a borrowed WASM handle or an OPFS path. See the [type declarations](bindings/wasm/wink.d.mts) and [codec reference](docs/CODECS.md). A PNG with an embedded color profile remains intact in auto mode. V1 never drops its profile to force a pixel transform. Video packets can compress a separate audio track. The MP4 bytes stay intact in this format.

## Input lifetime and local files

Swift borrows Data or UnsafeRawBufferPointer for a synchronous call. Kotlin accepts direct ByteBuffer slices of the remaining range. Keep input alive and unchanged through the call. Kotlin ByteArray inputs use snapshots.

On Apple platforms, Linux and Android use absolute local paths in stable, app-controlled directories. Pass an existing regular file, optional separate nonempty audio file for video, and an unused output path. Decompression publishes a new directory containing main and optionally audio. Original files stay intact. The unchanged video track streams in 64 KiB chunks. Image and audio codecs allocate working memory.

In a web DedicatedWorker, use OPFS root file names for input and await compress or decompress. Remove returned files after use. For in-memory producers, allocate a handle with wink.allocate(length), fill wink.view(handle) directly, then compress using handles and call wink.release(handle) in finally. Use one instance per worker. Reacquire views after any operation that can grow memory or release a handle. Never retain or transfer a view across those operations. External Uint8Array inputs are staged once in WASM. Use either handles or arrays for both tracks.

### Measure a file without producing a packet

```swift
let source = WinkTransfer.Media<URL>.video(movie, audio: voice)
let bytes = try WinkTransfer.packetSize(for: source)
try WinkTransfer.compress(source, to: destination)
```

The size includes the 36-byte header before encryption. The measurement uses the same codec selection as file compression. It reads no video payload. Images and separate audio require codec work, so use the resulting file size if already compressing. A complete movie with embedded sound is passed through. Only a separate audio track can be compressed independently. In Rust use packet_size, or wt_packet_size in the C ABI.
