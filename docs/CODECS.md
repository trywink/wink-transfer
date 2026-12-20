# Choosing an encoding

**Default** selects a lossless encoding based on the input format and receiver capabilities. Omit `codec` or pass Swift `.default`, Kotlin `Codec.Default` or Web `Codec.DEFAULT`.

- **Images** — Eligible RGB8 and RGBA8 PNGs use lossless WebP. Eligible RGBA16 PNGs use pixel differences followed by Brotli 6. JPEG, HEIC and WebP files use Brotli 9.
- **Audio** — WAV and M4A use Brotli 9.
- **Video** — MOV uses Brotli 9. MP4 stays intact, with Brotli 9 applied only to a separate M4A track.

The default strategy keeps the input unchanged when a transform is ineligible or saves no space. If you restrict receiver capabilities, allow uncompressed packets for this fallback.

**Uncompressed** skips compression and wraps the exact input bytes in a packet. Use Swift `.uncompressed`, Kotlin `Codec.Uncompressed` or Web `Codec.UNCOMPRESSED`. A standalone MP4 always takes this path. Its packet header adds 36 bytes for inputs up to 64 MiB.

[Measured savings](PERFORMANCE.md) use synthetic inputs of about 10 MB and include packet overhead. Lossless figures come from the shared core. Lossy figures use each platform’s encoder. Swift conversions require iOS or macOS. JVM conversions require desktop FFmpeg.

| Media | Input | Encoding → restored format | Lossy? | Measured savings |
| --- | --- | --- | --- | ---: |
| Image | PNG, RGB8 or RGBA8 | Lossless WebP → PNG | No | 24.14% on RGB8 |
| Image | PNG, RGBA16 | Delta + Brotli 6 → PNG | No | 11.89% |
| Image | JPEG, HEIC, WebP | Brotli 9 → same format | No | No gain, the header added 36 bytes each |
| Image | JPEG | JPEG → JPEG | Yes | Swift 24.81% · JVM 56.29% · Web 66.80% |
| Image | HEIC | JPEG → JPEG | Yes | Swift 17.09% · JVM 57.10% · Chrome could not decode |
| Image | WebP | JPEG → JPEG | Yes | Swift 24.47% · JVM 56.75% · Web 66.50% |
| Audio | AAC in M4A | Brotli 9 → M4A | No | 37.46% on synthesized music |
| Audio | WAV speech | Brotli 9 → WAV | No | 14.81% |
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

```js
import { Codec, Media, loadWinkTransfer } from './index.mjs'

const transfer = await loadWinkTransfer(new URL('./wink_transfer.wasm', import.meta.url))
const packet = await transfer.compress(Media.png('capture.png'), { codec: Codec.WEBP_LOSSLESS })
const image = await transfer.restore(packet)
```
