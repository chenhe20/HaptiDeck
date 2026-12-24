package studio.undertone;

import java.util.Arrays;

// Run with -ea after compiling Nintendo.java and NintendoRumble.java.
public final class NintendoRumbleJvm {
    private static final class Pro implements NintendoRumble.Port {
        int step, reads, corruptAt, rejectedAt;
        boolean skipBaud, rejectEnable, noReply, shortReply, otherCommand;
        final int[] expected = {2, 3, 2, 4, 0x48};

        public boolean write(byte[] report) {
            assert step < expected.length;
            int command = expected[step++];
            assert Arrays.equals(report,
                command == 0x48 ? Nintendo.enable() : Nintendo.usb(command));
            reads = 0;
            return step != rejectedAt;
        }

        public int read(byte[] reply) {
            Arrays.fill(reply, (byte)0);
            int command = expected[step - 1];
            reads++;
            if (step == corruptAt || (command == 3 && skipBaud)) return -1;
            if (reads == 1) {
                reply[0] = 0x30; // unrelated input report
                return 64;
            }
            if (command != 0x48) {
                reply[0] = (byte)0x81;
                reply[1] = (byte)command;
                return 2;
            }
            if (noReply) return -1;
            reply[0] = 0x21;
            reply[13] = (byte)(rejectEnable ? 0x00 : 0x80);
            reply[14] = (byte)(otherCommand ? 0x40 : 0x48);
            return shortReply ? 14 : 15;
        }
    }

    public static void main(String[] args) {
        assert NintendoRumbleJvm.class.desiredAssertionStatus();
        for (int selected = 0; selected < 5; selected++) {
            assert NintendoRumble.matches(selected, Nintendo.PRO) == (selected == 3);
            assert NintendoRumble.matches(selected, Nintendo.LEFT) == (selected == 4);
            assert NintendoRumble.matches(selected, Nintendo.RIGHT) == (selected == 4);
            assert !NintendoRumble.matches(selected, 0);
            assert !NintendoRumble.matches(selected, 0x2069);
        }
        float[] stats = new float[30];
        assert NintendoRumble.amplitude(stats, 0) == 0;
        assert NintendoRumble.amplitude(stats, 1) == 0;
        stats[5] = .8f;
        stats[6] = .4f;
        int l = NintendoRumble.amplitude(stats, 0);
        int r = NintendoRumble.amplitude(stats, 1);
        assert l == 204 && r == 102;
        assert Nintendo.amplitude(l, r, true, false) == l;
        assert Nintendo.amplitude(l, r, true, true) == r;
        assert Nintendo.amplitude(l, r, false, false) == l;
        assert Nintendo.amplitude(r, l, false, false) == l;
        stats[3] = 216;
        assert NintendoRumble.amplitude(stats, 1) == 216;
        stats[5] = -1;
        stats[6] = 1.5f;
        assert NintendoRumble.amplitude(stats, 0) == 0;
        assert NintendoRumble.amplitude(stats, 1) == 255;

        Pro p = new Pro();
        assert NintendoRumble.start(p) && p.step == 5;
        p = new Pro(); p.skipBaud = true;
        assert NintendoRumble.start(p);
        for (int i = 1; i <= 5; i++) {
            p = new Pro(); p.rejectedAt = i;
            assert !NintendoRumble.start(p);
        }
        for (int i : new int[]{1, 3}) {
            p = new Pro(); p.corruptAt = i;
            assert !NintendoRumble.start(p);
        }
        p = new Pro(); p.rejectEnable = true;
        assert !NintendoRumble.start(p);
        p = new Pro(); p.shortReply = true;
        assert !NintendoRumble.start(p);
        p = new Pro(); p.otherCommand = true;
        assert !NintendoRumble.start(p);
        p = new Pro(); p.noReply = true;
        assert !NintendoRumble.start(p) && p.reads == 16;
        System.out.println("First-gen Nintendo motor selection, amplitude, USB startup + failure checks passed");
    }
}
