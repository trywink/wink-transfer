<p align="center">
  <img src="docs/assets/wink-transfer.svg" width="104" alt="">
</p>
<h1 align="center">Wink Transfer</h1>
<p align="center">Compress images, audio and video in Swift, Kotlin and Web.<br>
Pack on one platform. Restore on another.</p>
<p align="center">
  <a href="#swift"><img src="docs/assets/swift.svg" alt="Swift · SPM"></a>
  <a href="#kotlin"><img src="docs/assets/kotlin.svg" alt="Kotlin · Gradle"></a>
  <a href="#web"><img src="docs/assets/web.svg" alt="Web · WASM"></a>
</p>

All three clients share a typed API and one packet format. **Auto** tries a compatible lossless codec and keeps the original if the transform saves no space. [See the measurements](#performance).

| Media | Formats | Automatic compression |
| --- | --- | --- |
| Image | PNG, JPEG, HEIC, WebP | Lossless WebP or delta + Brotli for eligible PNGs. Brotli for the other files. |
| Audio | M4A (AAC), WAV | Brotli on the complete file |
| Video | MP4, MOV | MP4 stays intact. Brotli can shrink a separate M4A track or a complete MOV. |

[Choose a codec](docs/CODECS.md) or [opt in to lossy conversion](docs/CODECS.md#lossy-conversion). Lossy conversion restores a new version of the file.

## Swift

[Set up Swift Package Manager](bindings/swift/README.md) for iOS or macOS on arm64. [Run the example.](bindings/swift/README.md#run-the-example)

```swift
import WinkTransfer

let packet = try WinkTransfer.compress(.png(imageURL), to: packetURL)
let restored = try WinkTransfer.restore(packet, to: newDirectoryURL)
```

## Kotlin

[Set up Gradle](bindings/kotlin/README.md) for Kotlin/JVM on macOS or Linux. [Run the example.](bindings/kotlin/README.md#run-the-example)

```kotlin
import dev.trywink.transfer.WinkTransfer
import dev.trywink.transfer.WinkTransfer.Media

val packet = WinkTransfer.compress(Media.Png(imageFile), packetFile)
val restored = WinkTransfer.restore(packet, newDirectory)
```

## Web

[Set up WebAssembly](bindings/wasm/README.md) in a dedicated worker with OPFS. [Run the example.](bindings/wasm/README.md#run-the-example)

```js
import { loadWinkTransfer, Media } from './index.mjs'

const transfer = await loadWinkTransfer(new URL('./wink_transfer.wasm', import.meta.url))
const packet = await transfer.compress(Media.png('capture.png'))
const restored = await transfer.restore(packet)
```

## Performance

Median local file times on an Apple M3 Max, using synthetic inputs and automatic selection. Packet sizes include the 36-byte header.

| Sample | Input | Packet | Saved | Compress | Restore |
| --- | ---: | ---: | ---: | ---: | ---: |
| PNG test pattern | 92,562 B | 83,067 B | 10.26% | 3.543 ms | 8.436 ms |
| M4A tone | 42,183 B | 39,929 B | 5.34% | 1.692 ms | 0.471 ms |
| MP4 clip | 177,104 B | 177,140 B | −0.02% | 0.245 ms | 0.334 ms |

[All eight samples and how to reproduce them](docs/PERFORMANCE.md)

[Supported formats and limits](docs/DEVELOPMENT.md#what-survives-a-round-trip) · [Codecs](docs/CODECS.md) · [Packet format](docs/WIRE.md) · [Development](docs/DEVELOPMENT.md)
