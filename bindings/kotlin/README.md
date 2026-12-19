# Kotlin

The Android library targets arm64-v8a with API level 24 or higher. Set ANDROID_NDK_HOME to an installed NDK r28 or newer, JAVA_HOME to a JDK, and KOTLINC to the Kotlin compiler executable. Install the Rust target aarch64-linux-android. Run `sh bindings/kotlin/android.sh` from the crate root. Add `target/android/wink-transfer.aar` as a local dependency in a Kotlin Android app with a compatible Kotlin runtime. The AAR includes the JNI library and consumer keep rules. The desktop script `sh bindings/kotlin/build.sh` emits a JVM library JAR and JNI library in bindings/kotlin/build. Set java.library.path to that directory.

```kotlin
import dev.trywink.transfer.WinkTransfer
val packet = WinkTransfer.compress(WinkTransfer.Media.Video(videoTrack, voiceTrack))
val tracks = WinkTransfer.decompress(packet).asMedia()
```

Invoke on a background dispatcher. Do not modify input arrays during the call. Inputs are in memory. Give kind 1 a PNG, kind 2 an encoded M4A, or kind 3 an encoded video track plus optional M4A. The Kotlin adapter snapshots inputs and returns independent byte arrays. Handle IllegalArgumentException on invalid packets and limits. Keep the original until the receiver confirms success.

Path-only media API:
```kotlin
WinkTransfer.compress(WinkTransfer.VIDEO, inputFile, audioFile, packetFile)
val kind = WinkTransfer.decompress(packetFile, newOutputDirectory)
```
Use absolute local File paths in application-controlled directories. Content URIs
must be resolved by the application; they are not filesystem paths. Kotlin encodes
paths with strict UTF-8 (emoji supported; malformed UTF-16 and NUL rejected).
JNI transfers only path bytes. Rust opens, validates, processes and writes assets.
Output must not exist. Decompression creates `main` and optionally `audio`.
Run off the UI thread. `pack`/`unpack` remain legacy in-memory APIs;
ByteArray compatibility overloads snapshot input. Native statuses 6 and 7
report I/O failure and existing destination respectively (IllegalArgumentException).

Compatibility update: ByteArray compress/decompress aliases remain available and
snapshot input. Prefer the ByteBuffer compress overload when bytes already exist:
it requires direct buffers and borrows only position..limit, preserving cursors.
Do not mutate buffers (including aliases) during the synchronous call. JNI retains
no pointers after return; arguments keep the buffers alive during the call.
