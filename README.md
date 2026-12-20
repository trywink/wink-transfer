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

Three synthetic files of about 10 MB each, measured on an Apple M3 Max.

- **Image · 24% smaller, lossless.** A PNG went from 9.94 MB to 7.54 MB in 104 ms in Chrome. Every restored pixel matched.
- **Audio · 96% smaller with lossy AAC.** Swift reduced a 9.98 MB voice recording to 0.43 MB. Lossless compression produced an 8.51 MB packet.
- **Video · 77% smaller with lossy HEVC.** Swift reduced a 20-second MOV from 10.27 MB to 2.38 MB. Lossless compression saved 0.14%.

**Streaming · 1 GiB processed with 10.4 MiB peak memory.** The native file API packed and restored a synthetic video payload locally, byte for byte. Files above 64 MiB stream automatically in 4 MiB blocks.

[Benchmark details and trade-offs](docs/PERFORMANCE.md) · [Choosing an encoding](docs/CODECS.md)

## Powered by Rust

Swift and Kotlin call native Rust code. Web runs the same Rust core compiled to WebAssembly. The core selects a codec, compares sizes and packs or restores the media using the libraries below.

![Swift, Kotlin and Web bindings share a Rust core that uses png, image-webp, brotli and crc32fast.](docs/assets/architecture.svg)
