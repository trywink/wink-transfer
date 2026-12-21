# Choosing an encoding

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

## Measured examples

[Default encoding measurements](PERFORMANCE.md) include packet overhead for synthetic inputs above 10 MB. Optional conversions were measured separately on samples around 10 MB. Their results depend on the encoder and settings.

| Media | Input | Encoding → restored format | Lossy? | Measured savings |
| --- | --- | --- | --- | ---: |
| Image | PNG, RGB8 or RGBA8 | Lossless WebP → PNG | No | 24.14% on RGB8 |
| Image | PNG, RGBA16 | Delta + Brotli 6 → PNG | No | 10.52% |
| Image | JPEG | JPEG → JPEG | Yes | Swift 24.81% · JVM 56.29% · Web 66.80% |
| Image | HEIC | JPEG → JPEG | Yes | Swift 17.09% · JVM 57.10% · Chrome could not decode |
| Image | WebP | JPEG → JPEG | Yes | Swift 24.47% · JVM 56.75% · Web 66.50% |
| Audio | AAC in M4A | Brotli 9 → M4A | No | 37.91% on synthesized music |
| Audio | WAV speech | Brotli 9 → WAV | No | 14.93% |
| Audio | WAV speech | AAC → M4A | Yes | Swift 95.72% at 32 kb/s · JVM 82.60% at 128 kb/s |
| Video | MP4 + separate M4A | Brotli 9 on audio → MP4 + M4A | No | 0.03% |
| Video | MOV | Brotli 9 → MOV | No | 0.14% |
| Video | MOV | HEVC → MP4 | Yes | Swift 76.83% |
| Video | MOV | H.264 → MP4 | Yes | JVM 60.45% |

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
