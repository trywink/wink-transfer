# Kotlin for Android and JVM

Use the same typed file API to compress and restore media on Android, macOS and Linux. Combined inputs above 64 MiB stream in 4 MiB blocks.

| Platform | Package | Supported targets |
| --- | --- | --- |
| [Android](#android) | AAR | API 24+ · arm64-v8a |
| [Kotlin/JVM](#kotlinjvm) | JAR | macOS and Linux · ARM64 and x86_64 |

Both packages include the native Rust core. Optional lossy conversions use [Android system codecs](#optional-lossy-conversion-on-android) or [FFmpeg on desktop](#optional-lossy-conversion-on-desktop).

The examples use [release 0.1.2](https://github.com/trywink/wink-transfer/releases/tag/0.1.2). For automatic downloads, add the matching [Ivy repository](../../docs/INSTALLATION.md#kotlin) to `settings.gradle.kts`. Add one dependency to your app module’s `build.gradle.kts`.

## Android

```kotlin
dependencies {
    implementation("dev.trywink:wink-transfer-android:0.1.2@aar")
}
```

Use files in an app-owned directory such as `context.cacheDir`. For a `content://` URI, copy the input to a local file before calling `compress`.

## Kotlin/JVM

Choose the classifier for your JVM architecture and OS. Available targets are `macos-arm64`, `macos-x86_64`, `linux-arm64` and `linux-x86_64`. On Linux, use glibc and a UTF-8 locale. The JVM temporary directory must allow execution of the bundled native library.

```kotlin
dependencies {
    implementation("dev.trywink:wink-transfer:0.1.2:macos-arm64@jar")
}
```

## Run the example

With JDK 21 and Gradle 8.14.3, run the [PNG round-trip test](example/src/test/kotlin/PngRoundTripTest.kt) from the repository root. Gradle picks the release JAR for your JVM. The test checks the restored media type, dimensions and pixel color including alpha.

```sh
gradle -p bindings/kotlin/example test -PwinkVersion=0.1.2
```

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

For a packet from an untrusted sender, [set a maximum](../../README.md#restore-untrusted-packets) with `restore(packet, directory, maxOutputBytes = limit)`.

## Choose a codec

Omit `codec` for automatic selection. To require a [codec](../../docs/CODECS.md), pass it separately.

```kotlin
val packet = WinkTransfer.compress(Media.Png(source), output, codec = Codec.WebPLossless)
```

| Input | Choices beyond `Codec.Default` and `Codec.Uncompressed` |
| --- | --- |
| `Media.Png` | `Codec.WebPLossless` for eligible 8-bit pixels or `Codec.DeltaBrotli6` for eligible RGBA16 pixels or `Codec.PngExact` for eligible PNGs with an iDOT chunk |
| `Media.Wav` | `Codec.DeltaPcm` for canonical 16-bit PCM or `Codec.Brotli9` on the entire file |
| `Media.Audio`, `Media.Video` | `Codec.Brotli9` on M4A audio only. Video requires a separate audio track for this codec. |
| `Media.Jpeg`, `Media.Heic`, `Media.Webp`, `Media.Mov` | `Codec.Brotli9` on the entire file. Restoration preserves the exact file bytes. |

Automatic selection can use `PngExact` and `DeltaPcm` for files up to 64 MiB. Both restore the original bytes. Larger PNGs travel unchanged and larger WAVs use Brotli or unchanged blocks.

To limit selection to formats understood by a receiver, pass `receiver = setOf(WinkTransfer.ReceiverCodec.Uncompressed, WinkTransfer.ReceiverCodec.Brotli9)`.

An incompatible codec or receiver raises `WinkTransfer.CodecUnavailable`. A requested transform that fails the size rule raises `WinkTransfer.NoGain`. Other native errors raise `WinkTransfer.TransferFailed`. Check its typed `reason`, such as `WinkTransfer.Failure.OutputExists`. Compare the complete packet size with the source before deciding what to send.

## Optional lossy conversion on Android

The AAR uses Android’s built-in image and media APIs. Each profile is opt-in. Restoring a packet returns the converted file, so keep the original separately. Use an app-owned directory with space for the temporary conversion and the packet. Run conversions off the UI thread.

```kotlin
import dev.trywink.transfer.AndroidTransfer
import dev.trywink.transfer.LossyProfile
import dev.trywink.transfer.WinkTransfer.Media
import java.io.File

fun encodeMovie(source: File, output: File) =
    AndroidTransfer.compress(Media.Mov(source), output, LossyProfile.HevcMp4)
```

Check `AndroidTransfer.capabilities()` for `jpeg`, `aac`, `h264` and `hevc`. The video check uses 640 × 360 at 30 fps and 900 kb/s. Conversion always checks the actual input independently. Actual support depends on the device, source decoder and dimensions. Unsupported codecs raise `WinkTransfer.CodecUnavailable`. Other conversion failures raise `AndroidTransfer.TranscodeFailed`.

| Profile | Input | Result |
| --- | --- | --- |
| `Jpeg` | JPEG, WebP or HEIC decodable by the device | JPEG at quality 85. The bitmap must fit in memory. Alpha and metadata are discarded. |
| `AacM4a` | Mono or stereo PCM16 WAV | AAC-LC at 128 kb/s in M4A |
| `H264Mp4`, `HevcMp4` | Device-readable MOV with optional AAC audio | H.264 or HEVC at a target of 900 kb/s in MP4. Copies the first AAC track without re-encoding it. |

## Optional lossy conversion on desktop

Call `DesktopTransfer(ffmpeg).capabilities()` to check for JPEG, AAC, H.264 and HEVC encoders. Supply an absolute path to a trusted local executable. The JAR includes no FFmpeg binary. Use JDK 11 or later and run this blocking operation off the UI thread.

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
| `HevcMp4` | MOV | `Media.Video`, HEVC via libx265 at CRF 28, padded to even dimensions, first audio track if present as AAC at 128 kb/s in the MP4 |

HEIC requires a matching `ffprobe` beside `ffmpeg` with stream group support (tested with FFmpeg 9.0.1). The adapter checks the full image dimensions before packaging. It rejects ambiguous layouts and incomplete tile grids with `DesktopTransfer.TranscodeFailed`.

Conversion can change colors and discard metadata and additional tracks. The source must be readable by the installed FFmpeg build. A profile mismatch throws `WinkTransfer.CodecUnavailable`. A missing executable, failed conversion or 120-second timeout throws `DesktopTransfer.TranscodeFailed`.
