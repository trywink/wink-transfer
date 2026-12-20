<p align="center">
  <img src="docs/assets/wink-transfer.svg" width="144" alt="">
</p>
<h1 align="center">Wink Transfer</h1>
<p align="center">Compress images, audio and video in Swift, Kotlin and Web.<br>
Pack on one platform. Restore on another.</p>
<p align="center">
  <a href="#swift"><img src="docs/assets/swift.svg" alt="Swift · SPM"></a>
  <a href="#kotlin"><img src="docs/assets/kotlin.svg" alt="Kotlin · Gradle"></a>
  <a href="#web"><img src="docs/assets/web.svg" alt="Web · WASM"></a>
</p>

## Swift

[Set up Swift Package Manager](docs/INSTALLATION.md#swift) for iOS or macOS on arm64. [Run the example](bindings/swift/README.md#run-the-example) · [Swift Testing](bindings/swift/Apple/Tests/FileTests/PNGExample.swift)

```swift
import WinkTransfer

let packet = try WinkTransfer.compress(.png(imageURL), to: packetURL)
let restored = try WinkTransfer.restore(packet, to: newDirectoryURL)
```

## Kotlin

[Set up Gradle](docs/INSTALLATION.md#kotlin) for Android or Kotlin/JVM on macOS or Linux. [Run the example](bindings/kotlin/README.md#run-the-example) · [kotlin.test](bindings/kotlin/example/src/test/kotlin/PngRoundTripTest.kt)

```kotlin
import dev.trywink.transfer.WinkTransfer
import dev.trywink.transfer.WinkTransfer.Media

val packet = WinkTransfer.compress(Media.Png(imageFile), packetFile)
val restored = WinkTransfer.restore(packet, newDirectory)
```

## Web

[Set up WebAssembly](docs/INSTALLATION.md#web) in a dedicated worker with OPFS. [Run the example](bindings/wasm/README.md#run-the-example) · [browser test](bindings/wasm/example.worker.mjs)

```js
import { loadWinkTransfer, Media } from './index.mjs'

const transfer = await loadWinkTransfer(new URL('./wink_transfer.wasm', import.meta.url))
const packet = await transfer.compress(Media.png('capture.png'))
const restored = await transfer.restore(packet)
```

## Performance

- **31% smaller, pixel for pixel.** A 1280 × 720 dashboard screenshot went from 138 kB to 94 kB in 6.4 ms in Chrome.
- **95% smaller with lossy AAC.** A 9.9-second synthetic voice note went from 950 kB to 45 kB in Swift. The default lossless packet was 815 kB.
- **1 GiB processed with 10.4 MiB peak memory.** The native file API packed and restored a synthetic video payload locally, byte for byte. Files above 64 MiB stream automatically in 4 MiB blocks.

[Benchmark details and trade-offs](docs/PERFORMANCE.md) · [Choosing an encoding](docs/CODECS.md)

## How it works

The bindings turn typed media into calls to the Rust core. Wink Transfer chooses how to encode each input and packages the result. The libraries below handle the codecs and checksums. Your app sends the packet, and any of the three clients can restore it.

![Swift, Kotlin and Web bindings share a Rust core that uses png, image-webp, brotli and crc32fast.](docs/assets/architecture.svg)
