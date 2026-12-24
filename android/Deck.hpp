#pragma once
#include "../portable/Player.hpp"

// Audio-thread state. The same clock drives the five EQ control points,
// controller transients and panel. No Android API or allocation in this path.
struct Deck {
  static float unit(float v) { return std::clamp(v, 0.f, 1.f); }
  static float axis(float x) { return std::copysign(unit((std::abs(x) - .15f) / .85f), x); }
  // Pro reports include gravity at bytes 48..53, little-endian, 4096/g.
  struct Pose {
    double sample = -10;
    float pitch = 0, roll = 0, yaw = 0;
    void read(const uint8_t *p, double now) {
      auto g = [&](int i) { return int16_t(p[i] | (p[i + 1] << 8)) / 4096.f; };
      float x = g(48), y = g(50), z = g(52);
      float norm = std::sqrt(x * x + y * y + z * z);
      if (norm < .68f || norm > 1.32f) return;
      // Integrate quick flat turns as well as steering-wheel roll. Ignore bias
      // near rest and never integrate across a missing packet stream.
      float gz = int16_t(p[58] | (p[59] << 8)) * .061f;
      if (now - sample > .15)
        yaw = 0;
      else if (std::abs(gz) > 6)
        yaw += gz * .01745329f * float(now - sample);
      float f = now - sample > .15 ? 1.f : .42f;
      pitch += f * (std::atan2(y, std::hypot(x, z)) - pitch);
      roll += f * (std::atan2(x, std::hypot(y, z)) - roll);
      sample = now;
    }
  };
  enum Key : unsigned {
    Radio = 1,
    Drop = 2,
    Flip = 4,
    Bounce = 8,
    L = 256,
    R = 512,
    ZL = 1024,
    ZR = 2048,
    Scoop = 4096,
    Build = 8192,
    BassLock = 16384,
    BeatLock = 32768,
    Motion = 65536,
    Reset = 131072,
    Cut = 262144
  };
  // Accept the platform button when delivered. L3 also works on Android
  // drivers that route PS/Home to the system. Short presses still lock bass.
  struct Modifier {
    double began = -1;
    bool ignore = false;
    void apply(double now, unsigned &down, unsigned &edge, bool enabled) {
      if ((down & (BassLock | BeatLock)) == (BassLock | BeatLock)) {
        began = -1;
        ignore = true;
        down |= Reset;
      }
      if (ignore) {
        ignore = (down & (BassLock | BeatLock)) != 0;
        down &= ~(BassLock | BeatLock);
        edge &= ~(BassLock | BeatLock);
      }
      if (!enabled) {
        began = -1;
        return;
      }
      if ((down & BassLock) && began < 0) began = now;
      if (began < 0) return;
      bool held = now - began >= .25;
      if (!(down & BassLock)) {
        if (!held) edge |= BassLock;
        began = -1;
      } else {
        down &= ~BassLock;
        edge &= ~BassLock;
        if (held) down |= Motion;
      }
    }
  };
  enum Flag {
    BassHeld = 1,
    BeatHeld = 2,
    Moving = 4,
    Charging = 8,
    Falling = 16,
    Landing = 32,
    Bouncing = 64,
    Scooped = 128,
    Armed = 256,
    Shut = 512,
    Clear = 1024,
    Bell = 2048,
    Touch = 4096,
    SwipeUp = 8192
  };
  std::array<float, 5> cuts{};
  int flags = 0, division = 0, progress = 0, sweep = 0;
  float depth = 0, width = 0;
  bool gating = false;
  unsigned previous = 0, block = 0;
  bool bassLock = false, beatLock = false, neutral = false, posed = false, away = false;
  int lockedRate = 4, lastRate = 4;
  float lockedDepth = 1, lastDepth = 1, pitch = 0, roll = 0, yaw = 0;
  double lastOnset = -10, lastMove = -10, lastUpdate = -10, anchor = -10, seenBeat = -10,
         beat = .42857;
  double shoulder = -10, bounceAt = -10, drop = -10, build = -10, scoop = -10, flip = -10,
         radio = -10;
  double landing = -10, clearAt = -10, tail = -10, cutAt = -10;
  double modeAt = -10, bellAt = -10, scratchAt = -10;
  int scratchSide = -1;
  bool tilted = false;
  // Use existing SessionVoice one-shots. The flags persist for display,
  // while the voice starts only on the first block of each gesture.
  enum Voice : unsigned { RewindVoice = 1u << 12, RiseVoice = 1u << 13, BellVoice = 1u << 15 };
  unsigned voiceHits = 0;
  int rebound = -1, swipeDir = 0;
  double swipeAt = -10;
  bool swipeHeld = false;
  int gateKey = 0;
  bool wasClosed = false;
  float returnSpeed = -1;
  double until[2] = {-10, -10};
  float power[2] = {};
  void hit(double t, int side, float gain, double length) {
    until[side] = t + length;
    power[side] = gain;
  }
  void slam(double t) {
    landing = t;
    hit(t, 0, 1, .115);
    hit(t, 1, 1, .095);
  }
  static double frac(double x) { return x - std::floor(x); }
  void step(double t, undertone::Controls &c, unsigned down, unsigned taps,
            const undertone::BeatGuide &clock, const undertone::Field &field, const Pose &pose,
            bool motion, float amount, float touch = 0) {
    if (t - lastUpdate > .15) *this = {};
    lastUpdate = t;
    voiceHits = 0;
    cuts.fill(0);
    flags = division = progress = sweep = 0;
    depth = width = 0;
    const unsigned raw = down;
    if (((taps | down) & Reset) || (down & (BassLock | BeatLock)) == (BassLock | BeatLock)) {
      *this = {};
      lastUpdate = clearAt = t;
      block = down;
      neutral = true;
    }
    block &= down;
    down &= ~block;
    taps &= ~block;
    if (neutral) {
      flags = Clear;
      if (std::max({std::abs(c.lx), std::abs(c.ly), std::abs(c.rx), std::abs(c.ry), c.lt, c.rt}) <
              .16f &&
          !(raw & Reset))
        neutral = false;
      return;
    }
    unsigned edge = taps | (down & ~previous), up = previous & ~down;
    previous = down;
    float mix = unit(amount * 2.5f);
    // Anchor on the last observed bass attack. Keep the grid coasting while
    // cutting, so a gate reopening cannot re-trigger the beat detector.
    if (clock.last != seenBeat) {
      seenBeat = clock.last;
      if (seenBeat >= 0 && !gating) {
        double period = 60. / std::clamp(clock.bpm, 75, 200);
        if (t - lastOnset > 2.4)
          anchor = t;
        else {
          double target = anchor + std::round((t - anchor) / beat) * beat;
          if (std::abs(t - target) < .085) anchor = target + .4 * (t - target);
        }
        lastOnset = t;
        beat = period;
      }
    }
    if (anchor < 0 || (t - lastOnset > 2.4 && !gating && (edge & (L | R | Build | Flip))))
      anchor = t;
    double phase = (t - anchor) / beat;
    if (edge & BassLock) bassLock = !bassLock;
    if (edge & BeatLock) {
      beatLock = !beatLock;
      if (beatLock) {
        lockedRate = t - lastMove < 1.5 ? lastRate : 4;
        lockedDepth = t - lastMove < 1.5 ? lastDepth : 1;
      }
    }
    if (edge & (L | R)) {
      gateKey = (edge & R) ? R : L;
      shoulder = t;
    }
    if (edge & Bounce) {
      bounceAt = t;
      rebound = -1;
    }
    if (edge & Radio) radio = t;
    if (edge & Flip) flip = t;
    if (edge & Build) build = t;
    if (up & Build) build = -10;
    if (up & Drop) drop = -10;
    if (edge & Drop) drop = t;
    if (edge & Scoop) scoop = t;
    bool chord = (down & (L | R)) == (L | R);
    if (chord) shoulder = -10;
    if ((edge & Cut) || (chord && (edge & (L | R)))) cutAt = t;
    if (edge & Motion) {
      modeAt = t;
      tilted = false;
    }
    if (((up & Motion) || ((edge & Motion) && !(down & Motion))) && !tilted && t - modeAt < .22) {
      bellAt = t;
      voiceHits |= BellVoice;
      hit(t, 1, .9f, .06);
    }
    if (t - bellAt < .32) flags |= Bell;
    if (!(down & (Build | Drop)) && std::max(build, drop) >= 0 &&
        t - std::max(build, drop) >= .075) {
      slam(t);
      build = drop = -10;
    }
    if ((up & (Drop | Build | ZL)) && !(down & (Drop | Build))) {
      if (c.nintendo && !(up & (Drop | Build))) landing = t;
      else slam(t);
    }
    if (field.landing >= 0) {
      tail = t;
      returnSpeed = field.landing;
    }
    width = unit(std::max(field.spread, c.tilt) * mix);
    float space = std::max(width, unit(float(1 - (t - tail) / .47)) * (1 - returnSpeed) * mix);
    float tilt = 0, turn = 0;
    if (motion && (down & Motion)) {
      flags |= Armed;
      if (t - pose.sample < .14) {
        if (!posed) {
          pitch = pose.pitch;
          roll = pose.roll;
          yaw = pose.yaw;
          posed = true;
        }
        tilt = axis((pose.pitch - pitch) / .61f);
        float steer = pose.roll - roll, twist = pose.yaw - yaw;
        turn = axis(std::abs(twist) > std::abs(steer) ? twist / .69f : steer / .59f);
        float travel = std::max(std::abs(tilt), std::abs(turn));
        if (travel > .45f) {
          away = true;
          lastAway = t;
        }
        if (away && travel < .09f) {
          if (t - lastAway < .18) slam(t);
          away = false;
        }
        if (travel > .02f) {
          flags |= Moving;
          tilted = true;
        }
      } else
        posed = away = false;
    } else
      posed = away = false;
    float x = axis(c.lx), y = axis(c.ly);
    if (std::abs(c.drag) > .04f) y = c.drag;
    float rx = axis(c.rx), ry = axis(c.ry);
    if (std::abs(turn) > .03f) rx = turn;
    // A vertical flick throws a moving notch across the song. Do not
    // restart it on every pointer sample or change the right stick's grid.
    bool vertical = std::abs(touch) > .04f;
    int direction = touch > 0 ? 1 : -1;
    if (vertical && (!swipeHeld || swipeDir != direction)) {
      swipeDir = direction;
      swipeAt = t;
      voiceHits |= direction > 0 ? RiseVoice : RewindVoice;
      hit(t, direction > 0 ? 1 : 0, 1, .09);
    }
    swipeHeld = vertical;
    if (std::abs(c.drag) > .04f) swipeAt = -10;
    float flight = float((t - swipeAt) / (swipeDir > 0 ? .44 : .32));
    if (flight < 1) flags |= Touch | (swipeDir > 0 ? SwipeUp : 0);
    float notch = swipeDir > 0 ? flight : 1 - flight;
    bool stick = std::abs(rx) > .01f || std::abs(ry) > .01f;
    bool flashing = (down & Flip) || t - flip < beat;
    bool radioOn = (down & Radio) || t - radio < beat;
    bool cut = chord || (down & Cut) || t - cutAt < .075;
    bool buildUp = (down & Build) || t - build < .075;
    bool falling = (down & Drop) || t - drop < .075;
    // Three progressively shorter bass dips, with a tactile rebound as
    // the low end returns. Keep vocals and hats out of the gate.
    float age = float((t - bounceAt) / beat);
    float dip = 0;
    if (age < 1.25f) {
      flags |= Bouncing;
      int index = age < .59f ? 0 : age < .99f ? 1 : 2;
      float local = index == 0   ? age / .59f
                    : index == 1 ? (age - .59f) / .40f
                                 : (age - .99f) / .26f;
      dip = (1 - unit((local - .31f) / .27f)) * (1 - index * .15f);
      if (local >= .46f && rebound != index) {
        rebound = index;
        hit(t, index & 1, 1 - index * .12f, .062);
      }
    }
    float charge = buildUp ? unit(float((t - build) / (4 * beat))) : 0;
    float fall = falling ? unit(float((t - drop) / (1.5 * beat))) : 0;
    bool scooped = (down & Scoop) || t - scoop < beat;
    if (buildUp || falling) progress = std::lround(100 * (buildUp ? charge : fall));
    if (buildUp) flags |= Charging;
    if (falling) flags |= Falling;
    if (scooped) flags |= Scooped;
    if (t - landing < .26) flags |= Landing;
    if (t - clearAt < .26) flags |= Clear;
    if (bassLock) flags |= BassHeld;
    if (beatLock) flags |= BeatHeld;
    if (cut) flags |= Shut;
    int side = -1;
    int rate = 0;
    float strength = 1;
    if (beatLock) {
      rate = lockedRate;
      strength = lockedDepth;
    }
    if (stick) {
      rate = rx < -.55f ? 2 : rx < -.1f ? 3 : rx > .58f ? 8 : rx > .1f ? 6 : 4;
      strength = unit(.76f + (ry < 0 ? .64f : .24f) * ry);
    }
    if (!chord && ((down & (L | R)) || t - shoulder < beat * .5)) {
      side = (down & R) ? 1 : (down & L) ? 0 : gateKey == R ? 1 : 0;
      rate = side ? 4 : 2;
      strength = 1;
    }
    if (buildUp) {
      rate = charge < .25f ? 1 : charge < .5f ? 2 : charge < .75f ? 4 : 8;
      strength = .33f + .67f * charge;
    }
    // 20 ms output blocks need a closed and an open block per cut.
    if (rate && beat / rate < .059) rate = beat / 6 >= .059 ? 6 : 4;
    if (rate && !buildUp && (stick || side >= 0)) {
      lastRate = rate;
      lastDepth = strength;
      lastMove = t;
      if (beatLock) {
        lockedRate = rate;
        lockedDepth = strength;
      }
    }
    if (beatLock && (edge & BeatLock)) {
      lockedRate = rate;
      lockedDepth = strength;
    }
    gating = rate > 0;
    division = rate;
    depth = gating ? strength : 0;
    double cycle = phase * rate;
    int flashSide = flashing ? int(frac(phase * 2) >= .5) : -1;
    if (flashing && flashSide != lastFlash) hit(t, flashSide, .94f, .06);
    lastFlash = flashSide;
    bool closed = gating && frac(cycle) < .49;
    if (closed && !wasClosed) {
      int lane = side >= 0 ? side : (int(std::floor(cycle)) & 1);
      hit(t, lane, buildUp ? .26f + .74f * charge : .95f, std::min(.068, beat / rate * .55));
    }
    wasClosed = closed;
    if (falling && t - drop < .04) hit(t, 0, .72f, .05);
    unsigned tactile = c.nintendo ? edge & ~(ZL | ZR) : edge;
    if ((tactile & (ZL | ZR | Radio | Flip | BassLock | BeatLock | Scoop | Cut)) != 0)
      hit(t, (tactile & (ZL | BassLock | Scoop)) ? 0 : 1, .85f, .052);
    if (std::abs(c.drag) > .04f) {
      int hand = c.drag > 0 ? 1 : 0;
      if (hand != scratchSide || t - scratchAt > .08) {
        hit(t, hand, .55f + .45f * unit(std::abs(c.drag)), .05);
        scratchAt = t;
        scratchSide = hand;
      }
    } else
      scratchSide = -1;
    for (int i = 0; i < 2; i++)
      if (until[i] > t)
        c.accent[i] = std::max(c.accent[i], power[i] * unit(float((until[i] - t) / .028)));
    float bass =
        std::max({bassLock ? 1.f : 0.f, c.lt, tilt, dip, buildUp ? .23f + .77f * charge : 0.f});
    float treble = std::max(c.rt, -tilt);
    sweep = std::lround((tilt != 0 ? tilt : y) * 100);
    float pump = std::abs(x) * float(.5 + .5 * std::cos(6.2831853 * (phase + (x < 0 ? .5 : 0))));
    float blanket = std::max({closed ? strength : 0.f, cut ? 1.f : 0.f, pump});
    for (int i = 0; i < 5; i++) {
      float pos = i * .25f;
      float tone = std::max(bass * unit((.54f - pos) * 3.7f), treble * unit((pos - .4f) * 3.2f));
      // Opposite spectra. Radio keeps the middle, Scoop removes it.
      float middle = unit(1.65f - std::abs(pos - .5f) * 3.6f);
      if (radioOn) tone = std::max(tone, unit(std::abs(pos - .5f) * 3.6f));
      if (scooped) tone = std::max(tone, middle);
      if (falling) tone = std::max(tone, unit((pos + fall * .74f - .80f) * 4.5f));
      if (flight < 1) tone = std::max(tone, unit(1.55f - std::abs(pos - notch) * 4.2f));
      if (flashing)
        tone = std::max(tone, flashSide ? unit((.65f - pos) * 4) : unit((pos - .42f) * 4));
      float band = unit(std::abs(y) * 1.6f) * unit((std::abs(pos - (.5f + .48f * y)) - .05f) * 4);
      float loss = std::max({tone, band, blanket, space * unit(1.34f - pos * 1.95f)});
      cuts[i] = std::round(2200 * mix * unit(loss));
    }
  }
  int lastFlash = -1;
  double lastAway = -10;
};
