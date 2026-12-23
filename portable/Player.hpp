#pragma once
#include "../Sources/Engine.h"
#include "MusicStage.hpp"
#include <algorithm>
#include <array>
#include <cmath>
#include <vector>

namespace undertone {
struct Controls {
  uint32_t held = 0, taps = 0;
  float lx = 0, ly = 0, rx = 0, ry = 0, lt = 0, rt = 0, drag = 0;
  float hitL = 0, hitR = 0;
  float rollL = -10, rollR = -10;
  bool unstable = false, turning = false, flippedL = false, flippedR = false;
  bool rollHitL = false, rollHitR = false;
  MusicStage *stage = nullptr;
  bool sessionKit = false;
  const float *spectrum = nullptr;
  float tilt = 0;
  uint32_t events() const {
    return taps | (hitL > 0 ? 1u << 19 : 0) | (hitR > 0 ? 1u << 20 : 0) |
           (std::abs(drag) > .1f ? 1u << 21 : 0);
  }
};
// Order matches portable/ui/Panel.html. Keep all controller profiles together.
struct Profile {
  enum Index {
    Strength,
    Triggers,
    Lights,
    Brightness,
    DJ,
    Keys,
    Motion,
    Drums,
    ToneL,
    ToneR,
    Tone,
    Sensitivity,
    Volume,
    Punch,
    Weight,
    Crisp,
    Density,
    Width,
    Glide,
    Force,
    Delay,
    Count
  };
  int pad = 0;
  std::array<int, Count> v{54, 1,  1,  80, 1,  1,  1,  1,  0,  3, 0,
                           55, 65, 94, 67, 72, 68, 78, 72, 45, 0};
  void read(int selected, const int *data) {
    pad = std::clamp(selected, 0, 4);
    for (int i = 0; i < Count; ++i)
      v[i] = std::clamp(data[i], 0, i == Delay ? 300 : 100);
  }
  bool joy() const { return pad == 2 || pad == 4; }
  float amount(Index i) const { return v[i] * .01f; }
  float sensitivity() const { return !pad ? .45f + amount(Sensitivity) : 1.f; }
};
// Keep the timing and envelopes in sync with JoyField in Sources/Nintendo.swift.
struct Field {
  float spread = 0, landing = -1, lastSpeed = 0;
  double speed = 0, top = 0, target = 0, now = 0, valid = -1;
  double candidate = -1, highAt = 0, pulseAt = -1;
  bool open = false;
  bool closing() const { return !open && pulseAt >= 0 && now - pulseAt < .52; }
  void step(double angle, double dt, bool stable = true, bool turning = false) {
    landing = -1;
    now += dt;
    dt = std::min(dt,.05);
    if (stable) {
      const double previous = target;
      const double request = std::clamp((angle - .31) / .43, 0., 1.);
      if (!request || turning) {
        candidate = -1;
        target = 0;
      } else {
        if (candidate < 0) candidate = now;
        if (open || now - candidate >= .065) target = request;
      }
      valid = now;
      if (!open || target >= top - .055) {
        top = std::max(target, double(spread));
        highAt = now;
        speed = 0;
      } else if (top > .25 && (target > 0 || previous > 0)) {
        double rate = (top - target) / std::max(.04, now - highAt);
        double a = std::clamp((rate - 1.15) / 3.4, 0., 1.);
        speed = a*a*(3 - 2*a);
      }
    } else if (now - valid > .12) {
      target = speed = 0;
      candidate = -1;
    }
    const double spring = target < spread ? .085 - .071*speed : .052;
    spread += float(dt/(spring+dt))*(float(target)-spread);
    if (spread < .002f) spread = 0;
    if (!open && spread > .32f) {
      open = true;
      pulseAt = now;
    } else if (open && spread < .055f) {
      open = false;
      if (now - valid < .10 && !turning) {
        lastSpeed = landing = float(speed);
        pulseAt = now;
      } else pulseAt = -1;
      top = speed = 0;
    }
  }
};
struct Pulse {
  int low = 0, high = 0, r = 0, g = 0, b = 0, force = 0, hit = 0;
  float wave = 0, phase = 0, wet = 0;
  float left = 0, right = 0, pitch = 0, attack = 0, accent = 0;
  float weight = 0, impact = 0, glide = 0;
  int resting = -1;
  std::array<uint8_t, 10> nintendo(bool single = false) const {
    std::array<uint8_t, 10> data{};
    utNintendo(data.data(), 0, left, right, pitch, attack, accent, single);
    return data;
  }
  // DualSense common payload. The USB report ID is prepended by the transport.
  std::array<uint8_t, 47> effects(bool light, bool triggers,
                                  bool release = false) const {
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
    zone(10, hit ? hit : resting >= 0 ? resting : std::min(force, 3), hit > 0);
    zone(21, force, false);
    return out;
  }
};
class Player {
  UTBus *bus;
  UTRemix *mixer;
  float brightness = 0, age = 0;
  int hold = 0, pressLeft = 0, pressRight = 0;
  double rate, elapsed = 0, lastHit = -1;
  int lastHand = 0, chain = 0;
  float forceL = 0, forceR = 0, timeL = 1, timeR = 1, clap = 1;
  // Drum synthesis runs at the same 15 kHz as the remix voice input.
  float voicePhase = 0;
  uint32_t seed = 1;
  float oscillator = 0, lead = 0;
  struct Delayed {
    double due = 0;
    Pulse p;
  };
  std::array<Delayed, 256> queue{};
  unsigned head = 0, tail = 0;
  int oldDelay = 0;
  static float sound(int id, float t, float noise) {
    if (t >= .4f)
      return 0;
    switch (id) {
    case 0:
      return .46f * std::sin(330 * t + 6 * (1 - std::exp(-95 * t))) *
             std::exp(-14 * t);
    case 1:
      return (.34f * noise + .24f * std::sin(1220 * t)) * std::exp(-21 * t);
    case 2:
      return .36f * std::sin(5160 * t) * std::exp(-47 * t);
    case 3:
      return (.33f * std::sin(5160 * t) + .18f * noise) * std::exp(-47 * t);
    case 4:
      return .32f * noise * std::exp(-27 * t) * (1 + .7f * std::sin(t * 530));
    case 5:
      return .31f * noise * std::exp(-88 * t);
    case 6:
      return t < .208f ? .3f * noise * std::exp(-91 * std::fmod(t, .06944f))
                       : 0;
    case 7:
      return (.21f * std::sin(2639 * t) + .15f * std::sin(3521 * t)) *
             std::exp(-11 * t);
    default:
      return (.36f * std::sin(5480 * t) + .13f * std::sin(11076 * t)) *
             std::exp(-51 * t);
    }
  }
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
        chain = lastHand && hand != lastHand && gap >= .10 && gap <= .36
                    ? chain + 1
                    : 1;
        if (profile.v[Profile::DJ] && chain == 3)
          c.taps |= 1u << 9;
        if (profile.v[Profile::DJ] && chain == 4) {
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
        static constexpr int kit[] = {5, 6, 2, 4, 7, 8};
        const int tone = kit[std::min(5, profile.v[Profile::Tone])];
        float v = forceL * sound(profile.pad ? profile.v[Profile::ToneL] : tone,
                                 timeL, noise) +
                  forceR * sound(profile.pad ? profile.v[Profile::ToneR] : tone,
                                 timeR, noise);
        if (clap < .14f)
          v += .16f * noise * std::exp(-31 * clap);
        if (profile.pad == 0 && profile.v[Profile::Keys]) {
          oscillator =
              std::fmod(oscillator + (300 + 125 * c.lt) / 15000.f, 6.283185f);
          lead = std::fmod(lead + (1810 + 980 * c.rt) / 15000.f, 6.283185f);
          v += .24f * c.lt * std::sin(oscillator) +
               .12f * c.rt * (std::sin(lead) + .34f * std::sin(2 * lead));
        }
        block[i] = v * profile.amount(Profile::Volume) * 1.4f;
        timeL += 1.f / 15000;
        timeR += 1.f / 15000;
        clap += 1.f / 15000;
      }
      if (local &&
          (timeL < .45f || timeR < .45f || clap < .2f || c.lt > 0 || c.rt > 0))
        utRemixVoice(mixer, block, count);
    }
  }

public:
  Profile profile;
  Field field;
  explicit Player(double sr = 48000)
      : bus(utCreate(sr)), mixer(utRemixCreate(sr)), rate(sr) {
    utSpace(bus, .82f, .8f, 0);
    utArticulation(bus, .8f, .72f);
  }
  Player(const Player &) = delete;
  Player &operator=(const Player &) = delete;
  ~Player() {
    utRemixDestroy(mixer);
    utDestroy(bus);
  }
  // Stereo interleaved. An optional parallel FX return keeps haptics on the source.
  Pulse tick(const float *src, float *dst, int n, float level,
             Controls c = {}, bool parallelFX = false, bool directionalKeys = false) {
    using P = Profile;
    const auto &v = profile.v;
    const bool paired = profile.joy() && v[P::Motion] && v[P::DJ] &&
                        v[P::Volume] && c.rollL > -4 && c.rollR > -4 &&
                        !(c.held | c.taps) && c.lt <= .09f && c.rt <= .09f;
    if (paired) {
      float l = field.open && c.flippedL ? 1.5707963f : c.rollL;
      float r = field.open && c.flippedR ? 1.5707963f : c.rollR;
      field.step(std::min(l,r), n / rate, !c.unstable, c.turning);
      if (c.rollHitL) c.hitL = 0;
      if (c.rollHitR) c.hitR = 0;
    } else field = {};
    if (!v[P::Motion] || (profile.joy() && !v[P::Drums])) {
      c.hitL = c.hitR = 0;
      forceL = forceR = 0;
      clap = 1;
      chain = 0;
    }
    drums(c, n, dst != nullptr);
    utParams(bus, level, profile.amount(P::Punch), profile.amount(P::Weight));
    utArticulation(bus, profile.amount(P::Crisp), profile.amount(P::Density));
    utSpace(bus, profile.amount(P::Width), profile.amount(P::Glide), 0);
    if (dst) {
      const auto dj = v[P::DJ] ? c : Controls{};
      utRemixControl(mixer, dj.taps, dj.held, dj.lx, dj.ly, dj.rx, dj.ry, dj.lt,
                     dj.rt, profile.amount(P::Volume), c.stage ? c.stage->beat.bpm : 144);
      utDeck(mixer, dj.drag, std::max(0.f,dj.tilt), std::max(0.f,-dj.tilt));
      utJoyField(mixer, field.spread, field.landing, paired);
      if (parallelFX) {
        utRemixReturn(mixer, src, dst, n);
      } else {
        utRemixProcess(mixer, src, dst, n);
        src = dst;
      }
    }
    utAnalyze(bus, src, src + 1, 2, n);
    utTrace(bus, src, src + 1, 2, n);
    UTFrame data[256];
    UTPoint points[128];
    int count = utRead(bus, data, 256, 0);
    float left = 0, right = 0, kick = 0, body = 0, accent = 0, bass = 0,
          attack = 0, air = 0, input = 0, pitch = 0, note = 0;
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
    float peak = std::max(.001f, std::max(left, right)),
          hit = std::max(0.f, kick - .015f);
    float base = std::min(1.f, body * .65f + peak * .35f);
    p.low = std::clamp(
        int((hit * 222 + base * 132) * left / peak * (1 - .35f * pitch)), 0,
        195);
    p.high = std::clamp(int((hit * 218 + accent * 160 + base * 78) * right /
                            peak * (1 + .5f * pitch)),
                        0, 180);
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
    const bool keyPulse = parallelFX || directionalKeys;
    if (keyPulse && v[P::DJ]) {
      // A short attack on the pressed side, independent of music peaks.
      constexpr uint32_t leftKeys = 0xf0u | (1u<<8) | (1u<<10) | (1u<<12) | (1u<<14) | (1u<<17);
      uint32_t cues=c.sessionKit ? c.taps & ~0xf8u : c.taps;
      if (cues & leftKeys) pressLeft = int(rate * .040);
      if (cues & ~leftKeys) pressRight = int(rate * .040);
      auto press = [&](int &remaining, float &amplitude, int &motor) {
        if (remaining <= 0) return;
        const float strength = (c.stage ? level*(1.9f-.9f*level) : level)
                               * (remaining > rate * .02 ? .95f : .48f);
        amplitude = std::max(amplitude, strength);
        motor = std::max(motor, int(220 * strength));
        p.impact = std::max(p.impact, strength);
        p.accent = std::max(p.accent, strength);
        remaining = std::max(0, remaining - n);
      };
      press(pressLeft, p.left, p.low);
      press(pressRight, p.right, p.high);
    } else if (!keyPulse && c.taps) {
      p.left = std::max(p.left, .31f * level);
      p.right = std::max(p.right, .39f * level);
    }
    if (!keyPulse && c.taps)
      p.high = std::max(p.high, int(148 * level));
    age += n / rate;
    brightness = std::max(attack, brightness * float(exp(-n / (rate * .12))));
    if (input > .0003f) {
      float a = age * 1.6f + bass * 2 + 4 * p.wet,
            power = .18f + .58f * brightness + .24f * air;
      auto channel = [&](float phase) {
        return int(255 * profile.amount(P::Brightness) * power *
                   (.54f + .46f * std::cos(a + phase)));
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
    if (!v[P::Triggers] || !v[P::Force])
      p.hit = p.force = 0;
    else {
      float scale = .25f + profile.amount(P::Force) * 1.5f;
      p.force = std::min(7, int(p.force * scale + .5f));
      p.hit = std::min(7, int(p.hit * scale + .5f));
    }
    if (!v[P::Lights])
      p.r = p.g = p.b = 0;
    if (level > 0 && field.pulseAt >= 0) {
      double t = field.now - field.pulseAt;
      double duration = field.open ? .091 : .24 - .115 * field.lastSpeed;
      if (field.open && t >= .138) t -= .138;
      if (t < duration) {
        float peak = level * (field.open ? 1.f : .32f + .68f * field.lastSpeed);
        float power = peak * float(std::min(1., (duration-t)/(duration*.56)));
        p.left = p.right = p.impact = p.attack = power;
        p.weight = field.open ? power*.38f : power;
        p.accent = field.open ? power : power*(.12f+.41f*field.lastSpeed);
        p.pitch = field.open ? 105 : 48;
        p.low = p.high = int(power * 205);
      } else if (t < duration + .043) {
        p.left *= .12f;
        p.right *= .12f;
        p.low = int(p.low*.12f);
        p.high = int(p.high*.12f);
      }
    }
    if (c.stage) {
      // Session meters have no stereo PCM. Derive a low/high tactile split
      // and keep it in the same delay queue as the rest of the performance.
      if (const float *s=c.spectrum) {
        input=s[0]; attack=s[1]; bass=s[2]; air=s[3];
        p.wave=std::max(p.wave,input);
        // A phone's meter is smoothed. Restore the attack without raising
        // the noise floor or extending the decay between successive kicks.
        float drive=level*(2.38f-.98f*level);
        float snap=std::pow(std::clamp(attack,0.f,1.f),.78f);
        float impact=snap*drive*profile.amount(P::Punch);
        float body=bass*drive*profile.amount(P::Weight);
        float edge=air*snap*drive*profile.amount(P::Crisp);
        float width=profile.amount(P::Width);
        float shift=s[4]*profile.amount(P::Glide);
        float l=.65f*impact+.58f*body;
        float r=.51f*impact+.72f*edge;
        float center=(l+r)*.5f;
        p.left=std::max(p.left,std::clamp(center+width*(l-center)-shift*.25f*impact,0.f,1.f));
        p.right=std::max(p.right,std::clamp(center+width*(r-center)+shift*.25f*impact,0.f,1.f));
        p.low=std::max(p.low,int(255*p.left));
        p.high=std::max(p.high,int(240*p.right));
        p.impact=std::max(p.impact,impact);
        p.weight=std::max(p.weight,body);
        p.attack=std::max(p.attack,impact);
        p.accent=std::max(p.accent,edge);
        p.glide=shift;
        if (input>.001f) p.pitch=60+24*shift;
      }
      auto &stage=*c.stage;
      if (c.sessionKit && v[P::DJ]) {
        auto drums=stage.feedback(elapsed,c.taps,c.held);
        float gain=level*(2-level);
        float l=drums[0]*gain, r=drums[1]*gain;
        p.left=std::max(p.left,l);
        p.right=std::max(p.right,r);
        p.low=std::max(p.low,int(255*l));
        p.high=std::max(p.high,int(255*r));
        p.impact=std::max({p.impact,l,r});
        p.weight=std::max(p.weight,l);
        p.accent=std::max(p.accent,r);
      }
      stage.beat.observe(elapsed,bass,attack);
      auto rgb=stage.lights(elapsed,float(n/rate),bass,air,std::max(attack,p.impact),
                            input,p.wet,v[P::Lights] ? profile.amount(P::Brightness) : 0);
      p.r=int(rgb[0]); p.g=int(rgb[1]); p.b=int(rgb[2]);
      stage.triggers(elapsed,bass,attack,input,v[P::Triggers] ? profile.amount(P::Force):0,
                     p.force,p.resting,p.hit);
    }
    if (oldDelay != v[P::Delay]) {
      head = tail = 0;
      oldDelay = v[P::Delay];
    }
    if (oldDelay > 0) {
      if (head - tail >= queue.size())
        ++tail;
      queue[head++ % queue.size()] = {elapsed + oldDelay * .001, p};
      Pulse due;
      while (head != tail &&
             queue[tail % queue.size()].due <= elapsed + .000001)
        due = queue[tail++ % queue.size()].p;
      due.phase = p.phase;
      due.wave = p.wave;
      due.wet = p.wet;
      p = due;
    }
    return p;
  }
};
} // namespace undertone
