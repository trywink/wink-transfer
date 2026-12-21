# Choosing an encoding

All platforms support [Default](#default-encoding) and [Uncompressed](#uncompressed-encoding) for every file below. All can restore each other’s packets. The tables show what the **sender** can encode.

**✓** Included in the lossless core · **Native** Uses system encoders · **FFmpeg** Requires an installed encoder.

The native columns cover Swift on macOS and iOS, Kotlin on Android, and Kotlin/JVM on macOS and Linux. Browser columns show [tested conversions](../conformance/README.md). **All** means every browser tested on that OS. **—** means none could perform that conversion. **Check** means the source image decoder needs a runtime check.

## Images

| Input | Encoding | Lossy? | macOS | iOS | Android | JVM | Web · Mac | Web · Linux | Web · Windows |
| --- | --- | :---: | :---: | :---: | :---: | :---: | :---: | :---: | :---: |
| PNG RGB8 / RGBA8 | Lossless WebP | No | ✓ | ✓ | ✓ | ✓ | ✓ | ✓ | ✓ |
| PNG RGBA16 | Delta + Brotli 6 | No | ✓ | ✓ | ✓ | ✓ | ✓ | ✓ | ✓ |
| JPEG | Brotli 9 | No | ✓ | ✓ | ✓ | ✓ | ✓ | ✓ | ✓ |
| HEIC | Brotli 9 | No | ✓ | ✓ | ✓ | ✓ | ✓ | ✓ | ✓ |
| WebP | Brotli 9 | No | ✓ | ✓ | ✓ | ✓ | ✓ | ✓ | ✓ |
| JPEG | JPEG | Yes | Native | Native | Native | FFmpeg | All | All | All |
| HEIC | JPEG | Yes | Native | Native | Native | FFmpeg | Check | Check | Check |
| WebP | JPEG | Yes | Native | Native | Native | FFmpeg | Check | Check | Check |

Lossless PNG encoding restores the pixels and bit depth. Brotli restores the exact file bytes. JPEG conversion requires a decoder for the source image.

## Video

| Input | Encoding | Lossy? | macOS | iOS | Android | JVM | Web · Mac | Web · Linux | Web · Windows |
| --- | --- | :---: | :---: | :---: | :---: | :---: | :---: | :---: | :---: |
| MP4 | Uncompressed | No | ✓ | ✓ | ✓ | ✓ | ✓ | ✓ | ✓ |
| MP4 + M4A | Brotli 9 on audio | No | ✓ | ✓ | ✓ | ✓ | ✓ | ✓ | ✓ |
| MOV | Brotli 9 | No | ✓ | ✓ | ✓ | ✓ | ✓ | ✓ | ✓ |
| MOV, silent | H.264 → MP4 | Yes | Native | Native | Native | FFmpeg | All | Chrome | All |
| MOV with audio | H.264 → MP4 | Yes | Native | Native | Native | FFmpeg | Chrome, WebKit | — | Chrome, Edge |
| MOV | HEVC → MP4 | Yes | Native | Native | Native | FFmpeg | Chrome, WebKit | — | — |

A separate M4A track can shrink while the MP4 stays intact. Android requires an existing AAC track or silent video.

## Audio

| Input | Encoding | Lossy? | macOS | iOS | Android | JVM | Web · Mac | Web · Linux | Web · Windows |
| --- | --- | :---: | :---: | :---: | :---: | :---: | :---: | :---: | :---: |
| M4A (AAC) | Brotli 9 | No | ✓ | ✓ | ✓ | ✓ | ✓ | ✓ | ✓ |
| WAV | Brotli 9 | No | ✓ | ✓ | ✓ | ✓ | ✓ | ✓ | ✓ |
| WAV | AAC → M4A | Yes | Native | Native | Native | FFmpeg | Chrome, WebKit | — | Chrome, Edge |

Tests used Chrome 159, Firefox 162 and Playwright WebKit 27.2 on macOS, Chrome 158 and Firefox 162 on Linux, and Chrome 159, Firefox 162 and Edge 159 on Windows. WebKit results do not verify Safari. [Check available encoders](#optional-conversion) on the actual device.

[Compare default packet sizes and timings](PERFORMANCE.md) · [Swift example](#swift--ios-and-macos) · [Kotlin example](#kotlin--android-macos-and-linux) · [Web example](#web--javascript-and-typescript)

## Default Encoding

The default strategy selects a lossless encoding based on the input format and receiver capabilities. Omit `codec` or pass Swift `.default`, Kotlin `Codec.Default` or Web `Codec.DEFAULT`.

- **Images** — Eligible RGB8 and RGBA8 PNGs use lossless WebP. Eligible RGBA16 PNGs use pixel differences followed by Brotli 6. JPEG, HEIC and WebP files use Brotli 9.
- **Audio** — WAV and M4A use Brotli 9.
- **Video** — MOV uses Brotli 9. MP4 stays intact, with Brotli 9 applied only to a separate M4A track.

PNG transforms preserve pixel values and bit depth. The restored PNG can have different file bytes. Images with embedded color profiles or more than 16 MiB of decoded pixels skip the PNG transforms.

The default strategy compares payload sizes before adding headers. It keeps the input unchanged when a transform is ineligible or saves no space. For streamed files it makes this decision per block. If you restrict receiver capabilities, allow uncompressed packets for this fallback.

## Uncompressed Encoding

Use Swift `.uncompressed`, Kotlin `Codec.Uncompressed` or Web `Codec.UNCOMPRESSED` to skip compression. The file bytes stay intact.

## The WNKT Header

Every packet starts with a WNKT header, including packets created after an optional conversion. It identifies the version, media type and file lengths. The receiver reads the encoding from the packet and checks CRC32 to detect accidental corruption. You only need to call `restore`.

- **Up to 64 MiB** of combined input, one 36-byte header describes the entire payload.
- **Above 64 MiB**, a 32-byte stream header describes the files. Each 4 MiB block has its own 36-byte header and encoding. The final block of each file can be shorter. A 4-byte checksum closes the stream.

[Packet layout and field definitions](../src/WIRE.md)

## Optional conversion

Each client can request JPEG from JPEG, HEIC or WebP, AAC in M4A from WAV, and H.264 or HEVC in MP4 from MOV. **Restore returns the converted file.** Keep the source if you need the original.

| Platform | Check encoder support | Conversion |
| --- | --- | --- |
| iOS 16+ and macOS 13+ | `WinkTransfer.capabilities()` | ImageIO and AVFoundation |
| Android ARM64 | `AndroidTransfer.capabilities()` | Bitmap and MediaCodec |
| JVM on macOS and Linux | `DesktopTransfer(ffmpeg).capabilities()` | Installed FFmpeg encoders |
| Browsers on macOS, Linux and Windows | `await transfer.capabilities()` | Canvas and WebCodecs |

Check `jpeg`, `aac`, `h264` and `hevc` before offering a conversion. These flags describe encoder support. Source decoding, tracks, resolution and playback on the receiving device can still vary. The default lossless path works without those encoders.

## Swift · iOS and macOS

```swift
import WinkTransfer

let packet = try WinkTransfer.compress(.png(imageURL), to: packetURL, codec: .webPLossless)
let image = try WinkTransfer.restore(packet, to: newDirectoryURL)
```

## Kotlin · Android, macOS and Linux

```kotlin
import dev.trywink.transfer.WinkTransfer
import dev.trywink.transfer.WinkTransfer.Codec
import dev.trywink.transfer.WinkTransfer.Media

val packet = WinkTransfer.compress(Media.Png(imageFile), packetFile, codec = Codec.WebPLossless)
val image = WinkTransfer.restore(packet, newDirectory)
```

## Web · JavaScript and TypeScript

Use the [web package](INSTALLATION.md#web) in a Vite worker.

```js
import { Codec, Media, loadWinkTransfer } from '@trywink/transfer'
import wasmUrl from '@trywink/transfer/wink_transfer.wasm?url'

const transfer = await loadWinkTransfer(wasmUrl)
const packet = await transfer.compress(Media.png('capture.png'), { codec: Codec.WEBP_LOSSLESS })
const image = await transfer.restore(packet)
```
