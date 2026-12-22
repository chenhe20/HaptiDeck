#pragma once
#include "../Sources/Engine.h"
#include <algorithm>
#include <array>
#include <cmath>
#include <vector>

namespace undertone {
struct Controls {
    uint32_t held = 0, taps = 0;
    float lx = 0, ly = 0, rx = 0, ry = 0, lt = 0, rt = 0, drag = 0;
    float hitL = 0, hitR = 0;
};
struct Pulse {
    int low = 0, high = 0, r = 0, g = 0, b = 0, force = 0, hit = 0;
    float wave = 0, phase = 0, wet = 0;
    float left = 0, right = 0, pitch = 0, attack = 0, accent = 0;
    float weight = 0, impact = 0, glide = 0;
    std::array<uint8_t, 10> nintendo(bool single = false) const {
        std::array<uint8_t, 10> data{};
        utNintendo(data.data(), 0, left, right, pitch, attack, accent, single);
        return data;
    }
    // DualSense common payload. The USB report ID is prepended by the transport.
    std::array<uint8_t, 47> effects(bool light, bool triggers, bool release = false) const {
        std::array<uint8_t, 47> out{};
        out[0] = 3 | 12;
        out[1] = light && !release ? 4 : 8;
        if (!release) {
            out[2] = high;
            out[3] = low;
            out[44] = r;
            out[45] = g;
            out[46] = b;
        }
        auto zone = [&](int at, int depth, bool strike) {
            if (!triggers || release || !depth) {
                out[at] = 5;
                return;
            }
            out[at] = strike ? 0x26 : 0x21;
            out[at + 1] = 252;
            out[at + 2] = 3;
            uint32_t v = 0;
            for (int i = 2; i < 10; i++)
                v |= uint32_t(depth - 1) << (3 * i);
            for (int i = 0; i < 4; i++)
                out[at + 3 + i] = v >> (8 * i);
            if (strike)
                out[at + 9] = 20 + depth * 2;
        };
        zone(10, hit ? hit : std::min(force, 3), hit > 0);
        zone(21, force, false);
        return out;
    }
};
class Player {
    UTBus *bus;
    UTRemix *mixer;
    float brightness = 0, age = 0;
    int hold = 0;
    double rate, elapsed = 0, lastHit = -1;
    int lastHand = 0, chain = 0;
    float forceL = 0, forceR = 0, timeL = 1, timeR = 1, clap = 1;
    // Drum synthesis runs at the same 15 kHz as the remix voice input.
    float voicePhase = 0;
    uint32_t seed = 1;
    void drums(Controls &c, int n, bool local) {
        int hand = (c.hitL > 0) | (int(c.hitR > 0) << 1);
        if (hand) {
            if (c.hitL > 0) {
                timeL = 0;
                forceL = c.hitL;
            }
            if (c.hitR > 0) {
                timeR = 0;
                forceR = c.hitR;
            }
            double gap = elapsed - lastHit;
            if (hand == 3 || (lastHand && lastHand != hand && gap <= .07)) {
                clap = 0;
                chain = 0;
                lastHand = 0;
            } else {
                chain = lastHand && hand != lastHand && gap >= .10 && gap <= .36 ? chain + 1 : 1;
                if (chain == 3)
                    c.taps |= 1u << 9;
                if (chain == 4) {
                    c.taps |= 1u << 3;
                    chain = 0;
                }
                lastHand = hand;
            }
            lastHit = elapsed;
        }
        elapsed += n / rate;
        voicePhase += float(n * 15000 / rate);
        float block[300];
        while (voicePhase >= 1) {
            int count = std::min(300, int(voicePhase));
            voicePhase -= count;
            for (int i = 0; i < count; i++) {
                seed = 1664525 * seed + 1013904223;
                float noise = float(int32_t(seed)) / 2147483648.f;
                float v = 0;
                if (timeL < .4f)
                    v += .41f * forceL * std::sin(330 * timeL + 6 * (1 - std::exp(-95 * timeL))) *
                         std::exp(-14 * timeL);
                if (timeR < .16f)
                    v += .33f * forceR * (.65f * std::sin(5160 * timeR) + .35f * noise) *
                         std::exp(-47 * timeR);
                if (forceR > .79f && timeR < .20f)
                    v += .12f * noise * std::exp(-91 * std::fmod(timeR, .06944f));
                if (clap < .14f)
                    v += .16f * noise * std::exp(-31 * clap);
                block[i] = v;
                timeL += 1.f / 15000;
                timeR += 1.f / 15000;
                clap += 1.f / 15000;
            }
            if (local && (timeL < .45f || timeR < .25f || clap < .2f))
                utRemixVoice(mixer, block, count);
        }
    }

  public:
    explicit Player(double sr = 48000) : bus(utCreate(sr)), mixer(utRemixCreate(sr)), rate(sr) {
        utSpace(bus, .82f, .8f, 0);
        utArticulation(bus, .8f, .72f);
    }
    Player(const Player &) = delete;
    Player &operator=(const Player &) = delete;
    ~Player() {
        utRemixDestroy(mixer);
        utDestroy(bus);
    }
    // Stereo interleaved. Local playback goes through Remix, OS capture is read-only.
    Pulse tick(const float *src, float *dst, int n, float level, Controls c = {}) {
        drums(c, n, dst != nullptr);
        utParams(bus, level, .96f, .69f);
        if (dst) {
            utRemixControl(mixer, c.taps, c.held, c.lx, c.ly, c.rx, c.ry, c.lt, c.rt, .86f, 144);
            utDeck(mixer, c.drag, 0, 0);
            utRemixProcess(mixer, src, dst, n);
            src = dst;
        }
        utAnalyze(bus, src, src + 1, 2, n);
        utTrace(bus, src, src + 1, 2, n);
        UTFrame data[256];
        UTPoint points[128];
        int count = utRead(bus, data, 256, 0);
        float left = 0, right = 0, kick = 0, body = 0, accent = 0, bass = 0, attack = 0, air = 0, input = 0,
              pitch = 0, note = 0;
        for (int i = 0; i < count; i++) {
            auto &v = data[i];
            left = std::max(left, std::abs(v.left));
            right = std::max(right, std::abs(v.right));
            kick = std::max(kick, v.impact);
            body = std::max(body, v.weight);
            accent = std::max(accent, v.accent);
            bass = std::max(bass, v.music.bass);
            attack = std::max(attack, v.music.attack);
            air = std::max(air, v.music.treble);
            input = std::max(input, v.input);
            if (v.music.pitch > 0)
                note = v.music.pitch;
            if (std::abs(v.music.glide) > .02f)
                pitch = std::clamp((v.music.pitch - 60) / 30, -1.f, 1.f);
        }
        Pulse p;
        float ll = 0, rr = 0, lr = 0;
        count = utTraceRead(bus, points, 128);
        for (int i = 0; i < count; i++) {
            auto &v = points[i];
            p.wave = std::max({p.wave, v.hi, -v.lo});
            ll += v.ll;
            rr += v.rr;
            lr += v.lr;
        }
        p.phase = std::clamp(lr / std::sqrt(ll * rr + 1e-12f), -1.f, 1.f);
        p.wet = utRemixWet(mixer);
        float peak = std::max(.001f, std::max(left, right)), hit = std::max(0.f, kick - .015f);
        float base = std::min(1.f, body * .65f + peak * .35f);
        p.low = std::clamp(int((hit * 222 + base * 132) * left / peak * (1 - .35f * pitch)), 0, 195);
        p.high = std::clamp(int((hit * 218 + accent * 160 + base * 78) * right / peak * (1 + .5f * pitch)), 0,
                            180);
        p.left = left;
        p.right = right;
        p.pitch = note;
        p.attack = attack;
        p.accent = accent;
        p.weight = body;
        p.impact = kick;
        p.glide = pitch;
        float l = level * forceL * std::clamp((.080f - timeL) / .04f, 0.f, 1.f);
        float r = level * forceR * std::clamp((.065f - timeR) / .04f, 0.f, 1.f);
        if (l > 0 || r > 0) {
            p.left = std::max(p.left, l);
            p.right = std::max(p.right, r);
            p.low = std::max(p.low, int(l * 208));
            p.high = std::max(p.high, int(r * 208));
            p.attack = std::max({p.attack, l, r});
            p.impact = std::max(p.impact, p.attack);
            p.weight = std::max(p.weight, l);
            p.accent = std::max(p.accent, r);
        }
        if (c.taps) {
            p.left = std::max(p.left, .31f * level);
            p.right = std::max(p.right, .39f * level);
        }
        if (c.taps)
            p.high = std::max(p.high, int(148 * level));
        age += n / rate;
        brightness = std::max(attack, brightness * float(exp(-n / (rate * .12))));
        if (input > .0003f) {
            float a = age * 1.6f + bass * 2 + 4 * p.wet, power = .18f + .58f * brightness + .24f * air;
            auto channel = [&](float phase) {
                return int(255 * power * (.54f + .46f * std::cos(a + phase)));
            };
            p.r = channel(2);
            p.g = channel(-2);
            p.b = channel(0);
            if (level > 0) {
                p.force = std::clamp(int(level * (3 + 5 * bass) + .5f), 1, 7);
                if (attack > .27f && hold <= 0)
                    hold = int(rate * .16);
                if (hold > rate * .085)
                    p.hit = std::clamp(int(7 * level + .5f), 1, 7);
            }
        }
        hold = std::max(0, hold - n);
        return p;
    }
};
} // namespace undertone
