package studio.undertone;

// No Android dependencies so routing and USB framing can be tested on the JVM.
final class Nintendo {
    static final int PRO = 0x2009, LEFT = 0x2006, RIGHT = 0x2007;
    // ScanRecord removes the two-byte company ID.
    static int bleLane(byte[] bytes) {
        if (bytes == null || bytes.length < 7 || bytes[3] != 0x7e || bytes[4] != 5 || bytes[6] != 0x20)
            return -1;
        switch (bytes[5]) {
            case 0x67: return 0;
            case 0x66: return 1;
            case 0x69: return 2;
            default: return -1;
        }
    }
    // Nintendo manufacturer payload: bytes 10–15 identify the previous host
    // on wake. Only an unaddressed advertisement invites a new connection.
    static boolean pairing(byte[] bytes) {
        if (bytes == null || bytes.length < 16) return false;
        for (int i=10; i<16; i++) if (bytes[i]!=0) return false;
        return true;
    }
    static int kind(int vendor, int product) {
        if (vendor != 0x057e)
            return 0;
        return product == PRO || product == LEFT || product == RIGHT ? product : 0;
    }
    static String label(int kind) {
        if (kind == PRO)
            return "Switch Pro";
        if (kind == LEFT)
            return "Joy-Con L";
        if (kind == RIGHT)
            return "Joy-Con R";
        return "";
    }
    static int amplitude(int left, int right, boolean paired, boolean second) {
        return paired ? (second ? right : left) : Math.max(left, right);
    }
    static float[] axes(int kind, float[] old, float lx, float ly, float rx, float ry, float zl, float zr) {
        if (kind == LEFT)
            return new float[] {lx, ly, old[2], old[3], zl, old[5]};
        if (kind == RIGHT) {
            // Some Android drivers expose a single right Joy-Con as a left stick.
            if (rx == 0 && ry == 0) {
                rx = lx;
                ry = ly;
            }
            return new float[] {old[0], old[1], rx, ry, old[4], zr};
        }
        return new float[] {lx, ly, rx, ry, zl, zr};
    }
    static byte[] neutral(int seq) {
        byte[] data = new byte[64];
        data[0] = 0x10;
        data[1] = (byte) (seq & 15);
        data[3] = data[7] = 1;
        data[4] = data[5] = data[8] = data[9] = 64;
        return data;
    }
    static byte[] enable() {
        byte[] data = neutral(0);
        data[0] = 1;
        data[10] = 0x48;
        data[11] = 1;
        return data;
    }
    static byte[] usb(int op) {
        byte[] data = new byte[64];
        data[0] = (byte) 0x80;
        data[1] = (byte) op;
        return data;
    }
}
