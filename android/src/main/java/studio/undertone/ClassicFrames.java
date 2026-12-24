package studio.undertone;

import java.util.Arrays;

// Classic Bluetooth hosts take the full report, encoded as hex without the
// HID transaction header. USB padding is not part of a Switch Bluetooth report.
final class ClassicFrames {
    static final int LEFT = 1, RIGHT = 2, PRO = 4, SONY = 8;
    static int lane(int pad, int vendor, int product) {
        if (pad == 0 && vendor == 0x054c && (product == 0x0ce6 || product == 0x0df2))
            return SONY;
        int kind = Nintendo.kind(vendor, product);
        if (pad == 3 && kind == Nintendo.PRO) return PRO;
        if (pad == 4 && kind == Nintendo.LEFT) return LEFT;
        if (pad == 4 && kind == Nintendo.RIGHT) return RIGHT;
        return 0;
    }
    static byte[] enable(int seq) {
        byte[] out = Arrays.copyOf(Nintendo.enable(), 49);
        out[1] = (byte)(seq & 15);
        return out;
    }
    static byte[] rest(int lane, int seq) {
        return lane == SONY ? DualSenseBtReport.release(seq) : Arrays.copyOf(Nintendo.neutral(seq), 49);
    }
    // Only repeat sustained motor effects. Still send changes, including the
    // first neutral frame, without a continuous stream to idle controllers.
    private static final byte[] SILENT = Nintendo.neutral(0);
    static boolean needsRefresh(int lane, byte[] report) {
        if (lane == SONY)
            return report[5] != 0 || report[6] != 0 || report[13] != 5 || report[24] != 5;
        for (int i = 2; i < 10; i++) if (report[i] != SILENT[i]) return true;
        return false;
    }
    static byte[] effect(int lane, int mask, byte[] frame, int loudest, int seq) {
        if (lane == SONY) return DualSenseBtReport.encode(frame, seq);
        if (frame == null || frame.length != 10 || frame[0] != 0x10)
            throw new IllegalArgumentException("Invalid grip report");
        byte[] out = Arrays.copyOf(frame, 49);
        out[1] = (byte)(seq & 15);
        if (lane != PRO) {
            // Solo: fold to the stronger actuator. Paired: preserve each hand.
            boolean right = mask == (LEFT | RIGHT) ? lane == RIGHT : loudest == RIGHT;
            System.arraycopy(frame, right ? 6 : 2, out, 2, 4);
            System.arraycopy(out, 2, out, 6, 4);
        }
        return out;
    }
    private static final char[] HEX = "0123456789ABCDEF".toCharArray();
    static String hex(byte[] bytes) {
        char[] s = new char[2 * bytes.length];
        int i = 0;
        for (byte b : bytes) {
            s[i++] = HEX[(b & 255) >>> 4];
            s[i++] = HEX[b & 15];
        }
        return new String(s);
    }
}
