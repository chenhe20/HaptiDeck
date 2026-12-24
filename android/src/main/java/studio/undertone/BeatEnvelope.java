package studio.undertone;

// The device meter is a moving average. Follow relative changes and decay
// between onsets instead of holding both motors on sustained bass notes.
final class BeatEnvelope {
  private float baseline, impulse, peak;
  private long nextHit, lastHit;
  float density = .68f;
  final float[] levels = new float[5];

  void update(long now, float envelope, float bass) {
    float weight = envelope * (.33f + bass);
    float rise = Math.max(0, weight - baseline);
    baseline += .16f * (weight - baseline);
    peak = Math.max(peak * .98f, rise);
    float contrast = rise / Math.max(1, Math.max(peak, baseline * .12f));
    float motion = Math.max(0, Math.min(1, (contrast - .17f) * 1.75f));
    // One strong 40 ms attack for the motor to spin up. Fade to silence
    // by 80 ms, leaving space even under a continuous 808 bass line.
    impulse *= now - lastHit < 35 ? .90f : now - lastHit < 60 ? .46f : .16f;
    if (motion > .35f - .25f*density && now >= nextHit) {
      impulse = Math.max(impulse, motion);
      lastHit = now;
      nextHit = now + 168 - Math.round(100*density);
    }
    levels[0] = envelope / (envelope + 35) * (.55f + motion * .85f);
    levels[1] = impulse;
    levels[2] = impulse * bass;
  }
  void reset() {
    baseline = impulse = peak = 0;
    nextHit = lastHit = 0;
    java.util.Arrays.fill(levels,0);
  }
}
