# Kotlin for Android and JVM

Use the same typed file API to compress and restore media on Android, macOS and Linux. Combined inputs above 64 MiB stream in 4 MiB blocks.

| Platform | Package | Supported targets |
| --- | --- | --- |
| [Android](#android) | AAR | API 24+ · arm64-v8a |
| [Kotlin/JVM](#kotlinjvm) | JAR | macOS and Linux · ARM64 and x86_64 |

Both packages include the native Rust core. [Optional lossy conversion](#optional-lossy-conversion-on-desktop) requires the desktop JAR and FFmpeg.

See [Gradle setup](../../docs/INSTALLATION.md#kotlin) for release downloads and local dependencies. Replace `0.1.0` below with your release version.

## Android

Use the arm64-v8a AAR on Android API 24 or later. This artifact includes JNI and excludes the desktop FFmpeg adapter.

```kotlin
repositories {
    ivy {
        url = uri("https://github.com/trywink/wink-transfer/releases/download/")
        patternLayout { artifact("[revision]/[artifact]-[revision].[ext]") }
        metadataSources { artifact() }
        content { includeModule("dev.trywink", "wink-transfer-android") }
    }
}
dependencies { implementation("dev.trywink:wink-transfer-android:0.1.0@aar") }
```

To build locally, set `ANDROID_NDK_HOME` to NDK r28c, install the `aarch64-linux-android` Rust target and run `./bindings/kotlin/android.sh`. Copy `target/android/wink-transfer.aar` to the module's `libs` directory and add `implementation(files("libs/wink-transfer.aar"))`.

On Android, use files in an app-owned directory such as `context.cacheDir`. For a `content://` URI, copy the input to a local file before calling `compress`.

## Kotlin/JVM

Pick a version and classifier listed in [GitHub Releases](https://github.com/trywink/wink-transfer/releases). The JAR includes JNI for a single platform and loads it from the JVM temporary directory. The directory must allow native code execution.

In `build.gradle.kts`, replace the example version and classifier with your release and JVM architecture.

```kotlin
repositories {
    mavenCentral()
    ivy {
        url = uri("https://github.com/trywink/wink-transfer/releases/download/")
        patternLayout { artifact("[revision]/[artifact]-[revision]-[classifier].[ext]") }
        metadataSources { artifact() }
        content { includeModule("dev.trywink", "wink-transfer") }
    }
}
dependencies { implementation("dev.trywink:wink-transfer:0.1.0:macos-arm64@jar") }
```

For a local JAR, use `implementation(files("libs/wink-transfer-0.1.0-macos-arm64.jar"))` instead.

## Run the example

On macOS or Linux with JDK 21 and Gradle 8.14.3, run the [PNG round-trip test](example/src/test/kotlin/PngRoundTripTest.kt) against a packaged JAR for your platform. It checks the restored media type, dimensions and pixel color including alpha.

```sh
gradle -p bindings/kotlin/example test -PwinkJar=/absolute/path/to/wink-transfer-0.1.0-macos-arm64.jar
```

To build from source, install Kotlin 2.2.20, a C compiler and Rust with Cargo. Set `JAVA_HOME` and put `kotlinc` on your path. From the repository root, run `./bindings/kotlin/build.sh`, then `gradle -p bindings/kotlin/example test`.

## Write and restore a packet

Use absolute paths. The source must exist and both output paths must be new. Run file operations off the UI thread.

```kotlin
import dev.trywink.transfer.WinkTransfer
import dev.trywink.transfer.WinkTransfer.Codec
import dev.trywink.transfer.WinkTransfer.Media
import dev.trywink.transfer.WinkTransfer.TransferPacket
import java.io.File

fun roundTrip(source: File, output: File, directory: File): Media {
    val packet: TransferPacket = WinkTransfer.compress(Media.Png(source), output)
    return WinkTransfer.restore(packet, directory)
}
```

For a received file, use `TransferPacket(receivedFile)`. Read the restored file from `main` and any separate audio track from `audio`. Use `Media.Audio(m4a)` or `Media.Video(mp4, m4a)` for prepared tracks.

## Choose a codec

Omit `codec` for automatic selection. To require a [codec](../../docs/CODECS.md), pass it separately.

```kotlin
val packet = WinkTransfer.compress(Media.Png(source), output, codec = Codec.WebPLossless)
```

| Input | Choices beyond `Codec.Auto` and `Codec.Original` |
| --- | --- |
| `Media.Png` | `Codec.WebPLossless` for eligible 8-bit pixels or `Codec.DeltaBrotli6` for eligible RGBA16 pixels |
| `Media.Audio`, `Media.Video` | `Codec.Brotli9` on M4A audio only. Video requires a separate audio track for this codec. |
| `Media.Jpeg`, `Media.Heic`, `Media.Webp`, `Media.Wav`, `Media.Mov` | `Codec.Brotli9` on the entire file. Restoration preserves the exact file bytes. |

To limit selection to formats understood by a receiver, pass `receiver = setOf(WinkTransfer.ReceiverCodec.Original, WinkTransfer.ReceiverCodec.Brotli9)`.

An incompatible codec or receiver raises `WinkTransfer.CodecUnavailable`. A requested transform that fails the size rule raises `WinkTransfer.NoGain`. Other native errors raise `WinkTransfer.TransferFailed`. Check its typed `reason`, such as `WinkTransfer.Failure.OutputExists`. Compare the complete packet size with the source before deciding what to send.

## Optional lossy conversion on desktop

Only `DesktopTransfer` starts FFmpeg. Supply an absolute path to a trusted local executable. The JAR includes no FFmpeg binary. Use JDK 11 or later and run this blocking operation off the UI thread.

```kotlin
import dev.trywink.transfer.DesktopTransfer
import dev.trywink.transfer.LossyProfile
import dev.trywink.transfer.WinkTransfer.Media
import java.io.File

fun encodeMovie(ffmpeg: File, source: File, output: File) =
    DesktopTransfer(ffmpeg).compress(Media.Mov(source), output, profile = LossyProfile.H264Mp4)
```

**Restoring a lossy packet returns the converted file.** Keep the original separately. Automatic compression never selects these profiles.

| Profile | Source | Restored file |
| --- | --- | --- |
| `Jpeg` | JPEG, HEIC or WebP | `Media.Jpeg`, first frame only, JPEG quality scale 4, no alpha |
| `AacM4a` | WAV | `Media.Audio`, AAC at 128 kb/s in M4A |
| `H264Mp4` | MOV | `Media.Video`, H.264 via libx264 at CRF 23, padded to even dimensions, first audio track if present as AAC at 128 kb/s in the MP4 |

HEIC requires a matching `ffprobe` beside `ffmpeg` with stream group support (tested with FFmpeg 9.0.1). The adapter checks the full image dimensions before packaging. It rejects ambiguous layouts and incomplete tile grids with `DesktopTransfer.TranscodeFailed`.

Conversion can change colors and discard metadata and additional tracks. The source must be readable by the installed FFmpeg build. A profile mismatch throws `WinkTransfer.CodecUnavailable`. A missing executable, failed conversion or 120-second timeout throws `DesktopTransfer.TranscodeFailed`.
