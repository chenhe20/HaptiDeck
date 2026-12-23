package studio.undertone;

import android.content.*;
import android.media.audiofx.*;
import android.os.*;
import java.util.*;
import static android.media.audiofx.AudioEffect.*;

// Only attach to sessions explicitly opened by a music player. No global EQ,
// process inspection, package-specific adapters or player transport commands.
final class MusicEffects extends BroadcastReceiver implements AutoCloseable {
  private final Context context;
  private final Set<String> allowed;
  private final Map<Integer,String> sessions = new LinkedHashMap<>();
  private final HandlerThread thread = new HandlerThread("HaptiDeck music effects");
  private final Handler worker;
  private FilterGesture gesture = new FilterGesture();
  private final float[] controls = new float[6];
  private int pressed, taps, attached;
  private long updated;
  private float amount, drag, spread, speed, tilt;
  private int tempo;
  private float[] frequencies;
  private Virtualizer space;
  private short originalWidth, currentWidth;
  private boolean attempted, widening;
  private long retryAfter;
  private Equalizer eq;
  private short[] initial, gains, target;
  private short preset = -1;
  private int minimum;
  private boolean enabled;
  private volatile boolean closed;
  volatile int session;
  volatile boolean ready;

  MusicEffects(Context c, Set<String> scope) {
    context = c;
    allowed = scope;
    thread.start();
    worker = new Handler(thread.getLooper());
    IntentFilter f = new IntentFilter(ACTION_OPEN_AUDIO_EFFECT_CONTROL_SESSION);
    f.addAction(ACTION_CLOSE_AUDIO_EFFECT_CONTROL_SESSION);
    if (Build.VERSION.SDK_INT >= 33) c.registerReceiver(this, f, Context.RECEIVER_EXPORTED);
    else c.registerReceiver(this, f);
    worker.post(pump);
  }

  @Override public void onReceive(Context c, Intent i) {
    int id = i.getIntExtra(EXTRA_AUDIO_SESSION, 0);
    String pkg = i.getStringExtra(EXTRA_PACKAGE_NAME);
    if (id <= 0 || pkg == null || pkg.isEmpty() || pkg.equals(context.getPackageName())
        || (!allowed.isEmpty() && !allowed.contains(pkg))) return;
    if (Build.VERSION.SDK_INT >= 34 && getSentFromPackage() != null &&
        !pkg.equals(getSentFromPackage())) return;
    if (ACTION_OPEN_AUDIO_EFFECT_CONTROL_SESSION.equals(i.getAction())) {
      if (i.getIntExtra(EXTRA_CONTENT_TYPE, CONTENT_TYPE_MUSIC) != CONTENT_TYPE_MUSIC) return;
      sessions.remove(id);
      if (sessions.size() >= 8) sessions.remove(sessions.keySet().iterator().next());
      sessions.put(id,pkg);
    } else if (ACTION_CLOSE_AUDIO_EFFECT_CONTROL_SESSION.equals(i.getAction())) {
      sessions.remove(id,pkg);
    } else return;
    int latest = 0;
    for (int key : sessions.keySet()) latest = key;
    session = latest;
    if (BuildConfig.DEBUG) android.util.Log.d("HaptiDeckFX", latest > 0 ?
        "music session open" : "music session closed");
  }

  synchronized void controls(float[] stats, long time, float volume, float scratch) {
    drag = scratch;
    spread = stats[12];
    speed = stats[13];
    tilt = stats[17];
    tempo = (int)stats[18];
    updated = time;
    amount = volume;
    pressed = (int)stats[14];
    taps |= (int)stats[7] & 0x7ffff;
    System.arraycopy(stats,8,controls,0,4);
    controls[4] = stats[15];
    controls[5] = stats[16];
  }

  private void attach(int id) {
    eq = new Equalizer(-1,id);
    if (!eq.hasControl() || eq.getEnabled()) return;
    int n = eq.getNumberOfBands();
    if (n < 2 || n > 64) return;
    initial = new short[n];
    minimum = eq.getBandLevelRange()[0];
    for (short i=0; i<n; i++) initial[i] = eq.getBandLevel(i);
    frequencies = new float[n];
    double low = Math.max(1,eq.getCenterFreq((short)0));
    double span = Math.log(eq.getCenterFreq((short)(n-1))/low);
    for (short i=0; i<n; i++)
      frequencies[i] = span > 0 ? (float)(Math.log(Math.max(1,eq.getCenterFreq(i))/low)/span)
                               : (float)i/(n-1);
    gains = initial.clone();
    target = new short[n];
    try {
      preset = eq.getCurrentPreset();
      if (preset >= eq.getNumberOfPresets()) preset = -1;
    }
    catch (RuntimeException customOnly) { preset = -1; }
    ready = true;
    android.util.Log.i("HaptiDeckFX","player filter available bands=" + n);
  }
  // Optional per-session spatializer. Leave an existing effect and the system
  // output route alone. Speaker routes may ignore virtualization entirely.
  @SuppressWarnings("deprecation")
  private void widen(float width) {
    try {
      if (!attempted && width > .02f) {
        attempted = true;
        space = new Virtualizer(-1,attached);
        if (!space.hasControl() || space.getEnabled() || !space.getStrengthSupported()) {
          releaseSpace();
          return;
        }
        currentWidth = originalWidth = space.getRoundedStrength();
      }
      if (space == null) return;
      if (!space.hasControl()) { releaseSpace(); return; }
      boolean on = width > .02f;
      short target = on ? (short)Math.round(width*1000) : originalWidth;
      if (target != currentWidth) {
        space.setStrength(target);
        currentWidth = target;
      }
      if (on != widening) {
        if (space.setEnabled(on) != SUCCESS) { releaseSpace(); return; }
        widening = on;
        if (BuildConfig.DEBUG) android.util.Log.d("HaptiDeckFX",
            on ? "space mode=" + space.getVirtualizationMode() : "space restored");
      }
    } catch (RuntimeException | LinkageError unavailable) { releaseSpace(); }
  }
  private void releaseSpace() {
    if (space != null) {
      try {
        if (space.hasControl()) {
          if (widening) space.setEnabled(false);
          if (currentWidth != originalWidth) space.setStrength(originalWidth);
        }
      } catch (RuntimeException ignored) {}
      space.release();
      space = null;
    }
    widening = false;
    currentWidth = originalWidth = 0;
  }
  private void setCurve(boolean active) {
    if (!ready) return;
    if (!eq.hasControl() || (!enabled && eq.getEnabled())) throw new IllegalStateException();
    boolean changed = active && gesture.gating;
    for (int i=0; i<initial.length; i++) {
      // The EQ was disabled. Even a factory preset can have positive gains.
      target[i] = (short)Math.max(minimum, active ? -gesture.reduction(frequencies[i]) : 0);
      changed |= target[i] != 0;
    }
    boolean transition = changed != enabled;
    if (!changed && enabled) {
      if (eq.setEnabled(false) != SUCCESS) throw new IllegalStateException();
      enabled = false;
    }
    if (!changed && preset >= 0 && !Arrays.equals(initial,gains)) {
      eq.usePreset(preset);
      for (short i=0; i<initial.length; i++) gains[i] = eq.getBandLevel(i);
    }
    short[] next = changed ? target : initial;
    for (short i=0; i<initial.length; i++) {
      if (next[i] != gains[i]) {
        eq.setBandLevel(i,next[i]);
        gains[i] = next[i];
      }
    }
    if (changed && !enabled) {
      if (eq.setEnabled(true) != SUCCESS) throw new IllegalStateException();
      enabled = true;
    }
    if (transition && BuildConfig.DEBUG) android.util.Log.d("HaptiDeckFX", changed ?
        "player filter active" : "player filter restored");
  }
  private void detach() {
    releaseSpace();
    attempted = false;
    gesture = new FilterGesture();
    if (eq != null) {
      try { setCurve(false); } catch (RuntimeException ignored) {
        try { if (enabled && eq.hasControl()) eq.setEnabled(false); }
        catch (RuntimeException lost) {}
      }
      eq.release();
    }
    ready = enabled = false;
    eq = null;
  }
  private final Runnable pump = new Runnable() {
    public void run() {
      if (closed) return;
      try {
        long now = SystemClock.elapsedRealtime();
        int id = session;
        boolean active;
        synchronized (MusicEffects.this) {
          active = now-updated < 150 && amount > 0;
          if (!active || id == 0) taps = 0;
        }
        if (!active) id = 0;
        if (attached != id || (id != 0 && !ready && now >= retryAfter)) {
          detach();
          attached = id;
          retryAfter = now+3000;
          if (id != 0) attach(id);
        }
        if (ready) {
          synchronized (MusicEffects.this) {
            gesture.lean = tilt;
            gesture.bpm = tempo;
            gesture.update(now,pressed,taps,controls[0],controls[1],
                controls[2],controls[3],controls[4],controls[5],amount,drag,spread,speed);
            taps = 0;
          }
          setCurve(active);
          widen(gesture.width);
        } else {
          synchronized (MusicEffects.this) { taps = 0; }
        }
      } catch (RuntimeException | LinkageError unavailable) {
        detach();
      }
      if (!closed) worker.postDelayed(this, ready ? 20 : 100);
    }
  };
  public void close() {
    closed = true;
    context.unregisterReceiver(this);
    worker.removeCallbacks(pump);
    worker.post(() -> { detach(); thread.quitSafely(); });
  }
}
