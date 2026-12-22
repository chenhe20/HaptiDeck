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
    UsbDeviceConnection wire;
    UsbEndpoint endpoint;
    UsbInterface port;
    Vibrator left, right;
    String name = "未检测到可震动手柄";
    long refresh, last;
    boolean fallback, muted, failed;
    final byte[] packet = new byte[48];
    final AudioAttributes media = new AudioAttributes.Builder().setUsage(AudioAttributes.USAGE_MEDIA).build();

    Output(Context c, boolean allowPhone) {
        context = c;
        usb = c.getSystemService(UsbManager.class);
        fallback = allowPhone;
        packet[0] = 2;
    }
    static UsbDevice find(UsbManager usb) {
        if (usb != null)
            for (UsbDevice d : usb.getDeviceList().values())
                if (d.getVendorId() == 0x54c && (d.getProductId() == 0xce6 || d.getProductId() == 0xdf2))
                    return d;
        return null;
    }
    boolean open(UsbDevice d) {
        for (int i = 0; i < d.getInterfaceCount(); i++) {
            UsbInterface it = d.getInterface(i);
            if (it.getInterfaceClass() != UsbConstants.USB_CLASS_HID)
                continue;
            for (int k = 0; k < it.getEndpointCount(); k++) {
                UsbEndpoint ep = it.getEndpoint(k);
                if (ep.getDirection() != UsbConstants.USB_DIR_OUT
                    || ep.getType() != UsbConstants.USB_ENDPOINT_XFER_INT)
                    continue;
                UsbDeviceConnection conn = usb.openDevice(d);
                if (conn == null)
                    return false;
                // Never evict the system's input driver for the sake of vibration.
                if (conn.claimInterface(it, false)) {
                    port = it;
                    wire = conn;
                    endpoint = ep;
                    name = "DualSense  ·  USB";
                    return true;
                }
                conn.close();
            }
        }
        return false;
    }
    void connect() {
        UsbDevice d = find(usb);
        if (d != null && usb.hasPermission(d) && open(d))
            return;
        for (int id : InputDevice.getDeviceIds()) {
            InputDevice pad = InputDevice.getDevice(id);
            if (pad == null || pad.isVirtual() || !pad.supportsSource(InputDevice.SOURCE_GAMEPAD))
                continue;
            if (Build.VERSION.SDK_INT >= 31) {
                VibratorManager mgr = pad.getVibratorManager();
                int[] ids = mgr.getVibratorIds();
                if (ids.length > 0)
                    left = mgr.getVibrator(ids[0]);
                if (ids.length > 1)
                    right = mgr.getVibrator(ids[1]);
            } else
                left = pad.getVibrator();
            if (left != null && left.hasVibrator()) {
                name = pad.getName();
                return;
            }
            left = right = null;
        }
        if (fallback) {
            left = context.getSystemService(Vibrator.class);
            if (left != null && left.hasVibrator()) {
                name = "手机震动";
                return;
            }
            left = null;
        }
        name = d != null ? "USB 输出不可用" : "未检测到可震动手柄";
    }
    void vibrate(Vibrator v, int strength) {
        if (strength >= 12)
            v.vibrate(
                VibrationEffect.createOneShot(28,
                    v.hasAmplitudeControl() ? Math.min(255, strength) : VibrationEffect.DEFAULT_AMPLITUDE),
                media);
        else if (!muted)
            v.cancel();
    }
    void send(float[] stats) {
        long now = SystemClock.elapsedRealtime();
        if (now >= refresh && wire == null) {
            refresh = now + 1500;
            left = right = null;
            connect();
        }
        if (wire != null) {
            if (wire.bulkTransfer(endpoint, packet, packet.length, 10) != packet.length) {
                close();
                refresh = now + 2200;
                name = "USB 发送失败";
                failed = true;
            }
        } else if (left != null) {
            int l = (int) stats[2], r = (int) stats[3];
            if (right == null)
                vibrate(left, Math.max(l, r));
            else {
                vibrate(left, l);
                vibrate(right, r);
            }
            muted = Math.max(l, r) < 12;
        }
        AudioService.route = name;
    }
    public void close() {
        if (wire != null) {
            Arrays.fill(packet, (byte) 0);
            packet[0] = 2;
            packet[1] = 15;
            packet[2] = 8;
            packet[11] = packet[22] = 5;
            wire.bulkTransfer(endpoint, packet, 48, 20);
            wire.releaseInterface(port);
            wire.close();
            wire = null;
        }
        if (left != null)
            left.cancel();
        if (right != null)
            right.cancel();
        left = right = null;
    }
}
