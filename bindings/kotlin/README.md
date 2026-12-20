# Kotlin/JVM

Build the JAR and native library together on macOS or Linux. Use a JDK with JNI headers, Kotlin, a C compiler and Rust with Cargo. Set `JAVA_HOME` to the JDK and put `kotlinc` on your path or set `KOTLINC` to its executable.

## Run the example

From the repository root, build and run the [Gradle example](example/src/main/kotlin/Main.kt) with JDK 21 and Gradle 8.14.3.

```sh
./bindings/kotlin/build.sh
gradle -p bindings/kotlin/example run
```

## Add to a Gradle application

In your Kotlin/JVM application's `build.gradle.kts`, point to the output directory for your platform. This example assumes sibling repositories and the Gradle application plugin.

```kotlin
val nativeDir = file("../wink-transfer/bindings/kotlin/build")
dependencies { implementation(files(nativeDir.resolve("wink-transfer.jar"))) }
tasks.named<JavaExec>("run") {
    systemProperty("java.library.path", nativeDir.absolutePath)
}
```

For deployment, ship the matching `libwink_transfer_jni.dylib` or `libwink_transfer_jni.so` and set `-Djava.library.path` to its directory when starting the JVM.

## Write and restore a packet

Use absolute paths. The source must exist and both output paths must be new. Run file operations off the UI thread.

```kotlin
import dev.trywink.transfer.WinkTransfer
import dev.trywink.transfer.WinkTransfer.Codec
import dev.trywink.transfer.WinkTransfer.Media
import dev.trywink.transfer.WinkTransfer.TransferPacket
import java.io.File

fun roundTrip(source: File, output: File, directory: File): Media<File> {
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

An incompatible codec or receiver raises `WinkTransfer.CodecUnavailable`. A requested transform that fails the size rule raises `WinkTransfer.NoGain`. Compare the complete packet size with the source before deciding what to send.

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

**Restoring a lossy packet returns the converted file.** Keep the original separately. The adapter packages the derivative with `Codec.Original`. Automatic compression never selects these profiles.

| Profile | Source | Restored file |
| --- | --- | --- |
| `Jpeg` | JPEG, HEIC or WebP | `Media.Jpeg`, first frame only, JPEG quality scale 4, no alpha |
| `AacM4a` | WAV | `Media.Audio`, AAC at 128 kb/s in M4A |
| `H264Mp4` | MOV | `Media.Video`, H.264 via libx264 at CRF 23, padded to even dimensions, first audio track if present as AAC at 128 kb/s in the MP4 |

Conversion can change colors and discard metadata and additional tracks. The source must be readable by the installed FFmpeg build. A profile mismatch throws `WinkTransfer.CodecUnavailable`. A missing executable, failed conversion or 120-second timeout throws `DesktopTransfer.TranscodeFailed`. The converted file must fit the 64 MiB input limit. On macOS, run `./bindings/kotlin/desktop-smoke.sh` after building to verify all five conversions with FFmpeg, ffprobe, cwebp and sips.

## Android

With `ANDROID_NDK_HOME` set and the `aarch64-linux-android` Rust target installed, run `./bindings/kotlin/android.sh` to generate `target/android/wink-transfer.aar` for arm64-v8a, API 24 or later. Include it with `implementation(files("libs/wink-transfer.aar"))` after copying it to your module's `libs` directory.
