#if defined(__APPLE__)
#define _DARWIN_C_SOURCE 1
#else
#define _POSIX_C_SOURCE 200809L
#endif
#undef NDEBUG
#include "wink_transfer.h"
#include <assert.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#if !defined(_WIN32) && !defined(__wasm__)
#include <sys/stat.h>
#include <unistd.h>
#endif

_Static_assert(WT_CODEC_AUTO == 0 && WT_CODEC_ORIGINAL == 1 &&
               WT_CODEC_WEBP_LOSSLESS == 2 && WT_CODEC_DELTA_BROTLI6 == 3 &&
               WT_CODEC_BROTLI9 == 4, "codec values");
_Static_assert(WT_SUPPORT_ORIGINAL == 1 && WT_SUPPORT_WEBP_LOSSLESS == 2 &&
               WT_SUPPORT_DELTA_BROTLI6 == 4 && WT_SUPPORT_BROTLI9 == 8 &&
               WT_SUPPORT_PNG_EXACT == 16 && WT_SUPPORT_DELTA_PCM == 32 && WT_SUPPORT_ALL == 63, "receiver flags");

static const uint8_t video[] = {'v', 'i', 'd', 'e', 'o'};
static const uint8_t voice[4096] = {0};

static void memory(void) {
    WtBuffer old = {0}, packet = {0};
    assert(wt_version() == 1);
    assert(wt_pack(WT_VIDEO, video, sizeof video, voice, sizeof voice, &old) == 0);
    assert(wt_pack_with_codec(WT_VIDEO, WT_CODEC_BROTLI9, WT_SUPPORT_BROTLI9,
                              video, sizeof video, voice, sizeof voice, &packet) == 0);
    assert(packet.len == 55 && packet.data[5] == 3);
    assert(old.len == packet.len && memcmp(old.data, packet.data, old.len) == 0);
    wt_free(&old);
    wt_free(&packet);

    assert(wt_pack_with_codec(WT_AUDIO, WT_CODEC_AUTO, WT_SUPPORT_ORIGINAL,
                              voice, sizeof voice, NULL, 0, &packet) == 0);
    assert(packet.len == 36 + sizeof voice && packet.data[5] == 0);
    assert(memcmp(packet.data + 36, voice, sizeof voice) == 0);
    wt_free(&packet);

    const uint32_t all = WT_SUPPORT_ALL;
    assert(wt_pack_with_codec(WT_AUDIO, 7, all, voice, 1, NULL, 0, &packet) == 3);
    assert(wt_pack_with_codec(WT_AUDIO, WT_CODEC_AUTO, 64, voice, 1, NULL, 0, &packet) == 3);
    assert(wt_pack_with_codec(WT_AUDIO, WT_CODEC_AUTO, 0, voice, 1, NULL, 0, &packet) == 8);
    assert(wt_pack_with_codec(WT_VIDEO, WT_CODEC_BROTLI9, all, video, 1, NULL, 0, &packet) == 8);
    assert(wt_pack_with_codec(WT_AUDIO, WT_CODEC_BROTLI9, all, voice, 1, NULL, 0, &packet) == 9);
    assert(wt_pack_with_codec(WT_AUDIO, WT_CODEC_AUTO, WT_SUPPORT_BROTLI9,
                              voice, 1, NULL, 0, &packet) == 9);
    assert(wt_pack_with_codec(WT_AUDIO, WT_CODEC_BROTLI9, all, NULL, 1, NULL, 0, &packet) == 1);
    assert(wt_pack_with_codec(WT_AUDIO, WT_CODEC_BROTLI9, all, NULL, SIZE_MAX, NULL, 1, &packet) == 2);
    assert(wt_pack_with_codec(WT_AUDIO, WT_CODEC_BROTLI9, all, voice, 1, NULL, 0, NULL) == 1);
    assert(!packet.data && !packet.len);
    wt_free(&packet);
}

#if !defined(_WIN32) && !defined(__wasm__)
#define PATH_ARGS(name) (const uint8_t *)(name), strlen(name)
static void files(void) {
    char dir[4096], input[4120], out[4120];
    const char *tmp = getenv("TMPDIR");
    int n = snprintf(dir, sizeof dir, "%s/wt-codecs-XXXXXX", tmp && tmp[0] == '/' ? tmp : "/tmp");
    assert(n > 0 && (size_t)n < sizeof dir && mkdtemp(dir));
    snprintf(input, sizeof input, "%s/input", dir);
    snprintf(out, sizeof out, "%s/out", dir);
    FILE *f = fopen(input, "wb");
    assert(f && fwrite(voice, 1, sizeof voice, f) == sizeof voice && fclose(f) == 0);

    const uint32_t codec = WT_CODEC_BROTLI9, accept = WT_SUPPORT_BROTLI9;
    size_t size = SIZE_MAX;
    assert(wt_packet_size_with_codec(WT_AUDIO, codec, accept, PATH_ARGS(input), NULL, 0, NULL) == 1);
    assert(wt_packet_size_with_codec(WT_AUDIO, codec, 0, PATH_ARGS(input), NULL, 0, &size) == 8);
    assert(size == 0);
    assert(wt_compress_file_with_codec(WT_AUDIO, codec, 0, PATH_ARGS(input),
                                       NULL, 0, PATH_ARGS(out)) == 8);
    assert(access(out, F_OK) == -1);
    assert(wt_packet_size_with_codec(WT_AUDIO, codec, accept, PATH_ARGS(input), NULL, 0, &size) == 0);
    assert(size == 50 && access(out, F_OK) == -1);
    assert(wt_compress_file_with_codec(WT_AUDIO, codec, accept, PATH_ARGS(input),
                                       NULL, 0, PATH_ARGS(out)) == 0);
    uint8_t bytes[51];
    f = fopen(out, "rb");
    assert(f && fread(bytes, 1, sizeof bytes, f) == size && fclose(f) == 0);
    WtBuffer packet = {0};
    assert(wt_pack_with_codec(WT_AUDIO, codec, accept, voice, sizeof voice, NULL, 0, &packet) == 0);
    assert(packet.len == size && memcmp(bytes, packet.data, size) == 0);
    wt_free(&packet);
    assert(remove(out) == 0);

    f = fopen(input, "wb");
    assert(f && fputc(42, f) == 42 && fclose(f) == 0);
    assert(wt_packet_size_with_codec(WT_AUDIO, codec, accept, PATH_ARGS(input), NULL, 0, &size) == 9);
    assert(size == 0);
    assert(wt_compress_file_with_codec(WT_AUDIO, codec, accept, PATH_ARGS(input),
                                       NULL, 0, PATH_ARGS(out)) == 9);
    assert(remove(input) == 0 && rmdir(dir) == 0);
}

/* A WNKT2 packet of 1036 bytes: header, 20 times the same block, trailer. Restores 80 MiB of zeros. */
static const uint8_t stream_header[] = {
    0x57, 0x4e, 0x4b, 0x54, 0x02, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00,
    0x00, 0x05, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00,
    0x65, 0x1c, 0x16, 0x91
};
static const uint8_t stream_block[] = {
    0x57, 0x4e, 0x4b, 0x54, 0x01, 0x03, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x0e, 0x00,
    0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x40, 0x00, 0x00, 0x00, 0x00, 0x00,
    0x00, 0x00, 0x00, 0x00, 0xc5, 0x5c, 0x87, 0x1f, 0x9b, 0xff, 0xff, 0x3f, 0x00, 0x24,
    0x00, 0xe2, 0xb1, 0x40, 0x72, 0xef, 0x7f, 0x00
};
static const uint8_t stream_trailer[] = {
    0xd9, 0xe8, 0x94, 0x55
};

static void output_limit(void) {
    char dir[4096], input[4120], out[4120], restored[4130];
    const char *tmp = getenv("TMPDIR");
    int n = snprintf(dir, sizeof dir, "%s/wt-limit-XXXXXX", tmp && tmp[0] == '/' ? tmp : "/tmp");
    assert(n > 0 && (size_t)n < sizeof dir && mkdtemp(dir));
    snprintf(input, sizeof input, "%s/input", dir);
    snprintf(out, sizeof out, "%s/out", dir);
    snprintf(restored, sizeof restored, "%s/main", out);
    FILE *f = fopen(input, "wb");
    assert(f && fwrite(stream_header, 1, sizeof stream_header, f) == sizeof stream_header);
    for (int i = 0; i < 20; i++) assert(fwrite(stream_block, 1, sizeof stream_block, f) == sizeof stream_block);
    assert(fwrite(stream_trailer, 1, sizeof stream_trailer, f) == sizeof stream_trailer);
    assert(ftell(f) == 1036 && fclose(f) == 0);

    const uint64_t total = 83886080;
    uint32_t kind = 99;
    /* Nothing can be created in a read-only directory, so 2 instead of 6 means nothing was tried. */
    assert(chmod(dir, 0500) == 0);
    assert(wt_decompress_file_with_limit(PATH_ARGS(input), PATH_ARGS(out), 67108864, &kind) == 2);
    assert(kind == 0);
    assert(wt_decompress_file_with_limit(PATH_ARGS(input), PATH_ARGS(out), total - 1, &kind) == 2);
    assert(chmod(dir, 0700) == 0);
    assert(wt_decompress_file_with_limit(PATH_ARGS(input), PATH_ARGS(out), total, NULL) == 1);
    assert(access(out, F_OK) == -1);
    assert(wt_decompress_file_with_limit(PATH_ARGS(input), PATH_ARGS(out), total, &kind) == 0);
    struct stat info;
    assert(kind == WT_RAW && stat(restored, &info) == 0 && (uint64_t)info.st_size == total);
    assert(remove(restored) == 0 && rmdir(out) == 0);
    assert(wt_decompress_file(PATH_ARGS(input), PATH_ARGS(out), &kind) == 0);
    assert(remove(restored) == 0 && rmdir(out) == 0);
    assert(remove(input) == 0 && rmdir(dir) == 0);
}
#endif

int main(void) {
    memory();
#if !defined(_WIN32) && !defined(__wasm__)
    files();
    output_limit();
#endif
    return 0;
}
