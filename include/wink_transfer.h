#ifndef WINK_TRANSFER_H
#define WINK_TRANSFER_H
#include <stddef.h>
#include <stdint.h>
#ifdef __cplusplus
extern "C" {
#endif
typedef enum WtKind { WT_RAW = 0, WT_PNG = 1, WT_AUDIO = 2, WT_VIDEO = 3, WT_JPEG = 4, WT_HEIC = 5, WT_WEBP = 6, WT_WAV = 7, WT_MOV = 8 } WtKind;
typedef struct WtBuffer { uint8_t *data; size_t len; } WtBuffer;
/* Encoding requests are separate from the codec byte in a v1 packet.
 * Combine receiver capabilities with |. Zero allows no codec. */
#define WT_CODEC_AUTO 0u
#define WT_CODEC_ORIGINAL 1u
#define WT_CODEC_WEBP_LOSSLESS 2u
#define WT_CODEC_DELTA_BROTLI6 3u
#define WT_CODEC_BROTLI9 4u
#define WT_CODEC_PNG_EXACT 5u
#define WT_CODEC_DELTA_PCM 6u
#define WT_SUPPORT_ORIGINAL 1u
#define WT_SUPPORT_WEBP_LOSSLESS 2u
#define WT_SUPPORT_DELTA_BROTLI6 4u
#define WT_SUPPORT_BROTLI9 8u
#define WT_SUPPORT_PNG_EXACT 16u
#define WT_SUPPORT_DELTA_PCM 32u
#define WT_SUPPORT_ALL 63u
/* Status: 0 success; 1 invalid; 2 limit; 3 unsupported; 4 buffer; 5 internal.
 * 6 I/O, 7 exists, 8 codec unavailable for input or receiver, 9 no size gain.
 * Unknown requests or support bits return 3. Explicit requests never fall back.
 * AUTO may keep the original only if WT_SUPPORT_ORIGINAL is present.
 * Calls without codec arguments use WT_CODEC_AUTO and WT_SUPPORT_ALL.
 * Non-null pointers must be valid and outputs distinct and non-aliasing.
 * NULL input is allowed only with length zero. All output pointers required.
 * Initialize output slots to zero, free before reuse. Failure clears outputs
 * once output pointer validation succeeds. Do not copy owning buffers.
 * wt_free accepts NULL, clears its slot, and permits repeated calls on that slot.
 * Only wt_free may release buffers. Pointer validity is caller responsibility.
 * The published native libraries return 5 if Rust panics. A build with panic=abort
 * ends the process instead, and WebAssembly traps.
 */
uint32_t wt_version(void);
int32_t wt_pack(uint32_t kind, const uint8_t *input, size_t input_len,
                const uint8_t *audio, size_t audio_len, WtBuffer *out);
int32_t wt_pack_with_codec(uint32_t kind, uint32_t codec, uint32_t supported,
                           const uint8_t *input, size_t input_len,
                           const uint8_t *audio, size_t audio_len, WtBuffer *out);
int32_t wt_unpack(const uint8_t *data, size_t len, uint32_t *kind,
                  WtBuffer *main, WtBuffer *audio);
void wt_free(WtBuffer *out);
#if !defined(_WIN32) && !defined(__wasm__)
/* Native file APIs. Absolute UTF-8 paths, lengths exclude any terminator.
 * Use app-controlled parent directories. The input must remain stable.
 * Output must not exist. Absent sidecar = NULL,0.
 * Decompress creates a directory containing main and optionally audio. */
int32_t wt_compress_file(uint32_t kind, const uint8_t *input, size_t input_len,
                         const uint8_t *audio, size_t audio_len,
                         const uint8_t *output, size_t output_len);
int32_t wt_compress_file_with_codec(uint32_t kind, uint32_t codec, uint32_t supported,
                                    const uint8_t *input, size_t input_len,
                                    const uint8_t *audio, size_t audio_len,
                                    const uint8_t *output, size_t output_len);
/* Exact byte count including the header. No packet file is created. */
int32_t wt_packet_size(uint32_t kind, const uint8_t *input, size_t input_len,
                       const uint8_t *audio, size_t audio_len, size_t *size);
int32_t wt_packet_size_with_codec(uint32_t kind, uint32_t codec, uint32_t supported,
                                  const uint8_t *input, size_t input_len,
                                  const uint8_t *audio, size_t audio_len, size_t *size);
int32_t wt_decompress_file(const uint8_t *input, size_t input_len,
                           const uint8_t *output_dir, size_t output_dir_len,
                           uint32_t *kind);
/* For untrusted packets. Returns 2 if the restored files would take more than
 * max_output bytes together. A larger declared size fails before any output. */
int32_t wt_decompress_file_with_limit(const uint8_t *input, size_t input_len,
                                      const uint8_t *output_dir, size_t output_dir_len,
                                      uint64_t max_output, uint32_t *kind);
#endif
#ifdef __cplusplus
}
#endif
#endif
