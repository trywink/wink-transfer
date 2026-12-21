# Default file compression

All 66 files in this sample were restored byte for byte. The largest savings came from screenshots. The MP4 recordings kept their original video and audio, adding 36 bytes per packet.

| Format | Unique files | Input (MB) | Packet (MB) | Saved | Compress (ms/file) | Restore (ms/file) |
| --- | ---: | ---: | ---: | ---: | ---: | ---: |
| PNG screenshots | 45 | 60.144 | 32.318 | 46.27% | 130.04 | 44.55 |
| M4A voice notes | 5 | 0.982 | 0.701 | 28.65% | 2.92 | 0.82 |
| MP4 recordings | 16 | 84.710 | 84.710 | 576 B added | 0.76 | 1.12 |

1 MB = 1,000,000 bytes. Packet totals include headers. Savings use unrounded byte counts. Savings depend on content and container padding. These measurements cover the default file API on an Apple M3 Max, without lossy conversion.

## Measure your own files

Run the [benchmark](../examples/benchmark.rs) from the repository root on macOS or Linux. Pass one or more local folders.

```sh
cargo run --locked --release --features simd --example benchmark -- ./media
```

The benchmark scans subfolders, deduplicates each format by SHA-256 and prints aggregate CSV only. Each file gets one warm-up and three timed round trips. The table shows the median of the per-file medians, including file I/O and excluding verification.

Every round trip checks the restored file against the original. For plain PNGs re-encoded by a pixel transform, the benchmark also accepts matching dimensions, color type, bit depth and decoded pixels. It reports those matches separately from byte-exact results.
