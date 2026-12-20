# Choosing an encoding

Omit `codec` to let Wink Transfer choose a lossless encoding. [Measured savings](PERFORMANCE.md) include packet overhead. Negative values mean the packet grew. Lossless figures come from the shared core. Lossy figures use each platform’s encoder.

| Media | Input | Encoding → restored format | Lossy? | Measured savings |
| --- | --- | --- | --- | ---: |
| Image | PNG, RGB8 or RGBA8 | Lossless WebP → PNG | No | 10.26% |
| Image | PNG, RGBA16 | Delta + Brotli 6 → PNG | No | 81.84% on a gradient |
| Image | JPEG | Brotli 9 → JPEG | No | 23.81% |
| Image | HEIC | Brotli 9 → HEIC | No | 0.93% |
| Image | WebP | Brotli 9 → WebP | No | 1.04% |
| Image | JPEG | JPEG → JPEG | Yes | Swift 39.65% · JVM 8.05% · Web 62.86% |
| Image | HEIC | JPEG → JPEG | Yes | Swift −48.84% · JVM −23.82% · Chrome could not decode |
| Image | WebP | JPEG → JPEG | Yes | Swift −101.03% · JVM −75.79% · Web −20.11% |
| Audio | AAC in M4A | Brotli 9 → M4A | No | 5.34% |
| Audio | WAV tone | Brotli 9 → WAV | No | 99.52% |
| Audio | WAV tone | AAC → M4A | Yes | Swift 98.68% at 32 kb/s · JVM 83.10% at 128 kb/s |
| Video | MP4 | Original → MP4 | No | −0.02% |
| Video | MP4 + separate M4A | Brotli 9 on audio → MP4 + M4A | No | 1.03% |
| Video | MOV | Auto tried Brotli 9 → original MOV | No | −0.02% |
| Video | MOV | HEVC → MP4 | Yes | Swift −24.17% |
| Video | MOV | H.264 → MP4 | Yes | JVM 1.61% |
| Any | Any file | Original → identical file | No | No savings, plus packet overhead |

## Swift · iOS and macOS

```swift
import WinkTransfer

let packet = try WinkTransfer.compress(.png(imageURL), to: packetURL, codec: .webPLossless)
let image = try WinkTransfer.restore(packet, to: newDirectoryURL)
```

## Kotlin/JVM · macOS and Linux

```kotlin
import dev.trywink.transfer.WinkTransfer
import dev.trywink.transfer.WinkTransfer.Codec
import dev.trywink.transfer.WinkTransfer.Media

val packet = WinkTransfer.compress(Media.Png(imageFile), packetFile, codec = Codec.WebPLossless)
val image = WinkTransfer.restore(packet, newDirectory)
```

## Web · JavaScript and TypeScript

```js
import { Codec, Media, loadWinkTransfer } from './index.mjs'

const transfer = await loadWinkTransfer(new URL('./wink_transfer.wasm', import.meta.url))
const packet = await transfer.compress(Media.png('capture.png'), { codec: Codec.WEBP_LOSSLESS })
const image = await transfer.restore(packet)
```
