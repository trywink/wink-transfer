# Choosing an encoding

All platforms support [Default](#default-encoding) and [Uncompressed](#uncompressed-encoding) for every file below. All can restore each other’s packets. The tables show what the **sender** can encode. For lossy rows, `restore` returns the converted file.

**✓** Included in the lossless core · **Native** Requires a system encoder · **FFmpeg** Requires an installed desktop encoder.

Swift on Linux supports every lossless row. The native columns cover Swift on macOS 13+ and iOS 16+ for conversions, Kotlin on Android, and Kotlin/JVM on macOS and Linux. Browser columns show [tested conversions](../conformance/README.md). **All** means every browser tested on that OS. **—** means none could perform that conversion. **Check** means the source image decoder needs a runtime check.

## Images

| Input | Encoding | Lossy? | macOS | iOS | Android | JVM | Web · Mac | Web · Linux | Web · Windows |
| --- | --- | :---: | :---: | :---: | :---: | :---: | :---: | :---: | :---: |
| Two-band iDOT PNG | PNG Exact | No | ✓ | ✓ | ✓ | ✓ | ✓ | ✓ | ✓ |
| PNG RGB8 / RGBA8 | Lossless WebP | No | ✓ | ✓ | ✓ | ✓ | ✓ | ✓ | ✓ |
| PNG RGBA16 | Delta + Brotli 6 | No | ✓ | ✓ | ✓ | ✓ | ✓ | ✓ | ✓ |
| JPEG | Brotli 5 (default) or 9 | No | ✓ | ✓ | ✓ | ✓ | ✓ | ✓ | ✓ |
| HEIC | Brotli 5 (default) or 9 | No | ✓ | ✓ | ✓ | ✓ | ✓ | ✓ | ✓ |
| WebP | Brotli 5 (default) or 9 | No | ✓ | ✓ | ✓ | ✓ | ✓ | ✓ | ✓ |
| JPEG | JPEG | Yes | Native | Native | Native | FFmpeg | All | All | All |
| HEIC | JPEG | Yes | Native | Native | Native | FFmpeg | Check | Check | Check |
| WebP | JPEG | Yes | Native | Native | Native | FFmpeg | Check | Check | Check |

Lossless PNG encoding restores the pixels and bit depth. Brotli restores the exact file bytes. JPEG conversion requires a decoder for the source image.

## Video

| Input | Encoding | Lossy? | macOS | iOS | Android | JVM | Web · Mac | Web · Linux | Web · Windows |
| --- | --- | :---: | :---: | :---: | :---: | :---: | :---: | :---: | :---: |
| MP4 | Uncompressed | No | ✓ | ✓ | ✓ | ✓ | ✓ | ✓ | ✓ |
| MP4 + M4A | Brotli 9 on audio | No | ✓ | ✓ | ✓ | ✓ | ✓ | ✓ | ✓ |
| MOV | Brotli 5 (default) or 9 | No | ✓ | ✓ | ✓ | ✓ | ✓ | ✓ | ✓ |
| MP4 | H.264 or HEVC at 900 kbit/s + optional AAC 16 kbit/s → MP4 | Yes | Native | Native | — | — | — | — | — |
| MOV, silent | H.264 → MP4 | Yes | Native | Native | Native | FFmpeg | All | Chrome | All |
| MOV with audio | H.264 → MP4 | Yes | Native | Native | Native | FFmpeg | Chrome, WebKit | — | Chrome, Edge |
| MOV | HEVC → MP4 | Yes | Native | Native | Native | FFmpeg | Chrome, WebKit | — | — |

[Convert a recording before transfer](../bindings/swift/README.md#convert-a-recording-before-transfer) with AVFoundation on iOS or macOS. Any client can compress and restore the resulting MP4 or M4A byte for byte. Playing it requires the corresponding decoder.

For MOV with sound, check both video and audio support. Firefox on macOS and Windows encoded silent H.264 but lacked an AAC encoder. Android can copy an existing AAC track.

## Audio

| Input | Encoding | Lossy? | macOS | iOS | Android | JVM | Web · Mac | Web · Linux | Web · Windows |
| --- | --- | :---: | :---: | :---: | :---: | :---: | :---: | :---: | :---: |
| M4A | AAC 16 kbit/s → M4A | Yes | Native | Native | — | — | — | — | — |
| M4A (AAC) | Brotli 9 | No | ✓ | ✓ | ✓ | ✓ | ✓ | ✓ | ✓ |
| WAV PCM16 · mono or stereo | Delta PCM + Brotli 5 | No | ✓ | ✓ | ✓ | ✓ | ✓ | ✓ | ✓ |
| WAV | Brotli 5 or 9 | No | ✓ | ✓ | ✓ | ✓ | ✓ | ✓ | ✓ |
| WAV | AAC → M4A | Yes | Native | Native | Native | FFmpeg | Chrome, WebKit | — | Chrome, Edge |

Tests used Chrome 159, Firefox 162 and Playwright WebKit 27.2 on macOS, Chrome 158 and Firefox 162 on Linux, and Chrome 159, Firefox 162 and Edge 159 on Windows. WebKit results do not verify Safari. Use `capabilities()` to show only conversions the device can encode.

[Measure your own files](PERFORMANCE.md) · [Swift example](#swift--ios-macos-and-linux) · [Kotlin example](#kotlin--android-macos-and-linux) · [Web example](#web--javascript-and-typescript)

## Other files

Use Swift `.raw(url)`, Kotlin `Media.Raw(file)` or Web `Media.raw(name)` to preserve every byte of any file. All platforms support default Brotli 5 and explicit Brotli 9. The file stays raw on restore. If your receiver predates compressed raw packets, restrict the receiver list to Uncompressed for raw files.

## Default Encoding

The [README examples](../README.md#swift) use **default compression**. It selects a lossless encoding for each file based on its format and the receiver’s capabilities. Lossy conversions always require an explicit choice.

Omit `codec` or pass Swift `.default`, Kotlin `Codec.Default` or Web `Codec.DEFAULT`.

| Media | Input | Default encoding |
| --- | --- | --- |
| Other | Raw file | Brotli 5 on the entire file |
| Image | Two-band iDOT PNG | PNG Exact preserves the complete file, including its color profile |
| Image | Plain PNG · RGB8 or RGBA8 | Lossless WebP |
| Image | Plain PNG · RGBA16 | Pixel differences, then Brotli 6 |
| Image | JPEG, HEIC or WebP | Brotli 5 on the entire file |
| Audio | WAV · mono or stereo PCM16 | Per-channel differences and Brotli 5 when adjacent samples are similar |
| Audio | Other WAV or weak prediction | Brotli 5 on the entire file |
| Audio | M4A | Brotli 9 on the entire file |
| Video | MOV | Brotli 5 on the entire file |
| Video | MP4 | Keep the MP4 intact |
| Video | MP4 + separate M4A | Keep the MP4 intact and apply Brotli 9 to the M4A only |

PNG transforms preserve every channel at its original bit depth, including RGB values under fully transparent pixels. Restoring a PNG uses fast lossless encoding, so its file size can change. Plain PNG transforms are limited to 16 MiB of decoded pixels.

**PNG Exact** supports eligible two-band RGBA screenshots with up to 32 MiB of filtered rows. It compresses the filtered rows with Brotli and preserves the original metadata. The sender verifies that it can recreate the entire file byte for byte. Otherwise, a PNG with metadata travels unchanged.

**Delta PCM** preserves every sample and the entire WAV container. It predicts each channel separately. PNG Exact and Delta PCM require whole files and matching receiver support. To request them explicitly, use Swift `.pngExact` or `.deltaPcm`, Kotlin `Codec.PngExact` or `Codec.DeltaPcm`, or Web `Codec.PNG_EXACT` or `Codec.DELTA_PCM`.

Brotli levels 5 and 9 use the same decoder. Selecting Brotli 9 explicitly uses level 9 even where the default uses level 5.

The default strategy compares payload sizes before adding headers. It keeps the input unchanged when a transform is ineligible or saves no space. For streamed files it makes this decision per block. When sending to an older client, pass the encodings it can restore in `receiver`. Include uncompressed packets for fallback. Omitting `receiver` assumes the other client supports every encoding in this package.

## Uncompressed Encoding

Use Swift `.uncompressed`, Kotlin `Codec.Uncompressed` or Web `Codec.UNCOMPRESSED` to skip compression. The file bytes stay intact.

## The WNKT Header

Every packet starts with a WNKT header, including packets created after an optional conversion. It identifies the version, media type and file lengths. The receiver reads the encoding from the packet and checks CRC32 to detect accidental corruption. You only need to call `restore`.

- **Up to 64 MiB** of combined input, one 36-byte header describes the entire payload.
- **Above 64 MiB**, a 32-byte stream header describes the files. Each 4 MiB block has its own 36-byte header and encoding. The final block of each file can be shorter. A 4-byte checksum closes the stream.

[Packet layout and field definitions](../src/WIRE.md)

## Examples by Platform

[Install prebuilt packages](INSTALLATION.md) · [GitHub Releases](https://github.com/trywink/wink-transfer/releases)

### Swift · iOS, macOS and Linux

[Check Swift encoders](../bindings/swift/README.md#opt-in-to-lossy-conversion)

```swift
import WinkTransfer

let packet = try WinkTransfer.compress(.png(imageURL), to: packetURL, codec: .webPLossless)
let image = try WinkTransfer.restore(packet, to: newDirectoryURL)
```

### Kotlin · Android, macOS and Linux

[Check Android encoders](../bindings/kotlin/README.md#optional-lossy-conversion-on-android) · [Check JVM encoders](../bindings/kotlin/README.md#optional-lossy-conversion-on-desktop)

```kotlin
import dev.trywink.transfer.WinkTransfer
import dev.trywink.transfer.WinkTransfer.Codec
import dev.trywink.transfer.WinkTransfer.Media

val packet = WinkTransfer.compress(Media.Png(imageFile), packetFile, codec = Codec.WebPLossless)
val image = WinkTransfer.restore(packet, newDirectory)
```

### Web · JavaScript and TypeScript

[Check browser encoders](../bindings/wasm/README.md#opt-in-to-a-lossy-conversion)

Use the [web package](INSTALLATION.md#web) in a Vite worker.

```js
import { Codec, Media, loadWinkTransfer } from '@trywink/transfer'
import wasmUrl from '@trywink/transfer/wink_transfer.wasm?url'

const transfer = await loadWinkTransfer(wasmUrl)
const packet = await transfer.compress(Media.png('capture.png'), { codec: Codec.WEBP_LOSSLESS })
const image = await transfer.restore(packet)
```
