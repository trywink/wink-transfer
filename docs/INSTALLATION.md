# Install Wink Transfer

Pick a [release](https://github.com/trywink/wink-transfer/releases) and replace `1.2.3` below with its version. The examples use the final tag, without the `build/` prefix. Each package includes the optimized Rust core. You only need your app’s usual toolchain.

**Private repository or offline builds** — Download the assets with an authenticated GitHub CLI, then use the local options below. Run these commands from your project root.

```sh
gh release download 1.2.3 --repo trywink/wink-transfer --dir vendor/wink
(cd vendor/wink && shasum -a 256 -c SHA256SUMS)
```

The direct URLs below require publicly accessible release assets.

## Swift

The prebuilt package supports iOS 13+, the iOS simulator and macOS 11+, all on ARM64. In Xcode, add `https://github.com/trywink/wink-transfer.git` as a package dependency, select **Exact Version** and link **WinkTransfer** to your app target. SwiftPM verifies the XCFramework using the checksum in the tagged manifest.

For Swift tools 5.9+ projects, add these entries to `Package.swift`.

```swift
// Package dependencies
.package(url: "https://github.com/trywink/wink-transfer.git", exact: "1.2.3")

// App target dependencies
.product(name: "WinkTransfer", package: "wink-transfer")
```

**Local** — Run `unzip vendor/wink/WinkTransfer-SwiftPM.zip -d vendor/WinkTransfer`. Add that folder as a local package in Xcode. For SwiftPM use `.package(path: "vendor/WinkTransfer")` and set the product’s package argument to `"WinkTransfer"`.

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
    implementation("dev.trywink:wink-transfer-android:1.2.3@aar")

    // Or JVM on Apple silicon
    // implementation("dev.trywink:wink-transfer:1.2.3:macos-arm64@jar")
}
```

Match the JAR to the JVM that runs your app. Choose `macos-arm64`, `macos-x86_64`, `linux-arm64` or `linux-x86_64`. On Linux use glibc and a UTF-8 locale. The JAR loads its bundled JNI library automatically. Optional desktop lossy conversions also need [FFmpeg](../bindings/kotlin/README.md).

**Local** — Skip Ivy and use one file dependency in the module.

```kotlin
implementation(files(rootProject.file("vendor/wink/wink-transfer-android-1.2.3.aar")))
// Or implementation(files(rootProject.file("vendor/wink/wink-transfer-1.2.3-macos-arm64.jar")))
```

[Compress and restore in Kotlin](../README.md#kotlin)

## Web

Install the JavaScript module, TypeScript declarations and WebAssembly together.

```sh
npm install https://github.com/trywink/wink-transfer/releases/download/1.2.3/wink-transfer-web-1.2.3.tgz
# Local alternative
# npm install ./vendor/wink/wink-transfer-web-1.2.3.tgz
```

Use HTTPS or localhost. Write the input file to the root of the origin private file system (OPFS) and close its writer before passing its name to a dedicated worker.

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
tar -xzf vendor/wink/wink-transfer-web-1.2.3.tgz -C public/wink --strip-components=1
```

For a worker in the same folder, replace the Vite imports with these two lines.

```js
import { loadWinkTransfer, Media } from './index.mjs'
const wasmUrl = new URL('./wink_transfer.wasm', import.meta.url)
```
