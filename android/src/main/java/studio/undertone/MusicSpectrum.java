package studio.undertone;

import android.media.AudioManager;
import android.media.audiofx.Visualizer;

// Fallback for playback without a PCM stream. Only magnitude envelopes leave
// this class. Never feed the output mix back into the remix or audio track.
final class MusicSpectrum implements AutoCloseable {
  private final AudioManager audio;
  private Visualizer visualizer;
  private byte[] bins, wave;
  private long retry, lastEnergy;
  private final BeatEnvelope beat = new BeatEnvelope();
  private boolean ownsEnable;
  boolean inCall;
  final float[] levels = beat.levels;

  MusicSpectrum(AudioManager audio) { this.audio = audio; }

  private final Visualizer.MeasurementPeakRms meter = new Visualizer.MeasurementPeakRms();
  private boolean measuring;
  private float meanLevel, lastBassHz;
  private int currentSession;
  boolean read(long now, int session, boolean allApps, float density) {
    beat.density = density;
    if (session != currentSession) {
      close();
      currentSession = session;
      retry = 0;
    }
    try {
      inCall = audio.getMode() != AudioManager.MODE_NORMAL;
      // A player may explicitly open a music-only effect session during a
      // call. Never use the device-wide output while communicating or scoped.
      if (session == 0 && (inCall || !allApps || !audio.isMusicActive())) {
        close();
        return false;
      }
      if (visualizer == null) {
        if (now < retry) return false;
        retry = now + 5000;
        visualizer = new Visualizer(session);
        ownsEnable = !visualizer.getEnabled();
        if (ownsEnable) {
          measuring = visualizer.setMeasurementMode(Visualizer.MEASUREMENT_MODE_PEAK_RMS)
              == Visualizer.SUCCESS;
          visualizer.setScalingMode(Visualizer.SCALING_MODE_NORMALIZED);
          visualizer.setCaptureSize(Visualizer.getCaptureSizeRange()[1]);
          if (visualizer.setEnabled(true) != Visualizer.SUCCESS)
            throw new IllegalStateException();
        }
        bins = new byte[visualizer.getCaptureSize()];
        wave = new byte[bins.length];
      }
      if (visualizer.getFft(bins) != Visualizer.SUCCESS)
        throw new IllegalStateException();
      float hz = visualizer.getSamplingRate() * .001f / bins.length;
      float bass = 0, energy = 0, air = 0, bassMoment = 0;
      for (int i = 1; i * 2 + 1 < bins.length && i * hz < 6000; i++) {
        int x = bins[2*i], y = bins[2*i+1];
        float power = x*x + y*y;
        if (i * hz <= 180) { bass += power; bassMoment += power*i*hz; }
        else if (i * hz > 2600) air += power;
        energy += power;
      }
      // Normalized bins remain usable at low output volume. Combine their
      // bass ratio with the system level meter and transient crest factor.
      if (visualizer.getWaveForm(wave) != Visualizer.SUCCESS)
        throw new IllegalStateException();
      float sum = 0, power = 0, peak = 0;
      for (byte sample : wave) {
        int v = (sample & 255) - 128;
        sum += v;
        peak = Math.max(peak,Math.abs(v));
        power += v*v;
      }
      float mean = sum / wave.length;
      float rms = (float)Math.sqrt(Math.max(0, power / wave.length - mean * mean));
      float share = (float)Math.sqrt(bass / Math.max(1, energy));
      float envelope = rms;
      if (measuring && visualizer.getMeasurementPeakRms(meter) == Visualizer.SUCCESS &&
          meter.mRms > -9500 && meter.mRms <= 0) {
        float level = (float)Math.pow(10, meter.mRms / 2000f);
        if (meanLevel == 0) meanLevel = level;
        meanLevel += .05f * (level - meanLevel);
        float ratio = Math.max(.1f,Math.min(3f,level/meanLevel));
        envelope = (float)(rms * .22 + Math.max(0,peak-rms) * .14) * ratio;
      }
      if (rms > .2f) lastEnergy = now;
      beat.update(now, envelope, share);
      levels[3] = Math.min(1, (float)Math.sqrt(air/Math.max(1,energy))*levels[0]);
      float hzNow = share>.3f && bass>0 ? bassMoment/bass : 0;
      levels[4] = lastBassHz>0 && hzNow>0 ? Math.max(-1,Math.min(1,(hzNow-lastBassHz)/55)) : 0;
      lastBassHz = hzNow;
      return lastEnergy != 0 && now - lastEnergy < 900;
    } catch (RuntimeException | LinkageError error) {
      close();
      retry = now + 5000;
      if (BuildConfig.DEBUG) android.util.Log.w("HaptiDeckFX",
          "spectrum unavailable scoped=" + (session != 0) + " " + error.getClass().getSimpleName());
      return false;
    }
  }
  @Override public void close() {
    if (visualizer != null) {
      try {
        if (ownsEnable) visualizer.setEnabled(false);
      } catch (RuntimeException ignored) {}
      visualizer.release();
      visualizer = null;
    }
    if (bins != null) retry = 0;
    bins = wave = null;
    lastEnergy = 0;
    measuring = false;
    meanLevel = lastBassHz = 0;
    beat.reset();
  }
}
