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

## Swift

[Set up Swift Package Manager](docs/INSTALLATION.md#swift) for iOS and macOS on ARM64 or [Linux](bindings/swift/LINUX.md) on ARM64 and x86_64. [Run the example](bindings/swift/README.md#run-the-example) · [Swift Testing](bindings/swift/Tests/FileTests/PNGExample.swift)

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

## Restore untrusted packets

`restore` has no output limit by default, and a small packet can restore very large files. A packet of 1,036 bytes can write 80 MiB. When a packet comes from someone you do not trust, pass the most bytes you accept. This option is newer than release 0.1.3.

| | Call with a 64 MiB maximum | Error over the maximum |
| --- | --- | --- |
| Swift | `WinkTransfer.restore(packet, to: directory, maxOutputBytes: 64 * 1024 * 1024)` | `WinkError.limitExceeded` |
| Kotlin | `WinkTransfer.restore(packet, directory, maxOutputBytes = 64L * 1024 * 1024)` | `TransferFailed` with `Failure.LimitExceeded` |
| Web | `transfer.restore(packet, { maxOutputBytes: 64 * 1024 * 1024 })` | `WinkErrorCode.LIMIT` |
| Rust | `decompress_file_with_limit(input, output_dir, 64 * 1024 * 1024)` | `Error::Limit` |
| C | `wt_decompress_file_with_limit(…, 67108864, &kind)` | `2` |

The maximum covers the main file and any separate audio together. A packet that declares more fails before any file is created. The bytes actually restored are checked too, so a false declared size cannot pass the maximum. A failed restore leaves no files. A packet of exactly the maximum succeeds.

The maximum limits storage, not memory. Restoring a packet can still use memory for up to 64 MiB of packet data and its decoded contents. The checksum in a packet detects damage and does not prove who sent it.

## How does it work?

![Swift, Kotlin and Web call Rust, which selects a lossless codec, wraps the result in a WNKT packet and restores it on any client.](docs/assets/architecture.svg)
