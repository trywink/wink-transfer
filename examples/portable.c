/* Desktop dynamic-library ABI smoke test; synthetic bytes only. */
#include "wink_transfer.h"
#include <stdint.h>
#include <stdio.h>
#include <string.h>

int main(void) {
    static const uint8_t input[] = {0, 1, 2, 127, 128, 255};
    WtBuffer packet = {0};
    WtBuffer main_bytes = {0};
    WtBuffer audio = {0};
    uint32_t kind = UINT32_MAX;
    int result = 1;
    if (wt_version() != 1) goto done;
    if (wt_pack(0, input, sizeof(input), NULL, 0, &packet) != 0) goto done;
    if (packet.data == NULL || packet.len == 0) goto done;
    if (wt_unpack(packet.data, packet.len, &kind, &main_bytes, &audio) != 0) goto done;
    if (kind != 0 || main_bytes.len != sizeof(input) || audio.len != 0) goto done;
    if (main_bytes.data == NULL || memcmp(main_bytes.data, input, sizeof(input)) != 0) goto done;
    result = 0;
done:
    wt_free(&audio);
    wt_free(&main_bytes);
    wt_free(&packet);
    if (result != 0) fputs("C ABI roundtrip failed\n", stderr);
    return result;
}
