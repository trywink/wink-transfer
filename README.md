<p align="center">
  <img src="docs/assets/wink-transfer.svg" width="144" alt="">
</p>
<h1 align="center">Wink Transfer</h1>
<p align="center">Compress images, audio and video in Swift, Kotlin and Web.<br>
Pack on one platform. Restore on another.</p>
<p align="center">
  <a href="#swift"><img src="docs/assets/ios.svg" alt="iOS"></a>
  <a href="#swift"><img src="docs/assets/macos.svg" alt="macOS"></a>
  <a href="#kotlin"><img src="docs/assets/android.svg" alt="Android"></a>
  <a href="#kotlin"><img src="docs/assets/linux.svg" alt="Linux"></a>
  <a href="#web"><img src="docs/assets/web.svg" alt="Web"></a>
</p>

[Install prebuilt packages](docs/INSTALLATION.md) · [GitHub Releases](https://github.com/trywink/wink-transfer/releases)

The examples use [default compression](docs/CODECS.md#default-encoding). It selects a lossless encoding for each file.

## Swift

[Set up Swift Package Manager](docs/INSTALLATION.md#swift) for iOS or macOS on ARM64. [Run the example](bindings/swift/README.md#run-the-example) · [Swift Testing](bindings/swift/Tests/FileTests/PNGExample.swift)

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

[Set up WebAssembly](docs/INSTALLATION.md#web) in a dedicated worker with OPFS. This example uses Vite. [Run the example](bindings/wasm/README.md#run-the-example) · [browser test](bindings/wasm/example.worker.mjs)

```js
import { loadWinkTransfer, Media } from '@trywink/transfer'
import wasmUrl from '@trywink/transfer/wink_transfer.wasm?url'

const transfer = await loadWinkTransfer(wasmUrl)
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

[All benchmarks and methodology](docs/PERFORMANCE.md) · [Choosing an encoding](docs/CODECS.md) · [Compatibility tests](conformance/README.md)

## How does it work?

Swift and Kotlin call native Rust through a C interface. Kotlin reaches it through JNI. [Swift on Linux](bindings/swift/LINUX.md) uses a source build without Apple’s media frameworks. In a browser, a JavaScript worker calls the same Rust core compiled to WebAssembly.

For example, to send an eligible 16-bit RGBA PNG from iOS to Android, Rust uses `png` to read the pixels, computes the difference from the previous pixel in each color and alpha channel and passes them to `brotli`. Your app sends the [WNKT packet](src/WIRE.md). On Android, Rust verifies the checksum and reverses the transform to restore the PNG.

Above 64 MiB, native Rust or the browser worker splits the input into 4 MiB blocks. Rust processes each block. [Lossy conversion](docs/CODECS.md#optional-conversion) is optional and happens on the sender before packing.

![Platform call paths from Swift, Kotlin and Web through Rust, its codec libraries and the receiving app.](docs/assets/architecture.svg)
