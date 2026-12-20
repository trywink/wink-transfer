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

## Choosing a codec

Use the typed constructors with the same `WinkTransfer.compress` functions. Omit
the codec for automatic selection. An optional set describes the formats the
receiver accepts. Supply that set from the negotiated capabilities of the peer.
Omitting the set assumes a receiver with all v1 formats.

```kotlin
import dev.trywink.transfer.WinkTransfer
import dev.trywink.transfer.WinkTransfer.Codec
import dev.trywink.transfer.WinkTransfer.Media

val png = Media.Png(sourceFile, codec = Codec.WebPLossless)
WinkTransfer.compress(png, packetFile, receiver = setOf(Codec.WebPLossless))
val tracks = Media.Video(videoBuffer, audioBuffer, codec = Codec.Brotli9)
val bytes = WinkTransfer.compress(tracks)
```

| Request | Applies to |
|---|---|
| `Codec.Auto` | Select a compatible representation. Original bytes are allowed only if the receiver accepts them. |
| `Codec.Original` | Wrap the original bytes in a v1 packet. |
| `Codec.WebPLossless` | Eligible 8-bit PNG pixels. |
| `Codec.DeltaBrotli6` | Eligible RGBA16 PNG pixels. |
| `Codec.Brotli9` | Prepared M4A or the separate M4A alongside a prepared MP4. |

An explicit codec never falls back. Catch `WinkTransfer.CodecUnavailable` for a
mismatched receiver, an unsupported image profile or a missing track.
`WinkTransfer.NoGain` means the component failed the v1 size rule. Both extend
`IllegalArgumentException`. A successful transform can still have more total
bytes after the 36-byte header. Compare the final file sizes when deciding
whether to send the packet. The Kotlin adapter takes already encoded tracks.
Use the same build for the JAR, JNI library and Rust core.
