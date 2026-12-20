# File performance

All sizes are in **bytes** and times in **milliseconds**. Savings equal 100 × (input − packet) / input. Negative values indicate a larger packet. These synthetic samples were measured on an Apple M3 Max. Results vary with content.

## Automatic lossless compression

| Sample | Input (bytes) | Packet (bytes) | Saved | Compress (milliseconds) | Restore (milliseconds) | Encoding |
| --- | ---: | ---: | ---: | ---: | ---: | --- |
| frame.png | 92,562 | 83,067 | 10.26% | 3.543 | 8.436 | Lossless WebP |
| frame.jpg | 88,443 | 67,386 | 23.81% | 2.138 | 0.628 | Brotli 9 |
| frame.heic | 39,090 | 38,728 | 0.93% | 0.677 | 0.453 | Brotli 9 |
| frame.webp | 28,082 | 27,791 | 1.04% | 0.664 | 0.387 | Brotli 9 |
| tone.m4a | 42,183 | 39,929 | 5.34% | 1.692 | 0.471 | Brotli 9 |
| tone.wav | 480,078 | 2,283 | 99.52% | 1.313 | 0.615 | Brotli 9 |
| clip.mp4 | 177,104 | 177,140 | -0.02% | 0.245 | 0.334 | Original |
| clip.mov | 177,051 | 177,087 | -0.02% | 1.036 | 0.335 | Original |

The WAV contains a repeating sine wave, which is unusually compressible. The MP4 and MOV both grew by exactly 36 bytes. The MP4 passes through, while the MOV incurs an unsuccessful Brotli attempt first.

## Additional lossless samples

| Input | Input (bytes) | Packet (bytes) | Saved |
| --- | ---: | ---: | ---: |
| RGBA16 PNG gradient, 512 × 256 | 9,600 | 1,743 | 81.84% |
| RGBA16 PNG test pattern, 1280 × 720 | 149,113 | 149,149 | −0.02% |
| MP4 and separate M4A | 219,287 | 217,033 | 1.03% |

The gradient benefits from delta encoding. On the test pattern the same transform did not shrink the image, so automatic selection kept the original. The combined video result includes both tracks.

## Explicit lossy conversion

Each cell shows the size of the **final packet in bytes**. Every reported result was restored and decoded. The three platforms use different encoder settings, so equal output quality should not be assumed.

| Input | Input (bytes) | Swift (bytes) | Kotlin/JVM (bytes) | Chrome (bytes) |
| --- | ---: | ---: | ---: | ---: |
| JPEG → JPEG | 88,443 | 53,375 | 81,321 | 32,844 |
| HEIC → JPEG | 39,090 | 58,181 | 48,402 | Decoder unavailable |
| WebP → JPEG | 28,082 | 56,452 | 49,365 | 33,729 |
| WAV → AAC in M4A | 480,078 | 6,322 | 81,146 | External encoder required |
| MOV → MP4 | 177,051 | 219,850 | 174,199 | External encoder required |

[Swift](../bindings/swift/README.md#opt-in-to-lossy-conversion) used JPEG quality 0.8, AAC at 32 kb/s and HEVC at 900 kb/s. [Kotlin/JVM](../bindings/kotlin/README.md#optional-lossy-conversion-on-desktop) used FFmpeg with JPEG quality scale 4, AAC at 128 kb/s and H.264 at CRF 23. [Chrome 159](../bindings/wasm/README.md#opt-in-to-a-lossy-jpeg) used canvas JPEG quality 0.8.

## Streaming

A 1 GiB file (1,073,741,824 bytes) sent through the MP4 file path produced a 1,073,751,076-byte packet. The native process peaked at 10.4 MiB of resident memory during this isolated round trip. The payload was a synthetic file with a counter in each block. This measures file handling, not video encoding. Compression codecs use additional working memory.

## Method

The [benchmark](../examples/benchmark.rs) runs the native Rust file API in release mode with SIMD enabled and the default codec. Each timed row reports the median of 11 timed rounds after one warm-up. Timings include local file operations and exclude fixture generation, verification, cleanup, network transfer and lossy conversion. Each iteration checks the restored media kind, decoded RGB pixels and depth for PNG, and exact file bytes for every other format.

- Images use one 1280 × 720 FFmpeg test pattern encoded four ways.
- Audio uses five seconds of a 440 Hz tone at 48 kHz, as PCM WAV and AAC M4A.
- Video uses a two-second 640 × 360 H.264 test pattern at 24 fps in two containers.

## Reproduce the eight timed rows

On macOS, install Rust, FFmpeg with libx264 and cwebp. The HEIC sample uses macOS sips. Run from the repository root.

```sh
cargo run --locked --release --features simd --example benchmark
```

The program generates temporary files, verifies each round trip and prints CSV. Encoder versions, OS and hardware affect the results. This run used FFmpeg 9.0.1.
