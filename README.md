<p align="center">
  <img src="docs/assets/wink.svg" width="88" alt="">
</p>
<h1 align="center">Wink Transfer</h1>
<p align="center">Compress images, audio and video in Swift, Kotlin and Web.<br>
Create a packet on one platform and restore it on another.</p>
<p align="center">
  <a href="#swift">Swift</a> ·
  <a href="#kotlin">Kotlin</a> ·
  <a href="#web">Web</a> ·
  <a href="LICENSE">MIT</a>
</p>

## Swift

[Set up Swift Package Manager](bindings/swift/README.md) for iOS or macOS on arm64.

```swift
import WinkTransfer

let packet = try WinkTransfer.compress(.png(imageURL), to: packetURL)
let restored = try WinkTransfer.restore(packet, to: newDirectoryURL)
```

## Kotlin

[Set up Gradle](bindings/kotlin/README.md) for Kotlin/JVM on macOS or Linux. [Run the example](bindings/kotlin/example).

```kotlin
import dev.trywink.transfer.WinkTransfer
import dev.trywink.transfer.WinkTransfer.Media

val packet = WinkTransfer.compress(Media.Png(imageFile), packetFile)
val restored = WinkTransfer.restore(packet, newDirectory)
```

## Web

[Set up WebAssembly](bindings/wasm/README.md) in a dedicated worker. Save `capture.png` in the root of the browser’s private file system (OPFS).

```js
import { loadWinkTransfer, Media } from './index.mjs'

const transfer = await loadWinkTransfer(new URL('./wink_transfer.wasm', import.meta.url))
const packet = await transfer.compress(Media.png('capture.png'))
const restored = await transfer.restore(packet)
```

---

Each guide builds from source. Your app sends the packet file. Wink Transfer restores it as typed media.

[Supported formats and limits](docs/DEVELOPMENT.md#what-survives-a-round-trip) · [Codecs](docs/CODECS.md) · [Packet format](docs/WIRE.md) · [Development](docs/DEVELOPMENT.md)
