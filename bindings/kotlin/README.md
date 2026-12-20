# Kotlin/JVM

Build the JAR and native library together on macOS or Linux. Use a JDK with JNI headers, Kotlin, a C compiler and Rust with Cargo. Set `JAVA_HOME` to the JDK and put `kotlinc` on your path or set `KOTLINC` to its executable.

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
import dev.trywink.transfer.WinkTransfer.Media
import dev.trywink.transfer.WinkTransfer.TransferPacket
import java.io.File

fun roundTrip(source: File, output: File, directory: File): Media<File> {
    val packet: TransferPacket = WinkTransfer.compress(Media.Png(source), output)
    return WinkTransfer.restore(packet, directory)
}
```

For a received file, use `TransferPacket(receivedFile)`. Read the restored file from `main` and any separate audio track from `audio`. Use `Media.Audio(m4a)` or `Media.Video(mp4, m4a)` for prepared tracks.

Automatic selection is the default. To require a specific [codec](../../docs/CODECS.md), use e.g. `Media.Audio(m4a, WinkTransfer.Codec.Brotli9)`. An explicit request can throw `WinkTransfer.CodecUnavailable` or `WinkTransfer.NoGain`. Compare the complete packet size with the source before deciding what to send.

## Android

With `ANDROID_NDK_HOME` set and the `aarch64-linux-android` Rust target installed, run `./bindings/kotlin/android.sh` to generate `target/android/wink-transfer.aar` for arm64-v8a, API 24 or later. Include it with `implementation(files("libs/wink-transfer.aar"))` after copying it to your module's `libs` directory.
