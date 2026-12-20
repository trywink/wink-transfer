# Choosing a v1 encoding

Omit the codec for automatic selection. A specific request either uses that encoding or fails. For example, to require lossless WebP for an eligible PNG, use one of these calls.

```swift
let packet = try WinkTransfer.compress(.png(imageURL), to: packetURL, codec: .webPLossless)
```

```kotlin
import dev.trywink.transfer.WinkTransfer.Codec

val packet = WinkTransfer.compress(Media.Png(imageFile), packetFile, codec = Codec.WebPLossless)
```

```js
import { Codec } from './index.mjs'

const packet = await transfer.compress(Media.png('capture.png'), { codec: Codec.WEBP_LOSSLESS })
```

## Lossy conversion

The following operations replace the source **in the packet** with a converted file. Restore returns that derivative. Keep the original if you need it. Size, quality and metadata may change. None of these conversions run automatically.

| Platform | JPEG, HEIC or WebP → JPEG | WAV → AAC in M4A | MOV → MP4 |
| --- | --- | --- | --- |
| [Swift](../bindings/swift/README.md#opt-in-to-lossy-conversion) | ImageIO | AAC | HEVC |
| [Kotlin/JVM](../bindings/kotlin/README.md) | Local FFmpeg | AAC | H.264 |
| [Web](../bindings/wasm/README.md#opt-in-to-a-lossy-jpeg) | Browser decoder and canvas | Prepare externally | Prepare externally |

## Native codec reference

Use `pack_with_codec`, `compress_file_with_codec` or `packet_size_with_codec` in Rust. Each takes `kind: u32`, `codec: Codec` and `supported: CodecSupport`, followed by the same data or paths as its original function. The [C ABI](../include/wink_transfer.h) uses the same names prefixed with `wt_` and three leading `uint32_t` arguments. Existing calls select `Auto` with `ALL` and retain their v1 bytes.

| Rust request | C request | Value | Receiver flag | [Wire byte](WIRE.md) | Input |
|---|---|---:|---:|---:|---|
| `Auto` | `WT_CODEC_AUTO` | 0 | — | Selected at runtime | Any valid input |
| `Original` | `WT_CODEC_ORIGINAL` | 1 | 1 | 0 | Any valid input, unchanged inside a packet |
| `WebpLossless` | `WT_CODEC_WEBP_LOSSLESS` | 2 | 2 | 1 | Plain RGB8 or RGBA8 PNG |
| `DeltaBrotli6` | `WT_CODEC_DELTA_BROTLI6` | 3 | 4 | 2 | Plain RGBA16 PNG |
| `Brotli9` | `WT_CODEC_BROTLI9` | 4 | 8 | 3 | M4A, JPEG, HEIC, WebP, WAV, MOV or a separate M4A track |

Combine receiver flags with `|`. Rust uses `CodecSupport::ORIGINAL`, `WEBP_LOSSLESS`, `DELTA_BROTLI6` and `BROTLI9`. C uses the same suffixes with `WT_SUPPORT_`. All four flags together give `CodecSupport::ALL` or `WT_SUPPORT_ALL` (15). A zero mask accepts no encoding. The caller supplies the receiver's capabilities.

```rust
use wink_transfer::{pack_with_codec, Codec, CodecSupport};
let receiver = CodecSupport::ORIGINAL | CodecSupport::BROTLI9;
let packet = pack_with_codec(2, Codec::Auto, receiver, &[7; 4096], &[]).unwrap();
assert_eq!(packet[5], 3);
```

Auto picks the shortest permitted representation. Only one transform can apply to a given v1 input. It must shorten the component it encodes. The 36-byte header counts toward packet size and is excluded from that comparison. Ancillary PNG chunks and decoded images over 16 MiB require Original. MP4 bytes always stay unchanged. A MOV is processed as a whole file. Both restore byte for byte.

The original Rust functions keep their `Result<T>` and the seven variants of `Error`. Existing exhaustive matches remain valid. The three `*_with_codec` functions return `CodecResult<T>`. Handle `CodecError::Native(error)` for the original errors, `CodecError::CodecUnavailable` and `CodecError::NoGain` for selection failures. Converting a raw request or mask with `TryFrom<u32>` still uses `Error`.

Explicit requests never fall back. Auto can keep the original only when the receiver permits it. Unknown requests or support bits return `Unsupported` (3). An incompatible input, missing sidecar or receiver restriction returns `CodecUnavailable` (8) when no candidate remains. A compatible transform that fails to shorten its input returns `NoGain` (9) when Original is unavailable or the transform was explicitly requested. Input, size and file errors retain their existing statuses.

The size call uses the same selection and creates no files. The C functions clear valid output slots on failure. Release each returned packet with `wt_free`.

Run the Rust and C contract tests from the project root on macOS or Linux.

```sh
cargo test --locked --test codecs --test legacy
cargo build --locked
cc -std=c11 -Iinclude tests/codecs.c -Ltarget/debug -lwink_transfer -o target/codecs
DYLD_LIBRARY_PATH=target/debug LD_LIBRARY_PATH=target/debug ./target/codecs
```
