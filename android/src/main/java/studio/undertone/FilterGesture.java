package studio.undertone;

// A positive music session exposes frequency gains, not a seekable song buffer.
// Frequencies are normalized on a logarithmic scale. All levels are cuts in mB.
final class FilterGesture {
  private static final int GATES = 8 | 256 | 512;
  private long gateStart, gateUntil, diveStart, diveUntil, phoneUntil, rewindAt;
  private long accentUntil, returnStart, riseAt, stopAt;
  private int riseMs, stopMs;
  private int gateKey, accent, previous;
  private float focus, band, tilt, bass, air, brake, dip, depth, gate, lastReturn = -1;
  private float phone, notch, notchPosition, chop, blank;
  float width;
  boolean gating;

  int bpm = 140;
  float lean;
  private int interval = 429;
  private int period(int key) {
    int division = key == 8 ? 6 : key == 512 ? 4 : key == 256 ? 2 : 1;
    return Math.round(60000f/(Math.max(75,Math.min(200,bpm))*division));
  }
  private static float unit(float x) { return Math.max(0, Math.min(1,x)); }
  void update(long now, int down, int taps, float x, float y, float rx, float ry,
              float left, float right, float amount, float drag, float spread, float speed) {
    int edges = taps | (down & ~previous);
    previous = down;
    depth = unit(amount * 1.6f);
    int hit = edges & GATES;
    if (hit != 0) {
      gateStart = now;
      gateKey = Integer.lowestOneBit(hit);
      interval = period(gateKey);
      gateUntil = now + interval*(gateKey == 8 ? 3 : gateKey == 512 ? 2 : 1);
    }
    int key = now < gateUntil ? gateKey : Integer.lowestOneBit(down & GATES);
    // Latch tempo on the leading edge so a correction cannot split a cut.
    int period = key == gateKey ? interval : period(key);
    gating = key != 0;
    gate = gating && (now-gateStart)%period < period*.48f ? 1 : 0;
    if ((edges & 2) != 0) { diveStart = now; diveUntil = now+310; }
    if ((edges & 1) != 0) phoneUntil = now + period(0);
    if ((edges & 4096) != 0) rewindAt = now;
    if ((edges & 8192) != 0) { riseAt=now; riseMs=period(0); }
    if ((edges & 131072) != 0) { stopAt=now; stopMs=period(0); }
    // Drums are independent of the EQ. A fill must not cancel a filter.
    int other = edges & (4 | 16384 | 65536 | 262144);
    if (other != 0) { accent = other; accentUntil = now + 170; }
    if (now < accentUntil) down |= accent;
    phone = now<phoneUntil || (down&1)!=0 ? 1 : 0;
    float scan = y;
    if (rewindAt!=0 && now-rewindAt<320) scan = .95f-(now-rewindAt)*.006f;
    // Horizontal stick travel: a moving notch on the left, beat pumping on the right.
    notch = unit(-x);
    int beat = period(0);
    float phase = (float)(now%beat)/beat;
    chop = unit(x)*(.5f+.5f*(float)Math.cos(2*Math.PI*phase));
    notchPosition = .5f+.4f*(float)Math.sin(2*Math.PI*phase);
    blank = (down&262144)!=0 ? 1 : 0;
    if (Math.abs(drag) > .04f) scan = drag;
    focus = .5f + .46f * scan;
    band = unit(Math.abs(scan)*1.45f);
    tilt = ry;
    if (riseMs>0 && (now-riseAt<riseMs || (down & 8192)!=0))
      tilt = .12f+.88f*unit((float)(now-riseAt)/riseMs);
    if ((down & 65536) != 0) tilt = .96f;
    if ((down & 16384) != 0) tilt = -.96f;
    bass = unit(left);
    air = unit(right);
    brake = (down & 2) != 0 || now < diveUntil ? .18f+.82f*unit((now-diveStart)/270f) : 0;
    if (stopMs>0 && (now-stopAt<stopMs || (down & 131072)!=0))
      brake = .25f+.75f*unit((float)(now-stopAt)/stopMs);
    width = unit(Math.max(Math.max(spread,lean),(down & 4) != 0 ? .84f : 0)*depth);
    if (speed >= 0 && lastReturn < 0) returnStart = now;
    lastReturn = speed;
    // Pull the low end out while open. Quick returns expose the kick immediately.
    float tail = speed < 0 ? 0 : (1-speed)*unit(1-(now-returnStart)/470f);
    float repeat = Math.max(Math.abs(rx),-lean);
    int echoMs = period(512)*(rx>.12f ? 3 : 1);
    float pulse = .5f+.5f*(float)Math.cos(2*Math.PI*(now%echoMs)/echoMs);
    dip = Math.max(width,Math.max(tail,repeat*(.22f+.78f*pulse))*depth);
  }

  int reduction(float position) {
    float distance = tilt > 0 ? 1-position : position;
    float cut = unit((Math.abs(tilt)+distance-1)*2.65f);
    float window = band*unit((Math.abs(position-focus)-.08f)*2.4f);
    float shelf = Math.max(bass*unit((position-.1f)*2),air*unit((.9f-position)*2));
    float dive = brake*(.62f+.38f*position);
    float change = Math.max(Math.max(window,cut),Math.max(.68f*shelf,dive));
    float space = dip*unit(1.12f-position*1.8f);
    float radio = phone*unit((Math.abs(position-.52f)-.12f)*5);
    float hollow = notch*unit(1-Math.abs(position-notchPosition)*3.4f);
    float rhythm = Math.max(Math.max(gate,blank),.66f*chop);
    change = Math.max(change,Math.max(radio,hollow));
    return Math.round(Math.max(2200*rhythm*depth,Math.max(1650*change*depth,1250*space)));
  }
}
