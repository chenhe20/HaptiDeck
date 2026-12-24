// First-generation Nintendo HD Rumble. Four bytes per actuator, high and
// low carriers superposed. Frequency and amplitude tables by dekuNukem:
// https://github.com/dekuNukem/Nintendo_Switch_Reverse_Engineering/blob/master/rumble_data_table.md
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

UTShoulderCue utNintendoShoulders(UTShoulders *state, double now, uint8_t live, uint8_t held,
                                  uint8_t taps, float level, float bass, float attack, int bpm) {
    auto &s = *state;
    UTShoulderCue cue{};
    level = unit(level);
    if (!level || !live || now < s.last || now - s.last > .16) {
        s = {};
        if (!level || !live) {
            s.blocked = held;
            s.last = now;
            return cue;
        }
    }
    s.last = now;
    s.blocked &= held;
    held &= live & ~s.blocked;
    taps &= live & ~s.blocked;
    s.down &= live;
    if ((held == 3 || taps == 3) && s.down != 3) s.paired = now;
    const float charge = unit(float((now - s.paired) / .72));
    const double interval = 30. / std::clamp(bpm, 90, 190);
    for (int i = 0; i < 2; ++i) {
        const int bit = 1 << i;
        auto &z = s.lane[i];
        if (!(live & bit)) { z = {}; continue; }
        bool down = held & bit;
        bool pressed = (taps & bit) || (down && !(s.down & bit));
        if (pressed) {
            z = {};
            z.start = z.pulse = now;
            z.gain = .94f;
        }
        if (!down && (pressed || (s.down & bit))) {
            // Keep a tap shorter than a render tick distinct from its rebound.
            z.release = std::max(now, z.start + .055);
            z.rebound = .52f + .16f * unit(float((now - z.start) / .42));
            if (s.down == 3 || (taps & 3) == 3)
                z.rebound = .8f + .2f * charge;
            else if (s.lane[1-i].rebound >= .8f && now - s.lane[1-i].release < .07)
                z.rebound = s.lane[1-i].rebound;
        }
        // A bass onset can pull the next pulse forward. Leave a quiet gap even
        // on heavily compressed material or when the track has stopped.
        double age = now - z.pulse;
        if (down && (age >= interval || (attack > .22f && bass > .18f && age >= .125))) {
            z.pulse = now;
            age = 0;
            z.gain = .23f + .28f * unit(bass) + (held == 3 ? .35f * charge : 0);
        }
        bool click = z.pulse == z.start;
        float edge = z.gain * unit(float(1 - age / (click ? .043 : .061)));
        double dt = now - z.release;
        float spring = dt >= 0 ? z.rebound * unit(float(1 - dt / .07)) : 0;
        float power = level * std::max(edge, spring);
        (i ? cue.right : cue.left) = power;
        cue.impact = std::max(cue.impact, power * (click || spring > 0 ? .92f : .48f));
        cue.weight = std::max(cue.weight, power * (click && !spring ? .25f : .90f));
        cue.accent = std::max(cue.accent, power * (click && !spring ? .85f : .14f));
    }
    s.down = held;
    return cue;
}
