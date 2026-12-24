package studio.undertone;

// Map the deck's five log-spaced control points to the device's EQ bands.
// The audio thread publishes one complete frame; only the effect worker calls Android.
final class FilterGesture {
  private final float[] loss = new float[5];
  float width;
  boolean gating;
  void read(float[] stats) {
    System.arraycopy(stats,19,loss,0,5);
    width=stats[24];
    gating=stats[26]>0;
  }
  void copy(FilterGesture other) {
    System.arraycopy(other.loss,0,loss,0,5);
    width=other.width;
    gating=other.gating;
  }
  int reduction(float position) {
    float index=Math.min(1,Math.max(0,position))*4;
    int i=Math.min(3,(int)index);
    return Math.round(loss[i]+(loss[i+1]-loss[i])*(index-i));
  }
}
