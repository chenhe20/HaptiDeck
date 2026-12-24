#pragma once
#include "Player.hpp"
#include <cstring>

// BLE 0x05 common input report. See THIRD_PARTY.md for WaveBird attribution.
// https://github.com/ndeadly/switch2_controller_research/blob/master/hid_reports.md
// Lane indices and output slots are identical in the Android and WinRT adapters.
namespace undertone {
enum Lane { Left = 0, Right = 1, Pro = 2 };
using SwitchBoot = std::array<std::array<uint8_t, 28>, 5>;
inline SwitchBoot switchBoot(bool pro) {
    const uint8_t mask = pro ? 0x2f : 0x27;
    return {{{7, 145, 1, 1, 0, 0, 0, 0},
             {9, 145, 1, 7, 0, 8, 0, 0, 1},
             {12, 145, 1, 2, 0, 4, 0, 0, mask},
             {10, 145, 1, 8, 0, 20, 0, 0, 1, 255, 255, 255, 255, 255, 255, 255, 255, 53, 0, 70},
             {12, 145, 1, 4, 0, 4, 0, 0, mask}}};
}
using MotorPacket = std::array<uint8_t, 42>;
inline MotorPacket switchMotor(const Pulse &p, int lane, bool solo, int seq = 0) {
    MotorPacket out{};
    auto slot = [&](int i, float a) {
        out[i] = (a > 0.002f ? 0x50 : 0x10) | (seq & 15);
        if (a <= 0.002f)
            return;
        float ratio = a / std::max(p.left, p.right);
        unsigned low = 420 * std::clamp(ratio * (p.weight + .64f * p.impact) + .25f * a, 0.f, 1.f);
        unsigned high = 101 * std::clamp(ratio * (p.impact + .85f * p.accent) + .18f * a, 0.f, 1.f);
        uint32_t word = 0x80000000u | unsigned(274 + int(p.glide * 36)) | (low << 10) | (0x187u << 20);
        for (int j = 0; j < 4; j++)
            out[i + j + 1] = uint8_t(word >> (8 * j));
        out[i + 5] = uint8_t(high);
    };
    if (lane == Pro) {
        slot(1, p.left);
        slot(17, p.right);
    } else
        slot(1, solo ? std::max(p.left, p.right) : lane == Left ? p.left : p.right);
    return out;
}

struct Wrist {
    double last = -10, hit = -10;
    bool armed = false, rising = false;
    float peak = 0, valley = 0;
    float read(float speed, float gravity, double now) {
        double gap = now - last;
        last = now;
        if (gap > .25) {
            armed = false;
            peak = valley = 0;
        }
        float bump = std::abs(gravity - 1);
        if (speed < 62 && bump < .22f)
            armed = true;
        bool rebound = now - hit >= .20 && now - hit < .65 && peak > 300 && valley < peak * .44f &&
                       speed > valley + 130 && bump > .18f;
        if (speed > peak)
            peak = valley = speed;
        valley = std::min(valley, speed);
        bool sustained = rising && gap < .085 && speed >= 85;
        rising = speed >= 85;
        if (!(armed || rebound) || !(sustained || speed >= 155 || (speed >= 62 && bump >= .18f)))
            return 0;
        armed = false;
        if (now - hit < .135)
            return 0;
        hit = now;
        peak = valley = speed;
        return std::min(1.f, .62f + std::max(0.f, speed - 85) / 630 + std::min(.12f, bump * .22f));
    }
};
struct SwitchInput {
    Controls c{};
    Wrist wrist;
    double last = -10, poseTime = -10;
    uint32_t stamp = 0;
    bool sampled = false;
    void read(const uint8_t *v, size_t n, int lane, double now, float sensitivity = 1.f) {
        if (n < 62 || lane < Left || lane > Pro)
            return;
        if (now - last > .28)
            *this = {};
        last = now;
        readButtons(v, lane);
        readMotion(v, lane, now, sensitivity);
    }
    // Called for both live audio and the panel's independent input monitor.
    void readButtons(const uint8_t *v, int lane) {
        uint32_t held = 0;
        auto bits = [&](int value, std::initializer_list<int> keys) {
            for (int key : keys) {
                if (value & 1)
                    held |= 1u << key;
                value >>= 1;
            }
        };
        auto axis = [](int x) {
            float a = (x - 2048) / 1510.f;
            return std::copysign(std::clamp((std::abs(a) - .14f) / .86f, 0.f, 1.f), a);
        };
        auto stick = [&](int i, float &x, float &y) {
            int a = v[i] + ((v[i + 1] & 15) << 8), b = (v[i + 1] >> 4) + (v[i + 2] << 4);
            x = a || b ? axis(a) : 0;
            y = a || b ? axis(b) : 0;
        };
        if (lane != Right) {
            bits(v[6], {6, 4, 5, 7, 9, 8, 8, 10});
            c.lt = v[6] >> 7;
            stick(10, c.lx, c.ly);
        }
        if (lane != Left) {
            bits(v[4], {0, 3, 1, 2, 9, 8, 9, 11});
            c.rt = v[4] >> 7;
            stick(13, c.rx, c.ry);
        }
        bits(v[5], {12, 13, 15, 14, 16, 17, 18});
        bits(v[7], {9, 8});
        c.taps |= held & ~c.held;
        c.held = held;
    }
    void readMotion(const uint8_t *v, int lane, double now, float sensitivity = 1.f) {
        uint32_t t = 0;
        for (int i = 0; i < 4; i++)
            t |= uint32_t(v[42 + i]) << (8 * i);
        if (sampled && t == stamp)
            return;
        auto norm = [&](int i) {
            float sum = 0;
            for (int j = i; j < i + 6; j += 2) {
                float a = int16_t(v[j] | v[j + 1] << 8);
                sum += a * a;
            }
            return std::sqrt(sum);
        };
        float g = norm(48) / 4096, speed = norm(54) * .061f;
        if (g == 0 && speed == 0)
            return;
        if(lane!=Pro) {
            auto axisG=[&](int i){return int16_t(v[i] | v[i+1]<<8)/4096.f;};
            float x=axisG(48),z=axisG(52);
            float &angle=lane==Left ? c.rollL:c.rollR;
            poseTime=now;
            angle=g>0 ? std::atan2(lane==Left?x:-x,z) : -10.f;
            c.unstable=g<.67f || g>1.36f || std::hypot(x,z)<=.54f;
            c.flippedL=lane==Left && z<-.25f;
            c.flippedR=lane==Right && z<-.25f;
            float gx=axisG(54), gy=axisG(56), gz=std::abs(axisG(58));
            c.turning=gz*4096*.061f>310 && gz>std::hypot(gx,gy)*1.1f;
        }
        stamp = t;
        sampled = true;
        float power = wrist.read(speed * sensitivity, g, now);
        if (power > 0 && lane != Pro) {
            bool roll = std::abs(int16_t(v[56] | v[57] << 8))*.061f > speed*.73f;
            c.rollHitL = lane == Left && roll;
            c.rollHitR = lane == Right && roll;
        }
        if (lane != Right)
            c.hitL = std::max(c.hitL, power);
        if (lane != Left)
            c.hitR = std::max(c.hitR, power);
    }
    void merge(Controls &out, double now) {
        if (now - last > .28) {
            *this = {};
            return;
        }
        if (now - poseTime < .18) {
            if(c.rollL>-4)out.rollL=c.rollL;
            if(c.rollR>-4)out.rollR=c.rollR;
            out.flippedL |= c.flippedL;
            out.flippedR |= c.flippedR;
            out.turning |= c.turning;
            out.unstable |= c.unstable;
        }
        out.rollHitL |= c.rollHitL;
        out.rollHitR |= c.rollHitR;
        c.rollHitL = c.rollHitR = false;
        out.held |= c.held;
        out.taps |= c.taps;
        c.taps = 0;
        out.lx += c.lx;
        out.ly += c.ly;
        out.rx += c.rx;
        out.ry += c.ry;
        out.lt = std::max(out.lt, c.lt);
        out.rt = std::max(out.rt, c.rt);
        if (now - last <= .09) {
            out.hitL = std::max(c.hitL, out.hitL);
            out.hitR = std::max(c.hitR, out.hitR);
        }
        c.hitL = c.hitR = 0;
    }
};
} // namespace undertone
