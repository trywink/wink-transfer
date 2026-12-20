# Developing Wink Transfer

For an app integration, start with the [platform guides](../README.md). Use the file APIs in the examples. Keep each adapter and its native or WebAssembly library on the same revision.

## What survives a round trip?

| Input | Restored output |
| --- | --- |
| PNG | Same pixels and bit depth. File bytes can change. PNGs with color profiles pass through unchanged. |
| JPEG, HEIC, WebP, M4A, WAV, MOV | Byte-identical file |
| MP4 with optional separate M4A | Unchanged MP4 and, if supplied, a separate byte-identical M4A |
| Raw file | Byte-identical file |

These guarantees apply to ordinary compression. [Explicit lossy conversion](CODECS.md#lossy-conversion) restores the converted file.

Automatic selection tries a compatible lossless encoding and can keep the original. The **36-byte header** can make a packet larger than the source. Compare sizes before sending if bandwidth matters. The combined input limit is **64 MiB**.

Run file operations off the UI thread. Authenticate the sender in your app and clean up temporary files after use.

## Migrate from the buffer API

The file API changes source compatibility. Rebuild consumers that used the old SwiftPM module or JVM byte methods. Existing WNKT v1 packets still work.

| Previous call | Replacement |
| --- | --- |
| Swift buffers or numeric kinds | Import `WinkTransfer`, pass a `Media` case with a file URL and keep the returned `TransferPacket`. |
| Kotlin `pack`, `unpack` or `decompress` | Use `compress(Media.Png(file), output)` and `restore(packet, directory)` for a PNG. Replace the media case for other files. |
| Web `loadWink` and typed arrays | Store the input in OPFS and import `loadWinkTransfer` and `Media` from `index.mjs` in a dedicated worker. |

## Verify a change

Run commands from the repository root. Start with the narrowest affected target.

| Change | Check |
| --- | --- |
| Swift public API | [Build the XCFramework](../bindings/swift/README.md), then run `swift test --package-path bindings/swift/Apple` |
| Kotlin public API | `./bindings/kotlin/build.sh`, then `gradle -p bindings/kotlin/example run` |
| Web public API | [Build WASM and run the worker and type checks](../bindings/wasm/README.md#verify) |
| Packet, codec or ABI | Run the core checks below and repeat the round trip in each affected client |

A consumer should be able to compress a typed media file and restore the resulting packet without passing a numeric kind or a byte buffer. Keep low-level interfaces inside the adapters. Test with synthetic files in a temporary directory. For PNG compare decoded pixels and bit depth. Compare all other files byte for byte, including a separate audio track.

## Core checks

Use Rust with Cargo and a C compiler on macOS or Linux.

```sh
cargo test --locked
cargo test --locked --features simd
cargo build --locked --release --features simd
cc -std=c11 -Iinclude examples/portable.c -Ltarget/release -lwink_transfer -o target/portable
DYLD_LIBRARY_PATH=target/release LD_LIBRARY_PATH=target/release ./target/portable
```

The [C header](../include/wink_transfer.h) defines ownership. Call `wt_free` once for each owning buffer. The scalar implementation is the default. The `simd` feature selects an internal NEON predictor on compatible ARM64 CPUs.

Before changing the encoder, check [codec selection](CODECS.md) and the [wire format](WIRE.md). A receiver must be able to restore packets from other clients. The checksum detects corruption. Authentication and transport belong to the host app.
