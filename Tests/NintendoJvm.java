package studio.undertone;
import java.util.Arrays;

public class NintendoJvm {
    public static void main(String[] args) {
        for (int pid:new int[]{0x2006,0x2007,0x2009}) {
            assert Nintendo.kind(0x057e,pid)==pid;
            assert Nintendo.kind(0x054c,pid)==0;
        }
        assert Nintendo.kind(0x057e,0x2069)==0;
        byte[] ad={0,0,0,126,5,103,32};
        assert Nintendo.bleLane(ad)==0;
        assert !Nintendo.pairing(ad) && !Nintendo.pairing(null);
        byte[] pairing = Arrays.copyOf(ad, 17);
        assert Nintendo.pairing(pairing);
        for(int i=10; i<16; ++i){
            pairing[i]=1;
            assert !Nintendo.pairing(pairing);
            pairing[i]=0;
        }
        ad[5]=102; assert Nintendo.bleLane(ad)==1;
        ad[5]=105; assert Nintendo.bleLane(ad)==2;
        ad[3]=0; assert Nintendo.bleLane(ad)==-1;
        assert Nintendo.bleLane(null)==-1 && Nintendo.bleLane(new byte[3])==-1;
        assert Nintendo.amplitude(29,192,false,false)==192;
        assert Nintendo.amplitude(29,192,true,false)==29;
        assert Nintendo.amplitude(29,192,true,true)==192;
        float[] a=Nintendo.axes(Nintendo.LEFT,new float[6],.75f,.67f,0,0,1,0);
        float[] b=Nintendo.axes(Nintendo.RIGHT,a,-.62f,.95f,0,0,0,1);
        assert Arrays.equals(b,new float[]{.75f,.67f,-.62f,.95f,1,1});
        FilterGesture filter = new FilterGesture(), published = new FilterGesture();
        float[] stats = new float[30];
        for(int k=0;k<5;k++) stats[19+k]=500*k;
        stats[24]=.58f; stats[26]=4;
        filter.read(stats);
        published.copy(filter);
        assert published.width==.58f && published.gating;
        for(int bands:new int[]{2,5,9,16,64}) for(int i=0;i<bands;i++){
            float f=i/(bands-1.f);
            assert published.reduction(f)==Math.round(f*2000);
        }
        Arrays.fill(stats,0);
        filter.read(stats);
        assert !filter.gating && filter.width==0 && filter.reduction(1)==0;
        assert published.reduction(1)==2000 && published.gating;
        published.copy(filter);
        assert published.reduction(1)==0 && !published.gating;
        BeatEnvelope meter = new BeatEnvelope();
        for (int j=0; j<150; j++) meter.update(20*j,20,.7f);
        assert meter.levels[1]<.01;
        meter.update(3000,23,.7f);
        assert meter.levels[1]>.6f && meter.levels[2]>.3f;
        float hit=meter.levels[1];
        meter.update(3020,20,.7f);
        assert meter.levels[1]>.85f*hit;
        meter.update(3040,20,.7f);
        meter.update(3060,20,.7f);
        assert meter.levels[1]<.09f*hit;
        meter.reset();
        assert meter.levels[0]==0 && meter.levels[1]==0;
        PadPreview monitor = new PadPreview();
        int[] sticks = new int[4];
        monitor.accept(0, 256, a);
        monitor.accept(1, 4, b);
        monitor.accept(0, 0, new float[4]);
        assert monitor.poll(sticks) == 260;
        assert Arrays.equals(sticks, new int[]{750,670,-620,950});
        monitor.accept(1, 4, b);
        assert monitor.poll(sticks) == 0 && sticks[0] == 0;
        monitor.clear(1);
        assert monitor.poll(sticks) == 0 && sticks[3] == 0;
        monitor.accept(2, 2, b);
        monitor.accept(2, 0, new float[4]);
        assert monitor.poll(sticks) == 2 && sticks[3] == 950;
        assert monitor.poll(sticks) == 0 && sticks[3] == 0;
        byte[] enable=Nintendo.enable();
        assert enable.length==64 && enable[0]==1 && enable[10]==0x48 && enable[11]==1;
        byte[] stop=Nintendo.neutral(0x23);
        assert Arrays.equals(Arrays.copyOf(stop,10),new byte[]{16,3,0,1,64,64,0,1,64,64});
        assert Nintendo.usb(2)[0]==(byte)128;
        System.out.println("Switch Pro and Joy-Con ID, axis, route, USB and neutral checks passed");
    }
}
