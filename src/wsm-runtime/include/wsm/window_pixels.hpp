#pragma once
#include <algorithm>
#include <cmath>
#include <cstdint>
#include <cstddef>
#include <vector>

namespace wsm::runtime {
// Clip premultiplied BGRA geometrically using a cached integer coverage LUT.
// Only touches rows within [row_begin, row_end) so partial updates never double-blend
// already-rounded corner pixels from previous frames.
inline void round_window_pixels(uint8_t* pixels, int width, int height, double radius,
                                int row_begin = 0, int row_end = -1) {
    if (!pixels || width <= 0 || height <= 0) return;
    radius = std::clamp(radius, 0.0, std::min(width, height) / 2.0);
    if (radius < 1.0) return;
    const int extent = static_cast<int>(std::ceil(radius));
    if (row_end < 0 || row_end > height) row_end = height;
    if (row_begin < 0) row_begin = 0;
    if (row_begin >= row_end) return;

    struct CornerLut {
        double cached_radius = -1.0;
        int cached_extent = 0;
        std::vector<uint8_t> alpha; // 0..255 coverage per (y * extent + x)
    };
    thread_local CornerLut lut;
    if (lut.cached_radius != radius || lut.cached_extent != extent) {
        lut.cached_radius = radius;
        lut.cached_extent = extent;
        lut.alpha.resize(static_cast<size_t>(extent) * extent);
        for (int y = 0; y < extent; ++y) {
            for (int x = 0; x < extent; ++x) {
                const double dx = radius - x - 0.5, dy = radius - y - 0.5;
                const double cov = std::clamp(radius + 0.5 - std::sqrt(dx * dx + dy * dy), 0.0, 1.0);
                lut.alpha[static_cast<size_t>(y) * extent + x] = static_cast<uint8_t>(cov * 255.0 + 0.5);
            }
        }
    }

    auto* px32 = reinterpret_cast<uint32_t*>(pixels);
    const size_t w = static_cast<size_t>(width);
    auto apply_row = [&](int target_row, const uint8_t* lut_row) {
        const size_t base = static_cast<size_t>(target_row) * w;
        for (int x = 0; x < extent; ++x) {
            const uint8_t cov = lut_row[x];
            if (cov == 255) break;
            const size_t left = base + static_cast<size_t>(x);
            const size_t right = base + static_cast<size_t>(width - 1 - x);
            if (cov == 0) {
                px32[left] = 0;
                px32[right] = 0;
            } else {
                const uint32_t c = cov;
                for (size_t k : {left, right}) {
                    uint8_t* p = pixels + k * 4;
                    p[0] = static_cast<uint8_t>((p[0] * c + 128u) >> 8);
                    p[1] = static_cast<uint8_t>((p[1] * c + 128u) >> 8);
                    p[2] = static_cast<uint8_t>((p[2] * c + 128u) >> 8);
                    p[3] = static_cast<uint8_t>((p[3] * c + 128u) >> 8);
                }
            }
        }
    };

    const int top_end = std::min(extent, row_end);
    for (int y = row_begin; y < top_end; ++y) {
        apply_row(y, lut.alpha.data() + static_cast<size_t>(y) * extent);
    }
    const int bot_start = std::max(height - extent, row_begin);
    for (int y = bot_start; y < row_end; ++y) {
        const int ly = height - 1 - y;
        if (ly >= 0 && ly < extent) {
            apply_row(y, lut.alpha.data() + static_cast<size_t>(ly) * extent);
        }
    }
}
}
