// First-generation Nintendo HD Rumble. Four bytes per actuator, high and
// low carriers superposed. See docs/nintendo.md for packet references.
#include "Engine.h"
#include <algorithm>
#include <cmath>

namespace {
float unit(float x) { return std::isfinite(x) ? std::clamp(x, 0.f, 1.f) : 0.f; }
int rumbleIndex(float a) {
    if (a < .008f)
        return 0;
    // Piecewise steps of 4, 16, and 32 levels per octave. Keep the peak
    // well below the last documented safe amplitude index (100).
    const float x = std::min(.76f, a);
    const float code = x < .117f  ? 16 + 4 * std::log2(x / .117f)
                       : x < .23f ? 16 * std::log2(17 * x)
                                  : 32 * std::log2(8.7f * x);
    return std::clamp(int(std::round(code)), 1, 87);
}
void actuator(uint8_t *dst, float strength, float pitch, float attack, float accent) {
    const float a = unit(strength);
    const int low = rumbleIndex(a * (.79f + .13f * attack));
    const int high = rumbleIndex(a * (.16f + attack * .44f + accent * .36f));
    if (!high && !low) {
        dst[0] = 0;
        dst[1] = 1;
        dst[2] = 0x40;
        dst[3] = 0x40;
        return;
    }
    auto freq = [](float hz) { return int(std::round(std::log2(hz / 10) * 32.f)); };
    const int hf = (freq(258 + accent * 132 + attack * 72) - 96) * 4;
    const int lf = freq(98 + pitch * 76 + attack * 22) - 64;
    dst[0] = uint8_t(hf);
    dst[1] = uint8_t((high << 1) | (hf >> 8));
    dst[2] = uint8_t(lf | ((low & 1) << 7));
    dst[3] = uint8_t(0x40 + (low >> 1));
}
} // namespace
void utNintendo(uint8_t *out, uint8_t counter, float left, float right, float pitch, float attack,
                float accent, int single) {
    out[0] = 0x10;
    out[1] = counter & 15;
    left = unit(left);
    right = unit(right);
    // Duplicating the folded signal covers both Joy-Con channel assignments.
    if (single)
        left = right = std::max(left, right);
    const float key = pitch > 0 ? unit((pitch - 30) / 65) : .59f;
    actuator(out + 2, left, key, unit(attack), unit(accent));
    actuator(out + 6, right, key, unit(attack), unit(accent));
}
