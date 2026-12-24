#pragma once
#include <stdint.h>

/// Lays one of libass's masks over a picture of premultiplied RGBA.
/// `color` is libass's: 0xRRGGBBTT, TT the transparency.
void ass_blend(uint8_t *restrict dst, long dst_stride, const uint8_t *restrict mask, long mask_stride,
               int w, int h, uint32_t color);
