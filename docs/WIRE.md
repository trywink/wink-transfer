# WNKT packet version 1

All integers are little endian u32. Fixed header is 36 bytes, immediately followed by main then audio, with no padding or trailing data.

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

CRC32 is accidental corruption detection, not authentication. Both original and encoded payload length totals must fit MAX (64 MiB). Main and original main are nonempty. Only kind 3 permits audio. Codec 0 requires unchanged component lengths; 1/2 require kind 1 with shorter main; 3 requires shorter main for kind 2, or unchanged main plus nonempty shorter audio for kind 3. Unknown kinds/codecs/versions return Unsupported; malformed fields return Invalid; excess lengths return Limit. Decode borrows payload with no allocations. No media validation is performed.

## Media payloads

Kind 2 uses Brotli level 9 on the M4A bytes. Kind 3 leaves the video-only MP4 unchanged and applies the same operation to its optional M4A track. A single Brotli stream is expected for a compressed component. Reject any extra bytes or length mismatch.

Image codec 1 and 2 start with ASCII WPI1, width and height in little-endian u32, then the channel count as one byte. Codec 1 carries a lossless WebP image in 8-bit RGB or RGBA. Codec 2 carries a Brotli level 6 stream for RGBA16. Compute wrapping differences from the previous pixel of the same channel, using zero at each row start, then apply signed 16-bit ZigZag. Store the low bytes of all samples in scanline order, then their high bytes. On decode reconstruct the original pixels and encode a PNG. The original size field refers to the source file, not the size of the re-encoded PNG. Ancillary chunks require untransformed transport in v1.

Only standard Brotli windows are supported. WebP must use a simple RIFF envelope with exactly one VP8L chunk, correct declared lengths and zero padding for odd chunk sizes.
The five bytes after the VP8L image header must be cd 55 20 22 02 in hexadecimal. This restricts the decoder to the pinned encoder transform prefix without a meta-Huffman map. Check this constraint in both directions.
