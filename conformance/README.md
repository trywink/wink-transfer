# Media compatibility tests

To integrate Wink Transfer, [install the release packages](../docs/INSTALLATION.md). Only the test drivers need compiling when using release assets.

Each sender runs 28 default cases and 22 explicit selections. The suite checks the stored encoding for every explicit selection, including exact iDOT PNG, Delta PCM, lossless WebP, delta with Brotli, Brotli on whole files or separate audio, and uncompressed packets. Each receiver restores every sender’s packets. The suite compares decoded samples, dimensions, bit depth and alpha for transformed PNGs, and SHA-256 for byte-preserving paths including separate audio. RGBA8 and RGBA16 charts check RGB values under fully transparent pixels. Adding either a Display P3 ICC profile or a text chunk to the same chart must preserve the entire PNG byte for byte. Two-band iDOT PNGs with sRGB or Display P3 must use codec 4 and restore byte for byte. The mono PCM16 tone exercises codec 5. The 10 MB silent stereo WAV must keep using Brotli. Two synthetic files in [recordings](recordings) come from Swift’s AVFoundation conversions. A tone uses `aac16` (M4A), and a test pattern with sound uses `hevc900AAC16` (MP4). FFmpeg decodes both before the matrix runs. Every client must compress and restore the converted files byte for byte, even on systems without a HEVC encoder. Browser jobs also report which optional conversions restored a file of the expected type. Unavailable encoders and unsupported source tracks are reported separately. These checks do not guarantee playback.

| Environment | Coverage |
| --- | --- |
| macOS | Swift, Kotlin/JVM, Chrome, Firefox and Playwright WebKit |
| iOS | ARM64 simulator |
| Windows | Chrome, Firefox and Edge |
| Linux | Chrome and Firefox |
| Android | Manual ARM64 emulator or device check with the release AAR |

[GitHub Actions](../.github/workflows/conformance.yml) exchanges packets across the first four rows before publication, using the candidate archives from the release build. Each client has eight minutes (twelve for Firefox decoding on Windows): one that hangs fails with its name, and every run keeps the `logs-*` files of its clients. WebKit coverage does not verify Safari. The matrix describes configured tests. Check the run for a given commit to see what passed.

## Reproduce on Apple silicon

Start from the repository root with Xcode, Python 3.12, FFmpeg with libx264 and libx265, and WebP tools installed. The example uses [release 0.1.2](https://github.com/trywink/wink-transfer/releases/tag/0.1.2).

```sh
export ROOT="$(mktemp -d)"
python3 -m venv "$ROOT/env"
source "$ROOT/env/bin/activate"
pip install pypng==0.20220715.0
python conformance/fixtures.py "$ROOT"
export WINK_SWIFT_PACKAGE="$ROOT/swift"
curl -fL https://github.com/trywink/wink-transfer/releases/download/0.1.2/WinkTransfer-SwiftPM.zip -o "$ROOT/swift.zip"
unzip -q "$ROOT/swift.zip" -d "$WINK_SWIFT_PACKAGE"
bash conformance/swift/run.sh "$ROOT" encode swift
bash conformance/swift/run.sh "$ROOT" decode swift
python conformance/verify.py "$ROOT" --senders swift
```

For cross-platform checks, run every encode before the first decode. Give each client a unique ID and pass all IDs after `--senders`. For iOS, prefix each Swift command with `WINK_SIMULATOR_UDID=<booted-device-id>` and use `ios` as its ID. See the [JVM and Android](kotlin/README.md) and [browser](web/README.md) drivers.

Add `--stress` to fixture generation for WAV files around the 4 MiB block and 64 MiB streaming boundaries, plus 100 MB and 1 GiB. Allow disk space for a restored copy per sender and receiver pair. These files contain silence and measure correctness at size.
