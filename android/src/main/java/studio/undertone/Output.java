package studio.undertone;

import android.content.Context;
import android.hardware.usb.*;
import android.media.AudioAttributes;
import android.os.*;
import android.view.InputDevice;
import java.util.Arrays;

final class Output implements AutoCloseable {
    final UsbManager usb;
    final Context context;
    final boolean fallback;
    UsbDeviceConnection wire;
    UsbEndpoint endpoint;
    UsbInterface port;
    Vibrator left, right;
    private VibratorManager pair;
    String name = "未检测到可震动手柄";
    long refresh, usbRetry;
    boolean muted = true, pro;
    int seq = 1;
    private final PadLight lamp = Build.VERSION.SDK_INT >= 31 ? new PadLight() : null;
    final byte[] packet = new byte[48], hd = new byte[64];
    final AudioAttributes media = new AudioAttributes.Builder().setUsage(AudioAttributes.USAGE_MEDIA).build();

    Output(Context c, boolean allowPhone) {
        context = c;
        usb = c.getSystemService(UsbManager.class);
        fallback = allowPhone;
        packet[0] = 2;
    }
    static boolean accept(InputDevice d){
        if(d==null || d.isVirtual() ||
           (!d.supportsSource(InputDevice.SOURCE_GAMEPAD) &&
            !d.supportsSource(InputDevice.SOURCE_JOYSTICK))) return false;
        int k=Nintendo.kind(d.getVendorId(),d.getProductId());
        switch(AudioService.selected){
            case 0:
                return (d.getVendorId() == 0x054c &&
                        (d.getProductId() == 0x0ce6 || d.getProductId() == 0x0df2)) ||
                    (d.getVendorId() == 0 &&
                     (d.getName().contains("DualSense") || d.getName().equals("Wireless Controller")));
            case 3:return k==Nintendo.PRO;
            case 4:return k==Nintendo.LEFT||k==Nintendo.RIGHT;
            default:return false;
        }
    }
    static UsbDevice find(UsbManager usb) {
        if (usb == null)
            return null;
        UsbDevice pro = null;
        for (UsbDevice d : usb.getDeviceList().values()) {
            if (AudioService.selected==0 && d.getVendorId() == 0x54c && (d.getProductId() == 0xce6 || d.getProductId() == 0xdf2))
                return d;
            if (AudioService.selected==3 && Nintendo.kind(d.getVendorId(), d.getProductId()) == Nintendo.PRO)
                pro = d;
        }
        return pro;
    }
    boolean write(byte[] data) {
        return wire.bulkTransfer(endpoint, data, data.length, 16) == data.length;
    }
    boolean startPro(UsbEndpoint in) {
        if (in == null)
            return false;
        byte[] reply = new byte[64];
        for (int op : new int[] {2, 3, 2, 4}) {
            if (!write(Nintendo.usb(op)))
                return false;
            if (op == 4)
                break;
            boolean accepted = false;
            for (int i = 0; i < 5; i++) {
                int n = wire.bulkTransfer(in, reply, reply.length, 35);
                if (n >= 2 && (reply[0] & 255) == 0x81 && reply[1] == op) {
                    accepted = true;
                    break;
                }
            }
            if (!accepted && op == 2)
                return false;
        }
        seq = 1;
        return write(Nintendo.enable());
    }
    boolean open(UsbDevice d) {
        for (int i = 0; i < d.getInterfaceCount(); i++) {
            UsbInterface it = d.getInterface(i);
            if (it.getInterfaceClass() != UsbConstants.USB_CLASS_HID)
                continue;
            UsbEndpoint in = null, out = null;
            for (int k = 0; k < it.getEndpointCount(); k++) {
                UsbEndpoint ep = it.getEndpoint(k);
                if (ep.getType() != UsbConstants.USB_ENDPOINT_XFER_INT)
                    continue;
                if (ep.getDirection() == UsbConstants.USB_DIR_IN)
                    in = ep;
                else
                    out = ep;
            }
            if (out == null)
                continue;
            UsbDeviceConnection conn = usb.openDevice(d);
            if (conn == null)
                return false;
            // Leave an existing OS input driver attached.
            if (!conn.claimInterface(it, false)) {
                conn.close();
                continue;
            }
            wire = conn;
            port = it;
            endpoint = out;
            pro = d.getVendorId() == 0x057e;
            if (pro && !startPro(in)) {
                closeWire();
                return false;
            }
            name = pro ? "Switch Pro  ·  USB" : "DualSense  ·  USB";
            return true;
        }
        return false;
    }
    static Vibrator[] motors(InputDevice pad) {
        Vibrator a = null, b = null;
        if (Build.VERSION.SDK_INT >= 31) {
            VibratorManager mgr = pad.getVibratorManager();
            int[] ids = mgr.getVibratorIds();
            if (ids.length > 0)
                a = mgr.getVibrator(ids[0]);
            if (ids.length > 1)
                b = mgr.getVibrator(ids[1]);
        } else
            a = pad.getVibrator();
        return a != null && a.hasVibrator() ? new Vibrator[] {a, b} : null;
    }
    void connect(long now) {
        left = right = null;
        pair = null;
        UsbDevice d = find(usb);
        if (now >= usbRetry && d != null && usb.hasPermission(d)) {
            if (open(d)) {
                if (lamp != null) lamp.close();
                return;
            }
            usbRetry = now + 10000;
        }
        Vibrator joyL = null, joyR = null;
        InputDevice sony = null;
        String unavailable = null;
        for (int id : InputDevice.getDeviceIds()) {
            InputDevice pad = InputDevice.getDevice(id);
            if (!accept(pad) || pad.isVirtual())
                continue;
            int kind = Nintendo.kind(pad.getVendorId(), pad.getProductId());
            if (kind == 0 && !pad.supportsSource(InputDevice.SOURCE_GAMEPAD))
                continue;
            if (kind == 0 && sony == null) sony = pad;
            Vibrator[] vib = motors(pad);
            if (vib == null) {
                unavailable = (kind == 0 ? "DualSense" : Nintendo.label(kind)) + " · 系统未开放震动";
                continue;
            }
            if (kind == Nintendo.LEFT) {
                if (joyL == null)
                    joyL = vib[0];
                continue;
            }
            if (kind == Nintendo.RIGHT) {
                if (joyR == null)
                    joyR = vib[0];
                continue;
            }
            if (left == null || kind == Nintendo.PRO) {
                left = vib[0];
                right = vib[1];
                if (Build.VERSION.SDK_INT >= 31)
                    pair = right == null ? null : pad.getVibratorManager();
                name = kind == 0 ? pad.getName() : Nintendo.label(kind);
            }
        }
        if (lamp != null) lamp.select(AudioService.light ? sony : null);
        if (joyL != null || joyR != null) {
            pair = null;
            left = joyL != null ? joyL : joyR;
            right = joyL == null ? null : joyR;
            name = right != null ? "Joy-Con L + R" : joyL != null ? "Joy-Con L" : "Joy-Con R";
        }
        if (left != null)
            return;
        if (fallback) {
            left = context.getSystemService(Vibrator.class);
            if (left != null && left.hasVibrator()) {
                name = "手机震动";
                return;
            }
            left = null;
        }
        name = unavailable != null ? unavailable : d != null ? "USB 输出不可用" : "未检测到可震动手柄";
    }
    void vibrate(Vibrator v, int strength) {
        if (strength >= 12)
            v.vibrate(
                VibrationEffect.createOneShot(24,
                    v.hasAmplitudeControl() ? Math.min(255, strength) : VibrationEffect.DEFAULT_AMPLITUDE),
                media);
        else if (!muted)
            v.cancel();
    }
    // Two single-vibrator calls can replace one another on the same input
    // device. Use a single stereo request, with a finite timeout on both lanes.
    @android.annotation.TargetApi(31)
    private void stereo(int l, int r) {
        if (Math.max(l,r)<12) {
            if (!muted) pair.cancel();
            return;
        }
        CombinedVibration.ParallelCombination both = CombinedVibration.startParallel();
        if (l>=12) both.addVibrator(left.getId(),VibrationEffect.createOneShot(28,Math.min(255,l)));
        if (r>=12) both.addVibrator(right.getId(),VibrationEffect.createOneShot(28,Math.min(255,r)));
        pair.vibrate(both.combine());
    }
    void send(float[] stats) {
        long now = SystemClock.elapsedRealtime();
        if (now >= refresh && wire == null) {
            refresh = now + 1000;
            connect(now);
        }
        if (wire != null) {
            if (pro)
                hd[1] = (byte) (seq++ & 15);
            if (!write(pro ? hd : packet)) {
                closeWire();
                usbRetry = now + 6000;
                refresh = now + 1100;
                name = "USB 发送失败";
            }
        } else if (left != null) {
            int l = (int) stats[2], r = (int) stats[3];
            if (Build.VERSION.SDK_INT >= 31 && pair != null) {
                try { stereo(l,r); }
                catch (RuntimeException unsupported) {
                    pair = null;
                    right = null;
                    vibrate(left, Math.max(l,r));
                }
            } else {
                vibrate(left, Nintendo.amplitude(l, r, right != null, false));
                if (right != null) vibrate(right, r);
            }
            muted = Math.max(l, r) < 12;
        }
        if (lamp != null) {
            if (!AudioService.light) lamp.close();
            else if (wire == null) lamp.send(packet,now);
        }
        AudioService.route = name;
    }
    void closeWire() {
        if (wire == null)
            return;
        try {
            if (pro) {
                write(Nintendo.neutral(seq));
                write(Nintendo.usb(5));
            } else {
                Arrays.fill(packet, (byte) 0);
                packet[0] = 2;
                packet[1] = 15;
                packet[2] = 8;
                packet[11] = packet[22] = 5;
                write(packet);
            }
        } finally {
            wire.releaseInterface(port);
            wire.close();
            wire = null;
            pro = false;
        }
    }
    public void close() {
        if (lamp != null) lamp.close();
        closeWire();
        if (Build.VERSION.SDK_INT >= 31 && pair != null) {
            try { pair.cancel(); } catch (RuntimeException disconnected) {}
            pair = null;
        }
        if (left != null)
            left.cancel();
        if (right != null)
            right.cancel();
        left = right = null;
    }
}
