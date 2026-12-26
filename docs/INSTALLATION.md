# Install Wink Transfer

The examples use [release 0.1.6](https://github.com/trywink/wink-transfer/releases/tag/0.1.6). SwiftPM, Gradle and npm download the optimized Rust core with your package.

## Swift

On [Linux ARM64 and x86_64](../bindings/swift/LINUX.md), use Swift 6.2+ with glibc. SwiftPM verifies and links the matching static library automatically.

The prebuilt Apple package supports iOS 13+, macOS 11+ and Mac Catalyst 14+ with Apple silicon or Intel, and the iOS simulator of a Mac with Apple silicon. In Xcode, add `https://github.com/trywink/wink-transfer.git` as a package dependency, select **Exact Version** and link **WinkTransfer** to your app target. SwiftPM verifies the XCFramework using the checksum in the tagged manifest.

For both platforms, add these entries to `Package.swift`.

```swift
// Package dependencies
.package(url: "https://github.com/trywink/wink-transfer.git", exact: "0.1.6")

// App target dependencies
.product(name: "WinkTransfer", package: "wink-transfer")
```

[Compress and restore in Swift](../README.md#swift)

## Kotlin

Use Kotlin 2.2.20 and JDK 21. For direct downloads, add the matching Ivy repository to the existing `dependencyResolutionManagement.repositories` block in `settings.gradle.kts`. Keep your usual repositories.

```kotlin
// Android
ivy {
    url = uri("https://github.com/trywink/wink-transfer/releases/download")
    patternLayout { artifact("[revision]/[artifact]-[revision].[ext]") }
    metadataSources { artifact() }
    content { includeModule("dev.trywink", "wink-transfer-android") }
}

// JVM
ivy {
    url = uri("https://github.com/trywink/wink-transfer/releases/download")
    patternLayout { artifact("[revision]/[artifact]-[revision]-[classifier].[ext]") }
    metadataSources { artifact() }
    content { includeModule("dev.trywink", "wink-transfer") }
}
```

Add **one** dependency in the app module’s `build.gradle.kts`.

```kotlin
dependencies {
    // Android API 24+, arm64-v8a
    implementation("dev.trywink:wink-transfer-android:0.1.6@aar")

    // Or JVM on Apple silicon
    // implementation("dev.trywink:wink-transfer:0.1.6:macos-arm64@jar")
}
```

Match the JAR to the JVM that runs your app. Choose `macos-arm64`, `macos-x86_64`, `linux-arm64` or `linux-x86_64`. On Linux use glibc and a UTF-8 locale. The JAR loads its bundled JNI library automatically. Optional desktop lossy conversions also need [FFmpeg](../bindings/kotlin/README.md).

[Compress and restore in Kotlin](../README.md#kotlin)

## Web

Install the JavaScript module, TypeScript declarations and WebAssembly together.

```sh
npm install https://github.com/trywink/wink-transfer/releases/download/0.1.6/wink-transfer-web-0.1.6.tgz
```

The package includes a separate, unmodified [Mediabunny module](../THIRD_PARTY_NOTICES.md#mediabunny) for optional audio and video conversion. Keep its license and source notice available to your users. WebCodecs supplies the encoders.

For raw data, PNG or M4A up to 64 MiB, [compress a Blob in memory](../bindings/wasm/README.md#compress-a-blob-without-storage). This also works when the browser blocks private file storage.

For the file API, use HTTPS or localhost. Write the input file to the root of the origin private file system (OPFS) and close its writer before passing its name to a dedicated worker.

```js
// app.js
const worker = new Worker(new URL('./transfer.worker.js', import.meta.url), { type: 'module' })
worker.onmessage = ({ data }) => console.log(data)
worker.postMessage('capture.png')
```

```js
// transfer.worker.js with Vite
import { loadWinkTransfer, Media } from '@trywink/transfer'
import wasmUrl from '@trywink/transfer/wink_transfer.wasm?url'

const ready = loadWinkTransfer(wasmUrl)
self.onmessage = async ({ data }) => {
  const transfer = await ready
  const packet = await transfer.compress(Media.png(data))
  self.postMessage(packet.name)
}
```

**Static hosting** — Extract the archive and serve the WASM file as `application/wasm`.

```sh
mkdir -p public/wink
curl -fLO https://github.com/trywink/wink-transfer/releases/download/0.1.6/wink-transfer-web-0.1.6.tgz
tar -xzf wink-transfer-web-0.1.6.tgz -C public/wink --strip-components=1
```

For a worker in the same folder, replace the Vite imports with these two lines.

```js
import { loadWinkTransfer, Media } from './index.mjs'
const wasmUrl = new URL('./wink_transfer.wasm', import.meta.url)
```
