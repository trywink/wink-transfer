# Lossless compression of real files

The [default strategy](CODECS.md#default-encoding) starts with files that have already been encoded. These results measure the additional savings from packing them for transfer. All 66 files were restored byte for byte.

| Files | Count | Before packing (MB) | Packets (MB) | Saved | Compress (ms/file) | Restore (ms/file) |
| --- | ---: | ---: | ---: | ---: | ---: | ---: |
| PNG screenshots · RGBA | 45 | 60.144 | 32.318 | 46.27% | 130.04 | 44.55 |
| M4A voice notes · AAC | 5 | 0.982 | 0.701 | 28.65% | 2.92 | 0.82 |
| MP4 recordings · H.264 + AAC | 16 | 84.710 | 84.710 | 576 B added | 0.76 | 1.12 |

The PNG packets preserve the color profiles and metadata. Much of the M4A savings came from compressing padding in the container. MP4 files stayed intact, so each packet added a 36-byte header. Converting H.264 to HEVC would change the video and is outside this lossless test.

## Measure your own files

Run the [benchmark](../examples/benchmark.rs) from the repository root on macOS or Linux. Pass one or more local folders.

```sh
cargo run --locked --release --features simd --example benchmark -- ./media
```

We measured the file API on an Apple M3 Max. The benchmark scans subfolders, deduplicates each format by SHA-256 and prints aggregate CSV only. Each file gets one warm-up and three timed round trips. The table shows the median of the per-file medians, including file I/O and excluding verification.

Every round trip checks the restored file against the original. For plain PNGs re-encoded by a pixel transform, the benchmark also accepts matching dimensions, color type, bit depth and decoded pixels. It reports those matches separately from byte-exact results.
