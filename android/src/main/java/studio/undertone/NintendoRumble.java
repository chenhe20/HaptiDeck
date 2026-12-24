package studio.undertone;

// First-generation Switch only. Shared by Android output and the JVM tests.
final class NintendoRumble {
    private NintendoRumble() {}

    static boolean matches(int selected, int kind) {
        return selected == 3 ? kind == Nintendo.PRO :
            selected == 4 && (kind == Nintendo.LEFT || kind == Nintendo.RIGHT);
    }

    // stats[2..3] are low/high compatibility motors. stats[5..6] are the actual
    // independent grip envelopes used by the HD encoder, including button hits.
    static int amplitude(float[] stats, int lane) {
        int grip = Math.round(255 * stats[5 + lane]);
        int compatibility = (int)stats[2 + lane];
        return Math.min(255, Math.max(0, Math.max(grip, compatibility)));
    }

    interface Port {
        boolean write(byte[] report);
        int read(byte[] report);
    }

    static boolean start(Port port) {
        byte[] reply = new byte[64];
        // The wired Pro must complete both handshakes. Older firmwares can
        // omit the baud-rate reply. USB 0x04 never requires a response.
        for (int op : new int[] {2, 3, 2, 4}) {
            if (!port.write(Nintendo.usb(op))) return false;
            if (op == 4) break;
            boolean accepted = false;
            for (int i = 0; i < 5; i++) {
                int n = port.read(reply);
                if (n >= 2 && (reply[0] & 255) == 0x81 && reply[1] == op) {
                    accepted = true;
                    break;
                }
            }
            if (!accepted && op == 2) return false;
        }
        if (!port.write(Nintendo.enable())) return false;
        // Button and IMU packets can interleave with subcommand replies.
        // A successful bulk write alone doesn't mean rumble is enabled.
        for (int i = 0; i < 16; i++) {
            int n = port.read(reply);
            if (n >= 15 && reply[0] == 0x21 && reply[14] == 0x48)
                return (reply[13] & 0x80) != 0;
        }
        return false;
    }
}
