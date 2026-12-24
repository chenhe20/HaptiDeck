#pragma once
#include "../portable/Player.hpp"

// Transport-independent accents. A player's own effects take priority over
// these extra voices. Schedule the attacks on the same clock as the motors.
struct SessionJam {
  enum Sound {
    Clap,
    Triplet,
    Kick,
    Roll,
    Tom,
    OpenHat,
    Sub,
    Crash,
    Stop,
    Click,
    Up,
    Down,
    Pump,
    Back,
    Air,
    Fall,
    Count
  };
  struct Note {
    float age = 1, phase = 0, strength = 0;
  };
  Note notes[Count]{};
  struct Repeat {
    double due = -1, spacing = 0;
    int remaining = 0;
  };
  Repeat repeats[3]{};
  double now = 0, nextTouch = 0;
  int sticks[2]{};
  float pulse[2]{}, remaining[2]{};
  unsigned seed = 713;
  void hit(int side, float power, float duration = .056f) {
    pulse[side] = std::max(pulse[side], power);
    remaining[side] = duration;
  }
  void start(Sound id, float power = 1) { notes[id] = {0, 0, power}; }
  static int direction(float x, float y, int previous) {
    if (std::max(std::abs(x), std::abs(y)) < (previous ? .28f : .42f)) return 0;
    if (previous && std::abs(std::abs(x) - std::abs(y)) < .10f &&
        (previous == 1   ? y > 0
         : previous == 2 ? y < 0
         : previous == 3 ? x > 0
                         : x < 0))
      return previous;
    return std::abs(x) > std::abs(y) ? (x > 0 ? 3 : 4) : (y > 0 ? 1 : 2);
  }
  void prepare(undertone::Controls &c, unsigned edges, bool standalone, bool nintendo, int bpm,
               float dt) {
    if (!standalone)
      for (auto &n : notes) n = {};
    if (standalone) {
      if (edges & 1) start(Clap);
      if (nintendo && (edges & 1024)) start(Tom);
      if (nintendo && (edges & 2048)) start(OpenHat);
      if (edges & 16384) start(Sub);
      if (edges & 65536) start(Crash);
      if (edges & 131072) start(Stop);
      if (edges & 262144) start(Click);
    }
    // A tap completes a fill. Holding a shoulder extends it at the latched tempo.
    constexpr unsigned keys[] = {8, 256, 512};
    constexpr int strikes[] = {3, 2, 4};
    constexpr int divisions[] = {10, 30, 15};
    constexpr Sound sounds[] = {Triplet, Kick, Roll};
    for (int i = 0; i < 3; i++) {
      auto &r = repeats[i];
      if (edges & keys[i]) r = {now, double(divisions[i]) / std::clamp(bpm, 75, 200), strikes[i]};
      if (r.due < 0 || now < r.due) continue;
      if (r.remaining <= 0 && !(c.held & keys[i])) {
        r = {};
        continue;
      }
      if (standalone) start(sounds[i], r.remaining == strikes[i] ? 1.f : .8f);
      if (i) hit(i - 1, i == 1 ? 1.f : .93f, i == 1 ? .075f : .045f);
      r.due += r.spacing;
      if (r.remaining > 0) --r.remaining;
    }
    for (int i = 0; i < 2; i++) {
      float x = i ? c.rx : c.lx, y = i ? c.ry : c.ly;
      int d = direction(x, y, sticks[i]);
      if (d && d != sticks[i]) {
        hit(i, 1, .066f);
        if (standalone && (!i || d <= 2))
          start(Sound((i ? Air : Up) + d - 1), .55f + .45f * std::max(std::abs(x), std::abs(y)));
      }
      sticks[i] = d;
    }
    if (std::abs(c.drag) > .10f && now >= nextTouch) {
      hit(c.drag > 0, .9f, .04f);
      nextTouch = now + .09;
    }
    if (!nintendo && (edges & 1024)) hit(0, 1);
    if (!nintendo && (edges & 2048)) hit(1, 1);
    for (int i = 0; i < 2; i++) {
      c.accent[i] = pulse[i] * std::min(1.f, remaining[i] / .034f);
      remaining[i] = std::max(0.f, remaining[i] - dt);
      if (!remaining[i]) pulse[i] = 0;
    }
    now += dt;
  }
  void render(float *out, int frames, float rate, float volume) {
    // Start/end frequencies, tail length, noise and stereo pan for each hit.
    struct Shape {
      float hz, end, seconds, noise, pan;
    };
    static constexpr Shape shapes[Count] = {
        {415, 240, .16f, .82f, 0},      {740, 360, .068f, .42f, .15f},
        {164, 48, .19f, .018f, -.27f},  {280, 166, .093f, .56f, .28f},
        {226, 93, .26f, .06f, -.32f},   {6900, 4100, .23f, .93f, .36f},
        {112, 41, .38f, .01f, 0},       {3310, 1930, .43f, .91f, .22f},
        {580, 33, .29f, .08f, 0},       {1280, 760, .06f, .16f, -.24f},
        {117, 698, .37f, .035f, -.18f}, {394, 61, .4f, .04f, -.18f},
        {86, 146, .30f, .07f, -.38f},   {646, 185, .24f, .24f, -.38f},
        {380, 2350, .32f, .63f, .34f},  {318, 89, .31f, .30f, .34f}};
    constexpr float tau = 6.283185307f;
    for (int k = 0; k < Count; k++) {
      auto &n = notes[k];
      const auto &s = shapes[k];
      for (int i = 0; i < frames && n.age < s.seconds; i++) {
        float t = n.age / s.seconds;
        float u = (k == Kick || k == Tom) ? 1 - std::exp(-14 * t) : t;
        float hz = s.hz + (s.end - s.hz) * u;
        n.phase += tau * hz / rate;
        if (n.phase >= tau) n.phase -= tau;
        seed = 1664525 * seed + 1013904223;
        float noise = float(int32_t(seed)) / 2147483648.f;
        float tone =
            std::sin(n.phase) + .34f * std::sin(2 * n.phase) + .16f * std::sin(3 * n.phase);
        float env = std::min(1.f, n.age * 650) * (1 - t) * (1 - t);
        if (k == Pump || k == Clap) env *= .62f + .38f * std::cos(tau * (k == Clap ? 9 : 3) * t);
        float sample = .47f * volume * n.strength * env * ((1 - s.noise) * tone + s.noise * noise);
        out[2 * i] += sample * (1 - s.pan);
        out[2 * i + 1] += sample * (1 + s.pan);
        n.age += 1 / rate;
      }
    }
  }
};
