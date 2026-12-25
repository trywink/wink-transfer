# Kotlin conformance driver

Run from the repository root with an absolute corpus path in `ROOT`. Use a fresh ID for each sender. Encode all senders first, then decode the full set with every receiver. Both targets use [Conformance.kt](Conformance.kt).

## JVM

Use JDK 21, Kotlin 2.2.20 and the packaged JAR for your host. Set `KOTLINC` if `kotlinc` is outside your path.

```bash
export WINK_JAR=/path/to/wink-transfer-0.1.5-macos-arm64.jar
bash conformance/kotlin/run.sh "$ROOT" encode jvm
bash conformance/kotlin/run.sh "$ROOT" decode jvm
```

## Android

Use an arm64-v8a test emulator or device with Android API 24 or later and ADB shell access. Set `ANDROID_HOME` to the SDK and select the serial explicitly. The defaults use build-tools 36.1.0 and android-36.1. Set `D8` and `ANDROID_JAR` to override those paths.

```bash
export ANDROID_SERIAL=emulator-5554
export WINK_AAR=/path/to/wink-transfer-android-0.1.5.aar
bash conformance/kotlin/android.sh "$ROOT" encode android
bash conformance/kotlin/android.sh "$ROOT" decode android
```

The script compiles the AAR classes and driver to DEX, pushes the native library and test data into a fresh temporary directory, runs via `app_process`, retrieves the results and removes the temporary directory. No APK installation is required. Allow enough space for every sender’s packets and restored files.
