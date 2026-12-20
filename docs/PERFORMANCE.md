# File performance

These measurements describe one synthetic workload on an Apple M3 Max. They are not predictions for photos, speech or recordings. Compare the entire packet with your source before sending it.

| Sample | Input (B) | Packet (B) | Saved | Compress (ms) | Restore (ms) | Encoding |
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

## Method

The [benchmark](../examples/benchmark.rs) runs the native Rust file API in release mode with SIMD enabled and the default codec. Each row reports the median of 11 timed rounds after one warm-up. Timings include local file operations and exclude fixture generation, verification, cleanup, network transfer and lossy conversion. Each iteration checks the restored media kind, decoded RGB pixels and depth for PNG, and exact file bytes for every other format.

- Images use one 1280 × 720 FFmpeg test pattern encoded four ways.
- Audio uses five seconds of a 440 Hz tone at 48 kHz, as PCM WAV and AAC M4A.
- Video uses a two-second 640 × 360 H.264 test pattern at 24 fps in two containers.

## Reproduce

On macOS, install Rust, FFmpeg with libx264 and cwebp. The HEIC sample uses macOS sips. Run from the repository root.

```sh
cargo run --locked --release --features simd --example benchmark
```

The program generates temporary files, verifies each round trip and prints CSV. Encoder versions, OS and hardware affect the results. This run used FFmpeg 9.0.1.
