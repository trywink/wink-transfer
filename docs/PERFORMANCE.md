# Measure your own files

Run the [benchmark](../examples/benchmark.rs) from the repository root on macOS or Linux with Rust and Cargo installed. Replace `./media` with one or more folders containing PNG, M4A or MP4 files.

```sh
cargo run --locked --release --features simd --example benchmark -- ./media
```

The benchmark uses [default lossless compression](CODECS.md#default-encoding). It scans subfolders, skips duplicate files within each format and prints aggregate CSV without filenames.

- **Size** compares the files on disk with their transfer packets in bytes.
- **Time** includes file I/O and excludes verification. Each file gets one warm-up and three timed round trips. The CSV reports the median and sum of the per-file medians in milliseconds.
- **Fidelity** counts byte-exact restores separately from PNGs with identical dimensions, color type, bit depth and pixel values.
