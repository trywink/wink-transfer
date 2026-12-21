# Default encoding performance

Every input exceeds **10 MB**. The [default strategy](CODECS.md#default-encoding) ran on an Apple M3 Max with all lossless encodings enabled. Packet sizes include [WNKT headers](CODECS.md#the-wnkt-header).

## Images

| Format | Input (MB) | Packet (MB) | Saved | Compress (ms) | Restore (ms) |
| --- | ---: | ---: | ---: | ---: | ---: |
| PNG · RGB8 | 14.301 | 10.849 | 24.14% | 74.0 | 81.1 |
| PNG · RGBA8 | 11.475 | 8.985 | 21.70% | 72.9 | 72.2 |
| PNG · RGBA16 | 10.938 | 9.788 | 10.52% | 389.9 | 66.6 |
| JPEG | 13.994 | 13.994 | No savings | 35.3 | 4.0 |
| HEIC | 13.165 | 13.165 | No savings | 33.1 | 3.4 |
| WebP | 13.325 | 13.325 | No savings | 33.7 | 3.8 |

The RGB8 and RGBA8 charts used lossless WebP. The RGBA16 chart used pixel differences and Brotli. A separate 4096 × 2304 RGB8 chart (13.992 MB) had no savings because it exceeded the 16 MiB decoded pixel limit.

## Video

| Format | Input (MB) | Packet (MB) | Saved | Compress (ms) | Restore (ms) |
| --- | ---: | ---: | ---: | ---: | ---: |
| MOV · H.264 + AAC | 22.896 | 22.864 | 0.14% | 62.8 | 9.8 |
| MP4 · H.264 | 22.310 | 22.310 | No savings | 5.2 | 5.2 |
| MP4 + separate M4A | 22.872 | 22.866 | 0.03% | 16.4 | 7.6 |

MP4 video stays intact. With a separate M4A track, only the audio is eligible for compression. Both sizes count both files.

## Audio

| Format | Input (MB) | Packet (MB) | Saved | Compress (ms) | Restore (ms) |
| --- | ---: | ---: | ---: | ---: | ---: |
| M4A · AAC music | 15.545 | 9.652 | 37.91% | 1,565.8 | 60.9 |
| WAV · PCM speech | 17.280 | 14.796 | 14.38% | 238.5 | 122.9 |

## How we measured

The [Rust benchmark](../examples/benchmark.rs) measures lossless file transfers on synthetic inputs. It never converts WAV to AAC or re-encodes video. PNG restore includes writing a new PNG from the decoded pixels.

Each time is the median of five runs after one warm-up, including file I/O. We verified decoded pixels and bit depth for PNG and exact bytes for other files, including separate audio. Results vary with content, hardware and compiler settings. The distributed packages prioritize binary size.

To reproduce on macOS, install the Samantha voice, FFmpeg with libx264 and cwebp with TIFF support. Run `cargo run --locked --release --features simd --example benchmark` from the repository root.

1 MB = 1,000,000 bytes. Savings use exact byte counts before rounding. When the input stays intact, the 36-byte header is too small to show at this precision.
