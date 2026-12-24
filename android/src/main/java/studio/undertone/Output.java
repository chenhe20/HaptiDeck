package studio.undertone;

import android.content.Context;
import android.hardware.usb.*;
import android.media.AudioAttributes;
import android.os.*;
import android.view.InputDevice;

final class Output implements AutoCloseable {
    final UsbManager usb;
    final Context context;
    final boolean fallback;
    UsbPort wire;
    private volatile UsbPort pending;
    private boolean closed;
    private final int selected = AudioService.selected;
    Vibrator left;
    private Motors first, second;
    String name = "未检测到可震动手柄";
    long refresh, usbRetry;
    boolean muted = true;
    private final PadLight lamp = Build.VERSION.SDK_INT >= 31 ? new PadLight() : null;
    final byte[] packet = new byte[48], hd = new byte[64];
    final AudioAttributes media = new AudioAttributes.Builder().setUsage(AudioAttributes.USAGE_MEDIA).build();

    Output(Context c, boolean allowPhone) {
        context = c;
        usb = c.getSystemService(UsbManager.class);
        fallback = allowPhone;
        packet[0] = 2;
    }
    static boolean sony(InputDevice d) {
        return d!=null && !d.isVirtual() && d.getVendorId()==0x054c &&
               (d.getProductId()==0x0ce6 || d.getProductId()==0x0df2);
    }
    static boolean accept(InputDevice d){
        if(d==null || d.isVirtual() ||
           (!d.supportsSource(InputDevice.SOURCE_GAMEPAD) &&
            !d.supportsSource(InputDevice.SOURCE_JOYSTICK))) return false;
        int k=Nintendo.kind(d.getVendorId(),d.getProductId());
        switch(AudioService.selected){
            case 0:
                return sony(d) ||
                    (d.getVendorId() == 0 &&
                     (d.getName().contains("DualSense") || d.getName().equals("Wireless Controller")));
            default:return NintendoRumble.matches(AudioService.selected, k);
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
    static final class UsbPort implements NintendoRumble.Port, AutoCloseable {
        private final UsbDeviceConnection device;
        private final UsbInterface port;
        private final UsbEndpoint in, out;
        private final boolean pro;
        private int seq = 1;

        UsbPort(UsbDeviceConnection device, UsbInterface port, UsbEndpoint in, UsbEndpoint out,
                boolean pro) {
            this.device = device;
            this.port = port;
            this.in = in;
            this.out = out;
            this.pro = pro;
        }
        @Override public boolean write(byte[] report) {
            try {
                return device.bulkTransfer(out, report, report.length, 16) == report.length;
            } catch (RuntimeException disconnected) { return false; }
        }
        @Override public int read(byte[] report) {
            return device.bulkTransfer(in, report, report.length, 35);
        }
        boolean send(byte[] packet, byte[] hd) {
            if (pro) hd[1] = (byte)(seq++ & 15);
            return write(pro ? hd : packet);
        }
        @Override public void close() {
            if (pro) {
                write(Nintendo.neutral(seq));
                write(Nintendo.usb(5));
            } else {
                byte[] reset = new byte[48];
                reset[0] = 2;
                reset[1] = 15;
                reset[2] = 8;
                reset[11] = reset[22] = 5;
                write(reset);
            }
            try { device.releaseInterface(port); } catch (RuntimeException ignored) {}
            device.close();
        }
    }

    private UsbPort open(UsbDevice d) {
        boolean pro = d.getVendorId() == 0x057e;
        for (int i = 0; i < d.getInterfaceCount(); i++) {
            UsbInterface it = d.getInterface(i);
            if (it.getInterfaceClass() != UsbConstants.USB_CLASS_HID) continue;
            UsbEndpoint in = null, out = null;
            for (int k = 0; k < it.getEndpointCount(); k++) {
                UsbEndpoint ep = it.getEndpoint(k);
                if (ep.getType() != UsbConstants.USB_ENDPOINT_XFER_INT) continue;
                if (ep.getDirection() == UsbConstants.USB_DIR_IN) in = ep;
                else out = ep;
            }
            if (out == null || pro && in == null) continue;
            UsbDeviceConnection conn = usb.openDevice(d);
            if (conn == null) return null;
            // Leave existing OS input drivers attached.
            UsbPort candidate = null;
            boolean ready = false;
            try {
                if (!conn.claimInterface(it, false)) continue;
                candidate = new UsbPort(conn, it, in, out, pro);
                ready = !pro || NintendoRumble.start(candidate);
                return ready ? candidate : null;
            } finally {
                if (!ready) {
                    if (candidate != null) candidate.close();
                    else conn.close();
                }
            }
        }
        return null;
    }

    // A Pro handshake can take several hundred ms. Never block the audio
    // render loop on it, including while switching to another controller.
    private void openAsync(UsbDevice d) {
        new Thread(() -> {
            UsbPort candidate;
            try { candidate = open(d); }
            catch (RuntimeException disconnected) { return; }
            if (candidate == null) return;
            synchronized (this) {
                if (!closed && AudioService.selected == selected) {
                    pending = candidate;
                    return;
                }
            }
            candidate.close();
        }, "HaptiDeck USB").start();
    }

    private static final class Motors {
        final Vibrator primary;
        final int alternate;
        VibratorManager manager;

        Motors(Vibrator primary, VibratorManager manager, int alternate) {
            this.primary = primary;
            this.manager = manager;
            this.alternate = alternate;
        }
        static Motors find(InputDevice pad) {
            if (Build.VERSION.SDK_INT >= 31) {
                try {
                    VibratorManager manager = pad.getVibratorManager();
                    Vibrator primary = null;
                    for (int id : manager.getVibratorIds()) {
                        Vibrator next = manager.getVibrator(id);
                        if (next == null || !next.hasVibrator()) continue;
                        if (primary == null) primary = next;
                        else if (id != primary.getId()) return new Motors(primary, manager, id);
                    }
                    if (primary != null) return new Motors(primary, null, -1);
                } catch (RuntimeException unsupported) { /* Try the device-wide motor below. */ }
            }
            try {
                Vibrator motor = pad.getVibrator();
                if (motor != null && motor.hasVibrator()) return new Motors(motor, null, -1);
            } catch (RuntimeException disconnected) { /* Hot unplug during discovery. */ }
            return null;
        }
        void stop() {
            try {
                if (Build.VERSION.SDK_INT >= 31 && manager != null) manager.cancel();
                else primary.cancel();
            } catch (RuntimeException disconnected) {}
        }
    }

    void connect(long now) {
        left = null;
        first = second = null;
        UsbDevice d = find(usb);
        if (now >= usbRetry && d != null && usb.hasPermission(d)) {
            usbRetry = now + 10000;
            openAsync(d);
        }
        Motors joyL = null, joyR = null;
        InputDevice sony = null;
        String unavailable = null;
        for (int id : InputDevice.getDeviceIds()) {
            InputDevice pad = InputDevice.getDevice(id);
            if (pad == null || pad.isVirtual()) continue;
            int kind = Nintendo.kind(pad.getVendorId(), pad.getProductId());
            // Some drivers put the vibrator on an input node separate from
            // the gamepad. Keep button and sensor matching strict elsewhere.
            if (selected == 0) {
                if (!accept(pad) || !pad.supportsSource(InputDevice.SOURCE_GAMEPAD)) continue;
                if (sony == null) sony = pad;
            } else if (!NintendoRumble.matches(selected, kind)) continue;
            Motors motors = Motors.find(pad);
            if (motors == null) {
                boolean guide = !PadLink.enabled && Build.VERSION.SDK_INT >= 33 &&
                        (kind != 0 || sony(pad)) && d == null;
                unavailable = guide ? "震动 · 设置 → 蓝牙增强" :
                        (kind == 0 ? "DualSense" : Nintendo.label(kind)) + " · 系统未开放震动";
                continue;
            }
            if (kind == Nintendo.LEFT) {
                if (joyL == null || joyL.manager == null && motors.manager != null) joyL = motors;
            } else if (kind == Nintendo.RIGHT) {
                if (joyR == null || joyR.manager == null && motors.manager != null) joyR = motors;
            } else if (first == null || first.manager == null && motors.manager != null) {
                first = motors;
                name = kind == 0 ? pad.getName() : Nintendo.label(kind);
            }
        }
        if (lamp != null) lamp.select(AudioService.light ? sony : null);
        if (joyL != null || joyR != null) {
            first = joyL != null ? joyL : joyR;
            second = joyL != null ? joyR : null;
            name = second != null ? "Joy-Con L + R" : joyL != null ? "Joy-Con L" : "Joy-Con R";
        }
        if (first != null) {
            left = first.primary;
            return;
        }
        if (fallback) {
            Vibrator phone = context.getSystemService(Vibrator.class);
            if (phone != null && phone.hasVibrator()) {
                left = phone;
                first = new Motors(phone, null, -1);
                name = "手机震动";
                return;
            }
        }
        name = unavailable != null ? unavailable : d != null ? "USB 输出不可用" : "未检测到可震动手柄";
    }

    private void vibrate(Motors motors, int l, int r) {
        int strength = Math.max(l, r);
        if (strength < 12) {
            if (!muted) motors.stop();
            return;
        }
        if (Build.VERSION.SDK_INT >= 31 && motors.manager != null) {
            try {
                // One atomic request per physical controller. Android may
                // advertise both strong and weak FF slots on a single Joy-Con.
                CombinedVibration.ParallelCombination both = CombinedVibration.startParallel();
                if (l >= 12) both.addVibrator(motors.primary.getId(),
                    VibrationEffect.createOneShot(30, Math.min(255, l)));
                if (r >= 12) both.addVibrator(motors.alternate,
                    VibrationEffect.createOneShot(30, Math.min(255, r)));
                motors.manager.vibrate(both.combine());
                return;
            } catch (RuntimeException unsupported) { motors.manager = null; }
        }
        Vibrator v = motors.primary;
        try {
            v.vibrate(VibrationEffect.createOneShot(30,
                v.hasAmplitudeControl() ? Math.min(255, strength) : VibrationEffect.DEFAULT_AMPLITUDE),
                media);
        } catch (RuntimeException disconnected) {
            refresh = 0;
        }
    }

    void send(float[] stats) {
        long now = SystemClock.elapsedRealtime();
        if (pending != null) {
            wire = pending;
            pending = null;
            stopMotors();
            if (lamp != null) lamp.close();
            name = wire.pro ? "Switch Pro  ·  USB" : "DualSense  ·  USB";
        }
        if (now >= refresh && wire == null) {
            refresh = now + 1000;
            connect(now);
        }
        if (wire != null) {
            if (!wire.send(packet, hd)) {
                wire.close();
                wire = null;
                usbRetry = now + 6000;
                refresh = 0;
                name = "USB 发送失败";
            }
        } else if (first != null) {
            boolean nintendo = selected >= 3 && !"手机震动".equals(name);
            int l = nintendo ? NintendoRumble.amplitude(stats, 0) : (int)stats[2];
            int r = nintendo ? NintendoRumble.amplitude(stats, 1) : (int)stats[3];
            if (selected == 4) {
                int a = Nintendo.amplitude(l, r, second != null, false);
                vibrate(first, a, a);
                if (second != null) vibrate(second, r, r);
            } else vibrate(first, l, r);
            muted = Math.max(l, r) < 12;
        }
        if (lamp != null) {
            if (!AudioService.light) lamp.close();
            else if (wire == null) lamp.send(packet,now);
        }
        AudioService.route = name;
    }

    private void stopMotors() {
        if (first != null) first.stop();
        if (second != null) second.stop();
        first = second = null;
        left = null;
        muted = true;
    }
    public synchronized void close() {
        closed = true;
        if (lamp != null) lamp.close();
        if (wire != null) wire.close();
        if (pending != null) pending.close();
        wire = pending = null;
        stopMotors();
    }
}
