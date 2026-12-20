# Wink Transfer

Pack a screenshot, voice note or video into one file and restore it on another platform. Swift, Kotlin and the browser read the same **WNKT v1** packets. Your app handles delivery.

## Start here

Choose your platform and build from this checkout. Each guide includes setup, a round trip and a way to verify the result.

| Platform | Integration | What to use |
| --- | --- | --- |
| iOS and macOS · arm64 | [Swift Package Manager](bindings/swift/README.md) | Local `WinkTransfer` package and XCFramework |
| Kotlin/JVM · macOS and Linux | [Gradle](bindings/kotlin/README.md) · [Example app](bindings/kotlin/example) | JAR and matching JNI library |
| Web · JavaScript and TypeScript | [WebAssembly](bindings/wasm/README.md) | ES module in a dedicated worker with OPFS |

## One PNG, three clients

Start with an existing PNG. On Swift and Kotlin, choose an unused packet path and a new directory for the restored image. In the browser, place the PNG in the root of the origin private file system (OPFS).

### Swift

```swift
import WinkTransfer

let packet = try WinkTransfer.compress(.png(imageURL), to: packetURL)
let restored = try WinkTransfer.restore(packet, to: newDirectoryURL)
```

### Kotlin

```kotlin
import dev.trywink.transfer.WinkTransfer
import dev.trywink.transfer.WinkTransfer.Media

val packet = WinkTransfer.compress(Media.Png(imageFile), packetFile)
val restored = WinkTransfer.restore(packet, newDirectory)
```

### Web

```js
import { loadWinkTransfer, Media } from './index.mjs'

const transfer = await loadWinkTransfer(new URL('./wink_transfer.wasm', import.meta.url))
const packet = await transfer.compress(Media.png('capture.png'))
const restored = await transfer.restore(packet)
```

To send a packet, transfer the file at `packet.file` on Swift and Kotlin or `packet.name` in OPFS. On the receiving side, wrap the downloaded file in a `TransferPacket` and call `restore`. The returned `Media` identifies the files you can use.

## What survives a round trip?

| Input | Restored output |
| --- | --- |
| PNG | Same pixels and bit depth. File bytes can change. PNGs with color profiles pass through unchanged. |
| AAC in M4A | Byte-identical M4A |
| MP4 with optional separate M4A | Unchanged MP4 and, if supplied, a separate byte-identical M4A |
| Raw file | Byte-identical file |

Automatic selection tries a compatible lossless encoding and can keep the original. The **36-byte header** can make a packet larger than the source. Compare sizes before sending if bandwidth matters. The combined input limit is **64 MiB**.

Run file operations off the UI thread. Authenticate the sender in your app and clean up temporary files after use.

[Codec selection](docs/CODECS.md) · [Packet format](docs/WIRE.md) · [Development and verification](docs/DEVELOPMENT.md) · [MIT license](LICENSE)
