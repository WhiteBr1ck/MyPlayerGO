#include "AssBlend.h"

void ass_blend(uint8_t *restrict dst, long dst_stride, const uint8_t *restrict mask, long mask_stride,
               int w, int h, uint32_t color) {
    const uint32_t r = color >> 24, g = (color >> 16) & 255, b = (color >> 8) & 255, a = 255 - (color & 255);
    if (a == 0) return;
    for (int y = 0; y < h; y++) {
        uint8_t *d = dst + y * dst_stride;
        const uint8_t *m = mask + y * mask_stride;
        for (int x = 0; x < w; x++) {
            // 0...255 in 16 bits: the vectoriser likes it.
            uint32_t k = (m[x] * a + 127) / 255, n = 255 - k;
            d[4 * x + 0] = (uint8_t)((r * k + d[4 * x + 0] * n + 127) / 255);
            d[4 * x + 1] = (uint8_t)((g * k + d[4 * x + 1] * n + 127) / 255);
            d[4 * x + 2] = (uint8_t)((b * k + d[4 * x + 2] * n + 127) / 255);
            d[4 * x + 3] = (uint8_t)(k + (d[4 * x + 3] * n + 127) / 255);
        }
    }
}
