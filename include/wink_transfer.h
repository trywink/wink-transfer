#ifndef WINK_TRANSFER_H
#define WINK_TRANSFER_H
#include <stddef.h>
#include <stdint.h>
#ifdef __cplusplus
extern "C" {
#endif
typedef enum WtKind { WT_RAW = 0, WT_PNG = 1, WT_AUDIO = 2, WT_VIDEO = 3 } WtKind;
typedef struct WtBuffer { uint8_t *data; size_t len; } WtBuffer;
/* Status: 0 success; 1 invalid; 2 limit; 3 unsupported; 4 buffer; 5 internal.
 * Non-null pointers must be valid and outputs distinct and non-aliasing.
 * NULL input is allowed only with length zero. All output pointers required.
 * Initialize output slots to zero, free before reuse. Failure clears outputs
 * once output pointer validation succeeds. Do not copy owning buffers.
 * wt_free accepts NULL, clears its slot, and permits repeated calls on that slot.
 * Only wt_free may release buffers. Pointer validity is caller responsibility.
 * Panic containment requires a Rust unwind build (not panic=abort).
 */
uint32_t wt_version(void);
int32_t wt_pack(uint32_t kind, const uint8_t *input, size_t input_len,
                const uint8_t *audio, size_t audio_len, WtBuffer *out);
int32_t wt_unpack(const uint8_t *data, size_t len, uint32_t *kind,
                  WtBuffer *main, WtBuffer *audio);
void wt_free(WtBuffer *out);
#if !defined(_WIN32) && !defined(__wasm__)
/* Native file APIs. Absolute UTF-8 paths, lengths exclude any terminator.
 * Use app-controlled parent directories. The input must remain stable.
 * Output must not exist. Absent sidecar = NULL,0. 6 I/O, 7 exists.
 * Decompress creates a directory containing main and optionally audio. */
int32_t wt_compress_file(uint32_t kind, const uint8_t *input, size_t input_len,
                         const uint8_t *audio, size_t audio_len,
                         const uint8_t *output, size_t output_len);
/* Exact byte count including the header. No packet file is created. */
int32_t wt_packet_size(uint32_t kind, const uint8_t *input, size_t input_len,
                       const uint8_t *audio, size_t audio_len, size_t *size);
int32_t wt_decompress_file(const uint8_t *input, size_t input_len,
                           const uint8_t *output_dir, size_t output_dir_len,
                           uint32_t *kind);
#endif
#ifdef __cplusplus
}
#endif
#endif
