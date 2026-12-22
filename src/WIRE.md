# WNKT file format

The file API selects the layout from the combined original size. All integer fields are little-endian. The decoder dispatches on the version byte, since a large input can produce a very small packet.

## Single packet (up to 64 MiB)

Unmarked fields are u32. Fixed header is 36 bytes, immediately followed by main then audio, with no padding or trailing data.

| Offset | Field |
|---|---|
| 0 | Four magic bytes `WNKT` |
| 4 | u8 version = 1 |
| 5 | u8 codec |
| 6 | Two reserved zero bytes |
| 8 | Kind |
| 12 | Encoded main length |
| 16 | Encoded audio length |
| 20 | Original main length |
| 24 | Original audio length |
| 28 | Reserved u32 zero |
| 32 | IEEE CRC32 of bytes 0..32 concatenated with payload |

CRC32 is accidental corruption detection, not authentication. Both original and encoded payload length totals must fit MAX (64 MiB). Main and original main are nonempty. Only kind 3 permits audio. Codec 0 requires unchanged component lengths. Codecs 1, 2 and 4 require kind 1 with a shorter main payload. Codec 5 requires kind 7 with a shorter main payload. Codec 3 requires a shorter main payload for kind 0, 2 or 4–8, or unchanged main plus nonempty shorter audio for kind 3. Unknown kinds/codecs/versions return Unsupported; malformed fields return Invalid; excess lengths return Limit. The packet parser borrows the payload without allocation. Each decoder validates its own media structure.

## Media payloads

| Kind | Media | Permitted codec bytes |
| --- | --- | --- |
| 0 | Raw | 0, 3 |
| 1 | PNG | 0, 1, 2, 4 |
| 2 | M4A | 0, 3 |
| 3 | MP4 with optional M4A | 0, 3 (separate audio only) |
| 4 | JPEG | 0, 3 |
| 5 | HEIC | 0, 3 |
| 6 | WebP | 0, 3 |
| 7 | WAV | 0, 3, 5 |
| 8 | MOV | 0, 3 |

Codec 3 carries a whole-file Brotli stream for kinds 0, 2 and 4–8. Kind 3 leaves the video-only MP4 unchanged and applies Brotli only to its optional M4A track. Default encoding uses level 5 for kinds 0 and 4–8 and level 9 for M4A. An explicit Brotli 9 request always uses level 9. Both levels share the same receiver capability and wire ID. A single Brotli stream is expected for a compressed component. Reject any extra bytes or length mismatch.

Image codec 1 and 2 start with ASCII WPI1, width and height in little-endian u32, then the channel count as one byte. Codec 1 carries a lossless WebP image in 8-bit RGB or RGBA. Codec 2 carries a Brotli level 6 stream for RGBA16. Compute wrapping differences from the previous pixel of the same channel, using zero at each row start, then apply signed 16-bit ZigZag. Store the low bytes of all samples in scanline order, then their high bytes. On decode reconstruct the original pixels and encode a PNG. The original size field refers to the source file, not the size of the re-encoded PNG. Codecs 1 and 2 only accept plain PNG files without ancillary chunks.

Codec 4 (PNG Exact, request 5, receiver bit 16) requires an RGBA8 or RGBA16 non-interlaced PNG with two equal iDOT bands. The payload is ASCII `IDT1`, little-endian u32 prefix and filtered-row byte counts, SHA-256 of the entire original PNG, the original PNG prefix through iDOT, and one Brotli stream of the filtered rows (at most 32 MiB). Restore each band using classic zlib level 1, raw DEFLATE, window 15, memory level 8 and default strategy, resetting the dictionary between bands. Use sync flush then finish, prepend 78 01 hex to the first band and append the big-endian Adler-32 of all rows to the second. Split each band into 16 KiB IDAT chunks, append IEND and verify the original length and digest. Encode only after reproducing the source exactly.

Codec 5 (Delta PCM, request 6, receiver bit 32) uses one Brotli stream over the full WAV with only the data chunk transformed. For RIFF PCM16 mono or stereo, subtract the previous sample of the same channel modulo 65536, starting at zero. ZigZag the signed 16-bit differences. Store low bytes in channel order (all frames per channel), then high bytes in the same order. Reverse the operation on restore, keeping every chunk and padding byte.

Only standard Brotli windows are supported. WebP must use a simple RIFF envelope with exactly one VP8L chunk, correct declared lengths and zero padding for odd chunk sizes.
The five bytes after the VP8L image header must be cd 55 20 22 02 in hexadecimal. This restricts the decoder to the pinned encoder transform prefix without a meta-Huffman map. Check this constraint in both directions.


## Stream (more than 64 MiB)

| Offset | Field |
| --- | --- |
| 0 | ASCII WNKT |
| 4 | u8 version 2 |
| 5 | Three zero bytes |
| 8 | u32 media kind |
| 12 | u64 original main length |
| 20 | u64 original audio length |
| 28 | u32 IEEE CRC32 over bytes 0 through 27 |

The main file is nonempty. Only MP4 can carry a separate audio file. Split each file independently into 4 MiB blocks with only the final block possibly shorter. Write all main blocks followed by all audio blocks. Each block is a complete single packet with no sidecar. Its declared original length must equal the remaining track length capped at 4 MiB.

Only codec bytes 0 and 3 are valid inside a stream. PNG and MP4 main blocks use raw kind 0 with codec 0 only. A raw block can use codec 3 only when the outer kind is also raw. The optional M4A uses kind 2. Other blocks use the outer kind. When an M4A is separate, selection applies only to that track. Each eligible block independently selects Brotli or original. An explicit transform must succeed on every selected block.

Finish with a u32 IEEE CRC32 over the complete 32-byte stream header followed by each 36-byte block header in order. Each block checksum covers its own payload. Reject missing or trailing bytes. Publish output only after successful validation. Memory-buffer APIs use the single-packet layout only.
