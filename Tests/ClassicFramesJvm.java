package studio.undertone;

import static studio.undertone.ClassicFrames.*;
import java.util.Arrays;

public final class ClassicFramesJvm {
    public static void main(String[] args) {
        assert ClassicFramesJvm.class.desiredAssertionStatus();
        assert lane(0, 0x054c, 0x0ce6) == SONY && lane(0, 0x054c, 0x0df2) == SONY;
        assert lane(3, 0x057e, 0x2009) == PRO;
        assert lane(4, 0x057e, 0x2006) == LEFT && lane(4, 0x057e, 0x2007) == RIGHT;
        assert lane(3, 0x057e, 0x2007) == 0 && lane(4, 0x057e, 0x2009) == 0;
        assert lane(3, 0x057e, 0x2069) == 0 && lane(2, 0x057e, 0x2006) == 0;
        assert lane(0, 0x057e, 0x0ce6) == 0;
        assert hex(enable(16)).equals("010000014040000140404801" + "00".repeat(37));
        byte[] in = {16, 0, 17, 18, 19, 20, 33, 34, 35, 36};
        for (int i = 0; i < 32; i++) {
            byte[] pro = effect(PRO, PRO, in, RIGHT, i);
            assert needsRefresh(PRO, pro);
            assert !needsRefresh(PRO, rest(PRO, i));
            assert !needsRefresh(SONY, rest(SONY, i));
            for (int index : new int[] {5, 6, 13, 24}) {
                byte[] sony = rest(SONY, i);
                sony[index] = 0x21;
                assert needsRefresh(SONY, sony);
            }
            assert pro.length == 49 && pro[1] == (i & 15);
            assert hex(pro).substring(4).equals("1112131421222324" + "00".repeat(39));
            byte[] l = effect(LEFT, 3, in, RIGHT, i);
            byte[] r = effect(RIGHT, 3, in, LEFT, i);
            assert hex(l).substring(4,20).equals("1112131411121314");
            assert hex(r).substring(4,20).equals("2122232421222324");
            assert Arrays.equals(l, effect(RIGHT, RIGHT, in, LEFT, i));
            assert Arrays.equals(r, effect(LEFT, LEFT, in, RIGHT, i));
            assert hex(rest(PRO,i)).substring(4).equals("0001404000014040" + "00".repeat(39));
            assert Arrays.equals(rest(SONY,i), DualSenseBtReport.release(i));
        }
        assert in[1] == 0;
        System.out.println("Classic HID device allowlist, HD stereo, paired/solo, sequence and release passed");
    }
}
