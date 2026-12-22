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
        byte[] enable=Nintendo.enable();
        assert enable.length==64 && enable[0]==1 && enable[10]==0x48 && enable[11]==1;
        byte[] stop=Nintendo.neutral(0x23);
        assert Arrays.equals(Arrays.copyOf(stop,10),new byte[]{16,3,0,1,64,64,0,1,64,64});
        assert Nintendo.usb(2)[0]==(byte)128;
        System.out.println("Switch Pro and Joy-Con ID, axis, route, USB and neutral checks passed");
    }
}
