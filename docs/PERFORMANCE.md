# File performance

Each synthetic input is about **10 MB** (1 MB = 1,000,000 bytes). Measurements include the packet header. Savings equal 100 × (input − packet) / input. Results depend on content and hardware.

## Automatic lossless compression

The shared Rust core ran on an Apple M3 Max. Each row gives the median of five timed runs after one warm-up. Times include file I/O and exclude verification, cleanup and network transfer.

| Input | Input (bytes) | Packet (bytes) | Size change | Compress (ms) | Restore (ms) | Stored as |
| --- | ---: | ---: | ---: | ---: | ---: | --- |
| color.png | 9,939,379 | 7,539,735 | 24.14% smaller | 48.694 | 257.864 | Lossless WebP |
| gradient.png | 9,468,363 | 8,342,742 | 11.89% smaller | 388.488 | 986.959 | Delta + Brotli 6 |
| music.m4a | 10,103,575 | 6,319,002 | 37.46% smaller | 962.639 | 41.605 | Brotli 9 |
| note.wav | 9,984,078 | 8,505,295 | 14.81% smaller | 961.999 | 67.602 | Brotli 9 |
| clip.mov | 10,269,565 | 10,254,944 | 0.14% smaller | 86.644 | 7.469 | Brotli 9 |
| clip.mp4 + narration.m4a | 10,258,823 | 10,256,013 | 0.03% smaller | 6.776 | 4.065 | Brotli 9 on audio |

Six of the eleven samples became smaller. The table shows those six. In a WebAssembly worker with OPFS, Chrome 159 compressed `color.png` in 104.3 ms and restored it pixel for pixel in 470.4 ms (medians of five runs).

## Optional lossy conversion

Each cell shows the final packet size in bytes. These conversions produce a new file. All available outputs were restored and decoded. The encoders use different settings, so the sizes do not establish equivalent quality.

| Input → output | Input (bytes) | Swift (bytes) | Kotlin/JVM (bytes) | Chrome (bytes) |
| --- | ---: | ---: | ---: | ---: |
| JPEG → JPEG | 10,282,520 | 7,731,054 | 4,494,220 | 3,414,199 |
| HEIC → JPEG | 9,681,864 | 8,027,002 | 4,153,711 | Decoder unavailable |
| WebP → JPEG | 9,975,566 | 7,534,076 | 4,314,200 | 3,341,750 |
| WAV → AAC in M4A | 9,984,078 | 427,174 | 1,737,585 | External encoder required |
| MOV → MP4 | 10,269,565 | 2,379,541 | 4,061,402 | External encoder required |

- [Swift](../bindings/swift/README.md#opt-in-to-lossy-conversion) used JPEG quality 0.8, AAC at 32 kb/s and HEVC at 900 kb/s with AAC audio. Median conversion and packing took 1,496 ms for speech and 3,113 ms for video over five timed runs after one warm-up.
- [Kotlin/JVM](../bindings/kotlin/README.md#optional-lossy-conversion-on-desktop) used FFmpeg with JPEG quality scale 4, AAC at 128 kb/s and H.264 at CRF 23.
- [Chrome 159](../bindings/wasm/README.md#opt-in-to-a-lossy-jpeg) used canvas JPEG quality 0.8.

## Reproduce the lossless table

On macOS, install Rust, FFmpeg with libx264, cwebp with TIFF support and the Samantha voice for `say`. Run from the repository root.

```sh
cargo run --locked --release --features simd --example benchmark
```

The [benchmark](../examples/benchmark.rs) generates temporary files, verifies each round trip and prints CSV. It compares decoded pixels and bit depth for PNG and exact bytes for all other inputs, including the separate audio track. Encoder versions can change file sizes. The run used FFmpeg 9.0.1.

- **Images** include two RGB8 charts and a 1920 × 1080 RGBA16 gradient with seeded grain. [JPEG, HEIC and WebP](../examples/benchmark-images.sh) share one 4608 × 3072 test pattern.
- **[Audio and video](../examples/benchmark-av.sh)** use 104 seconds of synthesized mono speech at 48 kHz, a 312-second synthetic stereo arpeggio and a 20-second H.264 test pattern at 960 × 540 and 30 fps. MOV adds AAC narration to the silent MP4. The split-track row counts both files.
