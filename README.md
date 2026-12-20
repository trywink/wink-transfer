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

[Set up Swift Package Manager](docs/INSTALLATION.md#swift) for iOS or macOS on ARM64, or [build from source on Linux](bindings/swift/README.md#linux). [Run the example](bindings/swift/README.md#run-the-example) · [Swift Testing](bindings/swift/Tests/FileTests/PNGExample.swift)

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

Four examples from synthetic media on an Apple M3 Max. Packet sizes include the header.

| Input | Encoding | Platform | Original | Packet | Saved |
| --- | --- | --- | ---: | ---: | ---: |
| PNG image | Lossless WebP | Web | 9.94 MB | 7.54 MB | **24.14%** |
| WAV speech | Lossless Brotli | Swift | 9.98 MB | 8.51 MB | **14.81%** |
| WAV speech | Lossy AAC | Swift | 9.98 MB | 0.43 MB | **95.72%** |
| MOV video | Lossy HEVC + AAC | Swift | 10.27 MB | 2.38 MB | **76.83%** |

Lossy conversion is opt-in. The two WAV rows use the same recording.

[All benchmarks and methodology](docs/PERFORMANCE.md) · [Choosing an encoding](docs/CODECS.md)

## How it works

The Swift, Kotlin and Web APIs wrap the same Rust core. Swift and Kotlin pass file paths to native Rust. On the web, a worker reads files from OPFS into WebAssembly memory. Rust selects a compatible encoding and uses the libraries below to build a packet that all three platforms can restore.

![Swift calls Rust through C, Kotlin through JNI and C, and Web through WebAssembly. Rust uses png, image-webp, brotli and crc32fast.](docs/assets/architecture.svg)
