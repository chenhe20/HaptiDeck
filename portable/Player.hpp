#pragma once
#include "../Sources/Engine.h"
#ifdef _WIN32
#include "../windows/Stage.hpp"
#include "../windows/Performance.hpp"
#endif
#include "MusicStage.hpp"
#include <algorithm>
#include <array>
#include <cmath>
#include <vector>

namespace undertone {
struct Controls {
  uint32_t held = 0, taps = 0;
  float lx = 0, ly = 0, rx = 0, ry = 0, lt = 0, rt = 0, drag = 0;
  float room = 0, echo = 0;
  float hitL = 0, hitR = 0;
  float rollL = -10, rollR = -10;
  bool unstable = false, turning = false, flippedL = false, flippedR = false;
  bool rollHitL = false, rollHitR = false;
#ifdef _WIN32
  // Physical Joy-Con buttons may share a DJ action (SL/L and SR/R).
  uint32_t joyLeft=0, joyRight=0, joyRails=0, joyShoulders=0;
  void clearJoyEdges() { joyLeft=joyRight=joyRails=joyShoulders=0; }
  uint32_t joyEvents() const {
    return (events() & ~0x300u) | joyShoulders | (joyRails << 26);
  }
#endif
  MusicStage *stage = nullptr;
  bool sessionKit = false, deckActive = false, freezeBeat = false;
  const float *spectrum = nullptr;
  float tilt = 0;
  std::array<float,2> accent{};
  bool nintendo = false;
  uint8_t zLive = 3;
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
  int low = 0, high = 0, r = 0, g = 0, b = 0, force = 0, hit = 0, rest = 0;
#ifdef _WIN32
  bool cue=false;
#endif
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
    zone(10, hit ? hit : resting >= 0 ? resting : (rest ? rest : std::min(force, 3)), hit > 0);
    zone(21, force, false);
    return out;
  }
};
class Player {
  UTBus *bus;
  UTRemix *mixer;
#ifdef _WIN32
  int bendL=0, bendR=0;
  bool kickL=true,kickR=false;
  Performance joyKit;
  // Mac Cue.apply works on one 45-sample, 3 kHz block. Preserve the actual
  // hand for rail aliases and encode the attack in the BLE impact band.
  static void joyCue(Pulse& p,uint32_t taps,float level,bool left) {
    if(!taps || level<=0)return;
    bool heavy=(taps & ((1u<<1)|(1u<<17)))!=0;
    float hz=heavy?86.f:left?142.f:182.f;
    const float notes[]={202,163,92,120};
    if(!heavy)for(int i=0;i<4;i++)if(taps&(16u<<i)){hz=notes[i];break;}
    float peak=0;
    for(int i=0;i<45;i++)
      peak=std::max(peak,std::abs(std::sin(i*6.2831853f*hz/3000)*std::sin(i*3.14159265f/45)));
    float attack=level*(heavy?.55f:.41f)*peak;
    float& hand=left?p.left:p.right;
    hand=std::min(1.f,hand+attack);
    p.impact=std::max(p.impact,attack);
    if(heavy)p.weight=std::max(p.weight,attack);
    else p.accent=std::max(p.accent,attack*.85f);
  }
#endif
  int pressLeft=0,pressRight=0;
#ifdef _WIN32
  Stage stage;
  Performance performance;
  double lastCue = -1;
  float cueHz=0,cueLeft=0,cueRight=0;
  unsigned cueFrame=64,cueRGB=0;
  unsigned heldTriggers = 0;
#else
  float brightness = 0, age = 0;
  int hold = 0;
#endif
  UTShoulders shoulders{};
  int lastPad = -1;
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
#ifdef _WIN32
    bool joy2=profile.pad==2;
    bool allowCuts=!joy2 || (profile.v[Profile::DJ] && !(c.held|c.taps) && c.lt<=.09f && c.rt<=.09f);
    if(joy2) {
      joyKit.quarter=performance.quarter;
      if(!allowCuts)chain=0;
      if(!profile.v[Profile::Motion] || !profile.v[Profile::Drums]) {
        joyKit.active=0;lastHand=0;
      }
    }
#else
    bool allowCuts=true;
#endif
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
      bool together=hand == 3 || (lastHand && lastHand != hand && gap <= .07);
#ifdef _WIN32
      if(joy2){
        if(c.hitL>0) {
          kickL=profile.v[Profile::ToneL]==0;
          joyKit.joyDrum(profile.v[Profile::ToneL],c.hitL,together);
        }
        if(c.hitR>0) {
          kickR=profile.v[Profile::ToneR]==0;
          joyKit.joyDrum(profile.v[Profile::ToneR],c.hitR,together);
        }
        if(together){
          joyKit.add(Performance::Clap,.68);
          timeL=timeR=0;forceL=forceR=c.hitR>0?c.hitR:c.hitL;
        }
      }
#endif
      if (together) {
        clap = 0;
        chain = 0;
        lastHand = 0;
      } else {
        chain = !allowCuts ? 0 : lastHand && hand != lastHand && gap >= .10 && gap <= .36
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
#ifdef _WIN32
    bool joySolo=profile.pad==2 && solo;
    if (!profile.pad || joySolo) {
      bool dj=profile.v[Profile::DJ];
      if (solo && dj) {
        if (std::abs(c.drag)>.08f && elapsed-lastCue>=.082)
          performance.add(c.drag>0?Performance::Scratch:Performance::Rewind,.72);
        float stickL=std::abs(c.lx)>std::abs(c.ly)?c.lx:c.ly;
        float stickR=std::abs(c.rx)>std::abs(c.ry)?c.rx:c.ry;
        if (std::abs(stickL)<.30f) performance.armL=true;
        if (std::abs(stickR)<.30f) performance.armR=true;
        if (performance.armL && std::abs(stickL)>.75f) {
          performance.add(stickL>0?Performance::Glide:Performance::Brake,.8);performance.armL=false;
        }
        if (performance.armR && std::abs(stickR)>.75f) {
          performance.add(stickR>0?Performance::Scratch:Performance::Rewind,.8);performance.armR=false;
        }
      }
      performance.start(dj?c.taps:0,dj?c.held:0,elapsed,profile.v[Profile::Tone],joySolo?0.f:std::max(c.hitL,c.hitR));
    }
    if (joy2) {
      elapsed+=n/rate;
      voicePhase+=float(n*15000/rate);
      float block[300];
      while(voicePhase>=1) {
        int count=std::min(300,int(voicePhase));
        voicePhase-=count;
        bool audible=joySolo || joyKit.active>0;
        for(int i=0;i<count;i++){
          block[i]=joyKit.sample(0,0,profile.amount(Profile::Volume));
          if(joySolo)block[i]+=performance.sample(c.lt,c.rt,profile.amount(Profile::Volume));
        }
        if(local && audible)utRemixVoice(mixer,block,count);
      }
      return;
    }
    if (!profile.pad) {
      timeL+=float(n/rate); timeR+=float(n/rate);
      elapsed+=n/rate;
      voicePhase+=float(n*15000/rate);
      float block[300];
      while(voicePhase>=1) {
        int count=std::min(300,int(voicePhase));
        voicePhase-=count;
        for(int i=0;i<count;i++)
          block[i]=performance.sample(profile.v[Profile::Keys]?c.lt:0,profile.v[Profile::Keys]?c.rt:0,profile.amount(Profile::Volume));
        if(local) utRemixVoice(mixer,block,count);
      }
      return;
    }
#endif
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
        if (profile.pad == 0 && profile.v[Profile::Keys] && !c.deckActive) {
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
      bool audible=timeL < .45f || timeR < .45f || clap < .2f || c.lt > 0 || c.rt > 0;
      if (local && audible)
        utRemixVoice(mixer, block, count);
    }
  }

public:
#ifdef _WIN32
  bool speaker = false, waveform = false, solo = false;
  // Joy-Con meters carry only dry-source features and the post-mix scope.
  // The plug-in processes fixed-size blocks in place, with no PCM sharing.
  std::array<float,13> meter{};
  bool externalMeter=false;
  int renderBpm=0;
  int tempo() const {return performance.locked ? int(std::round(60/performance.quarter)) : 0;}
  std::vector<UTFrame> stream;
#endif
  Profile profile;
  Field field;
  void resetShoulders() { shoulders = {}; }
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
    if (lastPad != profile.pad) {
      resetShoulders();
      pressLeft = pressRight = 0;
      head = tail = 0;
      lastPad = profile.pad;
    }
#ifdef _WIN32
    // A digital trigger can go down and up between adjacent audio callbacks.
    // Also run this in the VST host, which receives latched edges separately.
    if (profile.pad==2 && v[P::DJ] && v[P::Keys]) {
      auto trigger = [&](int &left, int key, float &value) {
        if (c.taps & (1u<<key)) left=int(rate*.065);
        if (left>0) value=1.f;
        left=std::max(0,left-n);
      };
      trigger(bendL,10,c.lt);
      trigger(bendR,11,c.rt);
    } else {
      bendL=bendR=0;
      if (profile.pad==2) c.lt=c.rt=0;
    }
#endif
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
#ifdef _WIN32
    if(renderBpm) performance.quarter=60./renderBpm;
#endif
#ifdef _WIN32
    // Match Capture.swift: analyze the source once, before deck effects.
    // The scope still follows the remix. Solo has no dry source.
    const float* dryHaptics=src;
#endif
    drums(c, n, dst != nullptr && mixer);
    utParams(bus, level, profile.amount(P::Punch), profile.amount(P::Weight));
    utArticulation(bus, profile.amount(P::Crisp), profile.amount(P::Density));
#ifdef _WIN32
    utSpace(bus, profile.amount(P::Width), profile.amount(P::Glide), speaker);
#else
    utSpace(bus, profile.amount(P::Width), profile.amount(P::Glide), 0);
#endif
#ifdef _WIN32
    if(renderBpm && profile.pad==2) {
      utParams(bus,profile.amount(P::Strength),profile.amount(P::Punch),profile.amount(P::Weight));
      // In-place hosts overwrite src in utRemixProcess.
      utAnalyze(bus,src,src+1,2,n);
    }
#endif
    if (dst && mixer) {
      auto dj = v[P::DJ] ? c : Controls{};
#ifdef _WIN32
      if (solo) dj={};
      if (!v[P::Keys] || dj.lt<=.09f) dj.lt=0;
      if (!v[P::Keys] || dj.rt<=.09f) dj.rt=0;
#endif
      utRemixControl(mixer, dj.taps, dj.held, dj.lx, dj.ly, dj.rx, dj.ry, dj.lt,
#ifdef _WIN32
                     dj.rt, profile.amount(P::Volume),
                     float(std::round(60/performance.quarter)));
      utDeck(mixer, dj.drag, dj.room, dj.echo);
#else
                     dj.rt, profile.amount(P::Volume), c.stage ? c.stage->beat.bpm : 144);
      utDeck(mixer, dj.drag, std::max(0.f,dj.tilt), std::max(0.f,-dj.tilt));
#endif
      utJoyField(mixer, field.spread, field.landing, paired);
      if (parallelFX) {
        utRemixReturn(mixer, src, dst, n);
      } else {
        utRemixProcess(mixer, src, dst, n);
#ifdef _WIN32
        if (solo) for(int i=0;i<2*n;i++) dst[i]=std::clamp(dst[i]*4.f,-.95f,.95f);
#endif
        src = dst;
      }
    }
#ifdef _WIN32
    if(renderBpm && profile.pad!=2) return {};
#endif
#ifdef _WIN32
    // Joy-Con solo notes already have a side-specific pulse. Analyzing
    // their stereo return would also start the opposite motor.
    const float* hapticSource=(profile.pad==2 || (!profile.pad && !solo && !speaker))?dryHaptics:src;
    if(!renderBpm && !externalMeter) utAnalyze(bus, hapticSource, hapticSource + 1, 2, n);
#else
    utAnalyze(bus, src, src + 1, 2, n);
#endif
    utTrace(bus, src, src + 1, 2, n);
    UTFrame data[256];
    UTPoint points[128];
    int count = utRead(bus, data, 256, 0);
#ifdef _WIN32
    const int frameCount=count;
    if ((speaker || waveform) && count>0) {
      if (stream.size()+count>384) stream.clear();
      stream.insert(stream.end(), data, data+count);
    } else if (!speaker && !waveform) stream.clear();
#endif
    float left = 0, right = 0, kick = 0, body = 0, accent = 0, bass = 0,
          attack = 0, air = 0, input = 0, pitch = 0, note = 0;
    float glide=0;
    for (int i = 0; i < count; i++) {
      auto &v = data[i];
      if(std::abs(v.music.glide)>std::abs(glide))glide=v.music.glide;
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
    p.wet = mixer ? utRemixWet(mixer) : 0;
#ifdef _WIN32
    if(renderBpm) {
      meter={left,right,kick,body,accent,bass,attack,air,input,note/128.f,glide,p.phase,p.wave};
      return {};
    }
    if(externalMeter) {
      left=meter[0];right=meter[1];kick=meter[2];body=meter[3];accent=meter[4];
      bass=meter[5];attack=meter[6];air=meter[7];input=meter[8];note=meter[9]*128;
      glide=meter[10];p.phase=meter[11];p.wave=meter[12];
    }
#endif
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
#ifdef _WIN32
    if (profile.pad==2) p.glide=glide;
    if (!profile.pad) {
      // Same compatible motor envelopes as Packet.control in Output.swift.
      p.glide=glide;
      p.high=int(std::min(116.f,(hit*181+accent*106+base*64)*(right/peak)));
      p.low=int(std::min(124.f,(hit*182+base*104)*(left/peak)));
      if(std::abs(glide)>0){
        float f=std::clamp((note-30)/60,0.f,1.f);
        p.high=int(std::min(116.f,p.high+right*(90+175*f)));
        p.low=int(std::min(124.f,p.low+left*(205-125*f)));
      }
    }
#endif
    float l = level * forceL * std::clamp((.080f - timeL) / .04f, 0.f, 1.f);
    float r = level * forceR * std::clamp((.065f - timeR) / .04f, 0.f, 1.f);
#ifdef _WIN32
    if(profile.pad==2) {
      auto drumPulse=[&](float force,float age,bool kick) {
        float d=kick?.068f:.052f;
        return level*force*std::clamp((d-age)/(d-.024f),0.f,1.f);
      };
      l=drumPulse(forceL,timeL,kickL);r=drumPulse(forceR,timeR,kickR);
      timeL+=float(n/rate);timeR+=float(n/rate);
      float hit=std::max(l,r);
      if(hit>0) {
        p.left=std::max(p.left,l);p.right=std::max(p.right,r);
        p.attack=std::max(p.attack,hit);p.impact=std::max(p.impact,hit*.8f);
        float bass=std::max(kickL?l:0.f,kickR?r:0.f);
        float bright=std::max(kickL?0.f:l,kickR?0.f:r);
        p.weight=std::max(p.weight,bass*.84f);p.accent=std::max(p.accent,bright*.86f);
        p.pitch=bass>bright?53:103;
      }
    } else
#endif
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
    const bool useShoulders = c.nintendo && profile.pad != 0;
    const uint32_t cueTaps = useShoulders ? c.taps & ~3072u : c.taps;
    if (!keyPulse || !v[P::DJ]) pressLeft=pressRight=0;
    if (keyPulse && v[P::DJ]) {
      // A short attack on the pressed side, independent of music peaks.
      constexpr uint32_t leftKeys = 0xf0u | (1u<<8) | (1u<<10) | (1u<<12) | (1u<<14) | (1u<<17);
      uint32_t cues=c.sessionKit ? cueTaps & ~0xf8u : cueTaps;
      uint32_t lKeys=cues & leftKeys, rKeys=cues & ~leftKeys;
      double duration=.040;
#ifdef _WIN32
      if (profile.pad==2) {
        uint32_t mapped=c.joyLeft | c.joyRight;
        lKeys=(lKeys & ~mapped) | c.joyLeft;
        rKeys=(rKeys & ~mapped) | c.joyRight;
        if (directionalKeys) {
          joyCue(p,lKeys,level,true);joyCue(p,rKeys,level,false);
          lKeys=rKeys=0;pressLeft=pressRight=0;
        }
      }
#endif
      if (lKeys) pressLeft = int(rate * duration);
      if (rKeys) pressRight = int(rate * duration);
      auto press = [&](int &remaining, float &amplitude, int &motor) {
        if (remaining <= 0) return;
        const float strength = (c.stage ? level*(1.9f-.9f*level) : level) * (remaining > rate * duration * .5 ? .95f : .48f);
        amplitude = std::max(amplitude, strength);
        motor = std::max(motor, int(220 * strength));
        p.impact = std::max(p.impact, strength);
        p.accent = std::max(p.accent, strength);
        remaining = std::max(0, remaining - n);
      };
      press(pressLeft, p.left, p.low);
      press(pressRight, p.right, p.high);
    }
#ifdef _WIN32
    performance.observe(elapsed,bass,attack);
    stage.update(p, elapsed, input, bass, air,
                 v[P::Lights] ? profile.amount(P::Brightness) : 0,
                 v[P::Triggers] && level>0 ? profile.amount(P::Force) : 0);
    unsigned triggerKeys=(c.lt>.09f ? 1024u : 0u) | (c.rt>.09f ? 2048u : 0u);
    if (v[P::Keys]) c.taps |= triggerKeys & ~heldTriggers;
    heldTriggers=triggerKeys;
    // Keep all 64 samples even when the audio block is only 10 ms.
    // A new physical press takes priority over the swipe repeat limiter.
    if (!keyPulse && v[P::DJ] && (c.taps || (std::abs(c.drag)>.08f && elapsed-lastCue>=.082))) {
      lastCue=elapsed;
      p.cue=true;
      unsigned key=0;
      if (c.taps) while (!(c.taps & (1u<<key))) ++key;
      bool scratch=!c.taps;
      bool onLeft=scratch ? c.drag<0 : (c.taps & (0xc0u | 1u<<8 | 1u<<10 | 1u<<12 | 1u<<14))!=0;
      bool heavy=(c.taps & (2u | 1u<<17))!=0;
      constexpr float pitches[]={202,163,92,120};
      cueHz=scratch ? 125+90*std::abs(c.drag) : heavy ? 86.f :
            key>=4 && key<=7 ? pitches[key-4] : onLeft ? 142.f : 182.f;
      constexpr unsigned colors[]={0xff4dbb,0xff455e,0x42dcff,0x65ffa3,0x75aaff,0x00ffcc,
        0xff802d,0xffd850,0x935aff,0xff49b4,0x219bff,0xff9944,0xf4772e,0xeafa56,
        0x508aff,0x48eadc,0xffedbb,0xff3434,0x6776ff};
      cueRGB=scratch ? (onLeft ? 0x00cfff : 0xee55ff) : colors[key%19];
      float strength=scratch ? .20f+std::abs(c.drag)*.18f : heavy ? .55f : .41f;
      cueLeft=strength*(onLeft || heavy ? 1.f : .25f);
      cueRight=strength*(!onLeft || heavy ? 1.f : .25f);
      cueFrame=0;
    }
    if (!v[P::DJ]) {cueFrame=64; lastCue=-1;}
    if (!keyPulse && elapsed-lastCue<.060) {
      p.left=std::max(p.left,level*cueLeft);
      p.right=std::max(p.right,level*cueRight);
      p.low=std::max(p.low,int(p.left*208));
      p.high=std::max(p.high,int(p.right*208));
      p.impact=std::max({p.impact,level*cueLeft,level*cueRight});
    }
    if (waveform && frameCount>0) {
      for (int i=0;i<frameCount && cueFrame<64;++i,++cueFrame) {
        float x=level*std::sin(cueFrame*6.2831853f*cueHz/3000)*std::sin(3.1415926f*cueFrame/64);
        auto& f=stream[stream.size()-frameCount+i];
        f.left=std::clamp(f.left+x*cueLeft,-1.f,1.f);
        f.right=std::clamp(f.right+x*cueRight,-1.f,1.f);
      }
    }
    if (v[P::Lights] && elapsed-lastCue<.24) {
      float a=profile.amount(P::Brightness);
      float t=std::min(1.f,float(.24-(elapsed-lastCue))*10);
      auto tint=[&](int base,int shift){return int(base*(1-t)+t*a*((cueRGB>>shift)&255));};
      p.r=tint(p.r,16); p.g=tint(p.g,8); p.b=tint(p.b,0);
    }
#else
    if (!keyPulse && cueTaps) {
      p.left = std::max(p.left, .31f * level);
      p.right = std::max(p.right, .39f * level);
    }
    if (!keyPulse && cueTaps)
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
#endif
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
      if ((c.sessionKit || c.deckActive) && v[P::DJ]) {
        auto drums=stage.feedback(elapsed,c.deckActive ? c.taps&0xf0u : c.taps,c.held);
        float gain=level*(2-level);
        float l=std::max(drums[0],c.accent[0])*gain;
        float r=std::max(drums[1],c.accent[1])*gain;
        p.left=std::max(p.left,l);
        p.right=std::max(p.right,r);
        p.low=std::max(p.low,int(255*l));
        p.high=std::max(p.high,int(255*r));
        p.impact=std::max({p.impact,l,r});
        p.weight=std::max(p.weight,l);
        p.accent=std::max(p.accent,r);
      }
      if(!c.freezeBeat) stage.beat.observe(elapsed,bass,attack);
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
    // Finger feedback stays immediate even when the music needs output delay.
    // It never enters the remix, beat tracker, or delayed playback queue.
    if (useShoulders) {
      uint8_t down = ((c.held >> 10) & 3) | (c.lt > .25f ? 1 : 0) | (c.rt > .25f ? 2 : 0);
      auto z = utNintendoShoulders(&shoulders, elapsed, c.zLive, down, (c.taps >> 10) & 3,
                                  v[P::DJ] ? level : 0, bass, attack, c.stage ? c.stage->beat.bpm : 140);
      p.left = std::max(p.left, z.left);
      p.right = std::max(p.right, z.right);
      p.low = std::max(p.low, int(255 * z.left));
      p.high = std::max(p.high, int(255 * z.right));
      p.attack = std::max(p.attack, z.impact);
      p.impact = std::max(p.impact, z.impact);
      p.weight = std::max(p.weight, z.weight);
      p.accent = std::max(p.accent, z.accent);
    }
    return p;
  }
};
} // namespace undertone
