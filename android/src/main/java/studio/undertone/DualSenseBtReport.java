package studio.undertone;

import java.util.Arrays;
import java.util.zip.CRC32;

/** Classic Bluetooth effects report, matching Packet.control in Sources/Output.swift. */
final class DualSenseBtReport {
    static final int USB_SIZE = 48, SIZE = 78;
    private static final ThreadLocal<CRC32> CRC = ThreadLocal.withInitial(CRC32::new);

    private DualSenseBtReport() {}

    static byte[] encode(byte[] usb, int sequence) {
        byte[] out = new byte[SIZE];
        encode(usb, sequence, out);
        return out;
    }

    // Output.packet includes the USB report ID. Only motors, trigger effects and
    // lightbar are allowed through; leave microphone and speaker controls untouched.
    static void encode(byte[] usb, int sequence, byte[] out) {
        if (usb == null || usb.length != USB_SIZE || usb[0] != 0x02 ||
                out == null || out.length != SIZE)
            throw new IllegalArgumentException("Invalid DualSense report");
        Arrays.fill(out, (byte) 0);
        out[0] = 0x31;
        out[1] = (byte) ((sequence & 15) << 4);
        out[2] = 0x10;
        out[3] = (byte) (usb[1] & 0x0f);
        out[4] = (byte) (usb[2] & 0x0c);
        out[5] = usb[3];
        out[6] = usb[4];
        System.arraycopy(usb, 11, out, 13, 22); // R2, L2 (11 bytes each)
        if ((out[4] & 4) != 0) System.arraycopy(usb, 45, out, 47, 3);
        CRC32 crc = CRC.get();
        crc.reset();
        crc.update(0xa2); // HID output transaction byte participates only in the checksum.
        crc.update(out, 0, SIZE - 4);
        long value = crc.getValue();
        for (int i = 0; i < 4; i++) out[SIZE - 4 + i] = (byte) (value >>> (8 * i));
    }

    static byte[] release(int sequence) {
        byte[] usb = new byte[USB_SIZE];
        usb[0] = 0x02;
        usb[1] = 0x0f;
        usb[2] = 0x08;
        usb[11] = usb[22] = 0x05;
        return encode(usb, sequence);
    }
}
