package studio.undertone;
import android.app.Instrumentation;
import android.os.Bundle;
import android.view.KeyEvent;
import java.util.Arrays;

// Instrument an installed debug build. Frames run through the same JNI path
// as AudioService. No Bluetooth, audio capture or physical outputs are opened.
public final class DeckReplay extends Instrumentation {
  public void onCreate(Bundle b) {
    super.onCreate(b);
    start();
  }
  final float[] stats = new float[30], axes = new float[6];
  final byte[] report = new byte[126], motor = new byte[126];
  final short[] pcm = new short[1920];
  final int[] cfg = AudioService.profile.clone();
  final String[] names = {"DualSense", "Pro2", "Joy2", "Pro", "Joy"};
  final Bundle result = new Bundle();
  int pad, frames, previous;
  int connectedSides = 3;
  final byte[] packet = new byte[48], grip = new byte[10];
  long ptr;
  float pitch, roll, drag, swipe;
  static final int L = 256, R = 512, BUILD = 8192, L3 = 16384, R3 = 32768, HOME = 65536,
                   RESET = 131072, CUT = 262144;
  void check(boolean b, String name) {
    if (!b)
      throw new AssertionError(names[pad] + " " + name + " " + Arrays.toString(stats));
  }
  boolean flag(int f) {
    return ((int) stats[25] & f) != 0;
  }
  // Android input events for Sony and first-generation Switch controllers.
  // Second-generation controllers supply one 63-byte BLE record per lane.
  void send(int keys) {
    int mask = pad == 1 ? 4 : pad == 2 ? 3 : -1;
    Arrays.fill(report, (byte) 0);
    Arrays.fill(pcm, (short) 0);
    int count = 0;
    for (int side = 0; mask > 0 && side < 3; side++)
      if ((mask & (1 << side)) != 0) {
        int j = count;
        report[j] = (byte) side;
        if (side != 0)
          report[j + 5] = (byte) ((keys & 1) | ((keys & 2) << 1) | ((keys & 4) << 1)
              | ((keys & 8) >> 2) | ((keys & R) >> 3) | ((keys & 2048) >> 4));
        if (side != 1)
          report[j + 7] = (byte) (((keys & L) >> 2) | ((keys & 1024) >> 3) | ((keys & 16) >> 3)
              | ((keys & 32) >> 3) | ((keys & 64) >> 6) | ((keys & 128) >> 4));
        report[j + 6] = (byte) ((((keys >> 12) & 0x73) | ((keys & L3) >> 11) | ((keys & R3) >> 13))
            & (side == 1        ? 0x56
                    : side == 0 ? 0x29
                                : 0x7f));
        report[j + 43] = (byte) frames;
        if (side != 0) {
          report[j + 52] = (byte) (pitch * 16);
          report[j + 50] = (byte) (roll * 16);
        }
        report[j + 54] = 16;
        count += 63;
      }
    int taps = mask > 0 ? 0 : keys & ~previous;
    previous = keys;
    AudioService.process(ptr, pcm, 960, false, .54f, taps, mask > 0 ? 0 : keys, axes, true, true,
        stats, packet, grip, mask, report, count, motor, 10000 + 20L * ++frames,
        new float[] {-1, 1, -1, 1, -1, 1, -10, -10, roll, pitch, roll, 0, swipe}, pad, cfg, null,
        drag, true, true, connectedSides);
  }
  void repeat(int n, int k) {
    for (int i = 0; i < n; i++) send(k);
  }
  void idle() {
    repeat(50, 0);
    for (int j = 19; j <= 26; j++) check(stats[j] == 0, "stuck " + j);
  }
  // Compare only the five EQ bands and PCM. Flags or a label change alone
  // cannot distinguish two buttons. Reset is intentionally silent at rest.
  void buttons() {
    int n = pad < 3 ? 19 : 18;
    java.util.HashSet<Integer> signatures = new java.util.HashSet<>();
    for (int key = 0; key < n; key++) {
      previous = 0;
      ptr = AudioService.create(48000);
      try {
        int hash = 0;
        boolean motion = false, sound = false;
        for (int i = 0; i < 60; i++) {
          send(i < 5 ? 1 << key : 0);
          motion |= stats[2] > 0 || stats[3] > 0;
          for (int j = 19; j <= 23; j++) {
            sound |= stats[j] > 0;
            hash = 31 * hash + Float.floatToIntBits(stats[j]);
          }
          for (short sample : pcm) {
            hash = 31 * hash + sample;
            sound |= sample != 0;
          }
          if (key == 17)
            check(i >= 5 || flag(1024), "reset missed");
        }
        check(motion, "no pulse " + key);
        check(sound || key == 17, "silent " + key);
        signatures.add(hash);
      } finally {
        AudioService.destroy(ptr);
      }
    }
    result.putInt("different_" + names[pad], signatures.size());
    check(signatures.size() == n, "repeated output");
  }
  boolean audible() {
    for (short x : pcm)
      if (Math.abs(x) > 100)
        return true;
    return false;
  }
  void shoulders() {
    ptr = AudioService.create(48000);
    try {
      previous = 0;
      repeat(6, 0);
      for (int i = 0; i < 2; i++) {
        int z = 1024 << i;
        send(z);
        check(stats[5+i] > .4 && stats[6-i] < .01, "Z side");
        if (pad >= 3) {
          check(grip[0] == 16 && (grip[5 + 4 * i] & 255) > 64, "HD impact");
          check(grip[5 + 4 * (1-i)] == 64, "HD other hand");
        } else {
          int lane = pad == 1 ? 85 + i * 16 : 1 + i * 42;
          check((motor[lane] & 0xf0) == 0x50, "BLE impact");
        }
        int gaps = 0, pulses = 0;
        for (int j = 0; j < 48; j++) {
          send(z);
          if (stats[5+i] < .01) gaps++;
          if (j > 4 && stats[5+i] > .07) pulses++;
        }
        check(gaps > 24 && pulses > 2, "Z hold");
        send(0);
        check(stats[5+i] > .27 && stats[6-i] < .01, "Z release");
        repeat(10, 0);
        check(stats[5] < .01 && stats[6] < .01, "Z stopped");
      }
      repeat(48, 3072);
      send(0);
      check(stats[5] > .50 && stats[6] > .50, "Z double release");
      if (pad >= 3) {
        repeat(12, 2048);
        connectedSides = 0;
        send(0);
        check(stats[6] < .01, "Z unplug");
      }
    } finally {
      connectedSides = 3;
      AudioService.destroy(ptr);
    }
  }
  void replay() {
    ptr = AudioService.create(48000);
    try {
      idle();
      repeat(100, BUILD);
      check(flag(8) && stats[27] == 100 && stats[19] > 1900, "build");
      send(0);
      check(flag(32) && stats[2] > 0 && stats[3] > 0 && stats[19] == 0, "drop");
      idle();
      send(L);
      check(stats[26] == 2, "L");
      send(R);
      check(stats[26] == 4, "R");
      send(L | R);
      check(flag(512) && stats[21] > 2000, "cut chord");
      idle();
      send(HOME);
      send(0);
      check(flag(2048) && stats[21] == 0 && audible(), "bell");
      idle();
      send(1);
      check(stats[19] > 1800 && stats[21] == 0 && stats[23] > 1800, "radio");
      idle();
      send(4096);
      check(stats[19] == 0 && stats[21] > 1800 && stats[23] == 0, "mid scoop");
      idle();
      for (int i = 0; i < 28; i++) {
        send(i == 0 ? 8 : 0);
        check(stats[23] == 0 && stats[26] == 0, "bass bounce cut the highs");
      }
      idle();
      repeat(16, HOME);
      pitch = .7f;
      repeat(8, HOME);
      check(flag(4) && stats[19] > 1500 && stats[23] == 0, "pitch");
      pitch = 0;
      repeat(6, HOME);
      check(flag(32), "snap");
      roll = .7f;
      repeat(9, HOME);
      check(stats[26] >= 6, "roll");
      roll = 0;
      idle();
      send(L3);
      send(0);
      check(flag(1), "bass lock");
      send(RESET);
      check(flag(1024), "reset");
      idle();
      send(R3);
      send(0);
      check(flag(2), "beat lock");
      repeat(2, L3 | R3);
      send(R3);
      idle();
      if (pad != 1) {
        repeat(15, L3);
        check(flag(256), "motion backup");
        send(0);
        check(!flag(2048 | 1), "false tap after hold");
        idle();
      }
      if (pad < 3) {
        send(CUT);
        check(flag(512) && stats[22] > 2000, "mute");
        idle();
      }
      if (pad == 0) {
        axes[4] = .25f;
        send(0);
        float half = stats[19];
        axes[4] = .8f;
        send(0);
        check(half > 0 && stats[19] > 2 * half, "L2 analog");
        axes[4] = 0;
        axes[5] = 1;
        send(0);
        check(stats[19] == 0 && stats[23] > 2000, "R2");
        axes[5] = 0;
        idle();
        drag = .95f;
        send(0);
        check(stats[29] > 90 && stats[3] > 0 && ((int) stats[7] & (1 << 21)) != 0, "scratch");
        drag = -.95f;
        send(0);
        check(stats[29] < -90 && stats[2] > 0, "reverse");
        drag = 0;
        swipe = -1;
        send(0);
        check(flag(4096) && stats[26] == 0 && stats[23] > 1800 && audible()
                && ((int) stats[7] & (1 << 22)) != 0,
            "down");
        swipe = 1;
        send(0);
        check(flag(8192) && stats[26] == 0 && stats[19] > 1800 && audible(), "up");
        swipe = 0;
        idle();
      }
      result.putString(names[pad], "PASS");
    } finally {
      AudioService.destroy(ptr);
    }
  }
  public void onStart() {
    try {
      cfg[12] = 65;
      cfg[5] = 0;
      int[] codes = {
          99, 96, 97, 100, 19, 22, 20, 21, 102, 103, 104, 105, 109, 108, 106, 107, 110, 188, 189};
      for (int i = 0; i < codes.length; i++)
        check(Main.buttonIndex(0, codes[i], 0) == i, "key " + i);
      check(
          Main.buttonIndex(0, KeyEvent.KEYCODE_MUTE, 0) == 18 && Main.buttonIndex(0, 0, 248) == 18,
          "mic");
      check(Main.buttonIndex(3, KeyEvent.KEYCODE_HOME, 0x13c) == 16, "Home");
      check(Main.buttonIndex(3, 110, 0x135) == 17 && Main.buttonIndex(4, 101, 0) == 17, "capture");
      for (pad = 0; pad < 5; pad++) {
        replay();
        buttons();
        if (pad != 0) shoulders();
      }
      result.putInt("frames", frames);
      finish(android.app.Activity.RESULT_OK, result);
    } catch (Throwable t) {
      result.putString("error", android.util.Log.getStackTraceString(t));
      finish(android.app.Activity.RESULT_CANCELED, result);
    }
  }
}
