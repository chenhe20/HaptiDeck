package studio.undertone;

// Independent of the audio clock. Latch a brief button or stick flick through
// release, but do not replay it into the next audio session.
final class PadPreview {
  private final int[] down = new int[3], pending = new int[3];
  private final int[] current = new int[4], latched = new int[4];

  synchronized void accept(int lane, int keys, float[] axes) {
    pending[lane] |= keys & ~down[lane];
    down[lane] = keys;
    for (int i = 0; i < 4; i += 2) {
      if (lane != 2 && lane != i / 2) continue;
      int x = (int)(axes[i] * 1000), y = (int)(axes[i+1] * 1000);
      current[i] = x;
      current[i+1] = y;
      if (Math.max(Math.abs(x), Math.abs(y)) > 420) {
        latched[i] = x;
        latched[i+1] = y;
      }
    }
  }
  synchronized void clear(int lane) {
    pending[lane] = down[lane] = 0;
    for (int i = 0; i < 4; i++)
      if (lane == 2 || lane == i / 2) latched[i] = current[i] = 0;
  }
  synchronized int heldMask() {
    return down[0] | down[1] | down[2];
  }
  synchronized int poll(int[] sticks) {
    int result = 0;
    for (int i = 0; i < 3; i++) {
      result |= pending[i];
      pending[i] = 0;
    }
    for (int i = 0; i < 4; i += 2) {
      int[] source = latched[i] != 0 || latched[i+1] != 0 ? latched : current;
      sticks[i] = source[i];
      sticks[i+1] = source[i+1];
      latched[i] = latched[i+1] = 0;
    }
    return result;
  }
}
