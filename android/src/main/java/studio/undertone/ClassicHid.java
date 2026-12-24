package studio.undertone;

import android.bluetooth.*;
import android.content.*;
import android.hardware.input.InputManager;
import android.os.SystemClock;
import android.view.InputDevice;
import java.lang.reflect.*;
import java.util.*;
import static studio.undertone.ClassicFrames.*;

// Runs only in the user-authorized Shizuku shell process. Only existing gamepad
// connections are considered. No discovery, bonding, input-mode or IMU changes.
final class ClassicHid implements BluetoothProfile.ServiceListener, AutoCloseable {
    static final int HID_HOST = 4;
    private final BluetoothAdapter adapter;
    private final InputManager inputs;
    private final Method address = InputDevice.class.getMethod("getBluetoothAddress");
    private final Method send = Class.forName("android.bluetooth.BluetoothHidHost")
        .getMethod("sendData", BluetoothDevice.class, String.class);
    private volatile BluetoothProfile host;
    private volatile boolean closed;
    private final Map<Integer, Device> pads = new HashMap<>();
    private int selected = -1;
    private long scanAt;
    private long profileDeadline = SystemClock.elapsedRealtime() + 5000;
    private static final class Device {
        final BluetoothDevice device;
        int seq;
        long wait, sentAt;
        byte[] last;
        Device(BluetoothDevice device) { this.device = device; }
    }

    ClassicHid(Context base) throws Exception {
        int uid = android.os.Process.myUid();
        if (uid != 2000 || base.getPackageManager().getPackageUid("com.android.shell", 0) != uid)
            throw new SecurityException("Requires shell");
        Context shell = new ContextWrapper(base.createPackageContext("com.android.shell", 0)) {
            private final AttributionSource source = new AttributionSource.Builder(uid)
                .setPackageName("com.android.shell").build();
            @Override public String getOpPackageName() { return "com.android.shell"; }
            @Override public AttributionSource getAttributionSource() { return source; }
        };
        inputs = shell.getSystemService(InputManager.class);
        adapter = adapter(shell);
        if (adapter == null || !adapter.isEnabled() || !adapter.getProfileProxy(shell, this, HID_HOST))
            throw new IllegalStateException("Bluetooth HID unavailable");
    }

    private static BluetoothAdapter adapter(Context shell) throws Exception {
        // app_process lacks the normal application's framework initialization.
        Class<?> init = Class.forName("android.bluetooth.BluetoothFrameworkInitializer");
        Class<?> manager = Class.forName("android.os.BluetoothServiceManager");
        try {
            init.getMethod("setBluetoothServiceManager", manager).invoke(null, manager.getConstructor().newInstance());
        } catch (InvocationTargetException e) {
            if (!(e.getCause() instanceof IllegalStateException)) throw e;
        }
        try {
            Method create = BluetoothAdapter.class.getDeclaredMethod("createAdapter", Context.class);
            create.setAccessible(true);
            return (BluetoothAdapter)create.invoke(null, shell);
        } catch (NoSuchMethodException older) {
            return (BluetoothAdapter)BluetoothAdapter.class.getMethod("createAdapter", AttributionSource.class)
                .invoke(null, shell.getAttributionSource());
        }
    }

    public synchronized void onServiceConnected(int profile, BluetoothProfile proxy) {
        if (!closed) host = proxy;
        else adapter.closeProfileProxy(profile, proxy);
    }
    public synchronized void onServiceDisconnected(int profile) {
        host = null;
        profileDeadline = SystemClock.elapsedRealtime() + 5000;
        pads.clear();
        scanAt = 0;
    }
    private boolean write(Device pad, byte[] bytes) {
        BluetoothProfile profile = host;
        if (profile == null) return false;
        try {
            return Boolean.TRUE.equals(send.invoke(profile, pad.device, hex(bytes)));
        } catch (ReflectiveOperationException | RuntimeException e) {
            return false;
        }
    }
    private void release() {
        for (Map.Entry<Integer,Device> entry : pads.entrySet()) {
            Device pad = entry.getValue();
            write(pad, rest(entry.getKey(), pad.seq++));
        }
        pads.clear();
        scanAt = 0;
    }
    private void refresh(int pad, long now) throws Exception {
        if (pad != selected) { release(); selected = pad; }
        if (now < scanAt || host == null) return;
        scanAt = now + 800;
        List<BluetoothDevice> devices = host.getConnectedDevices();
        Map<Integer,BluetoothDevice> matches = new HashMap<>();
        for (int id : inputs.getInputDeviceIds()) {
            InputDevice d = inputs.getInputDevice(id);
            if (d == null || d.isVirtual() || !(d.supportsSource(InputDevice.SOURCE_GAMEPAD) ||
                d.supportsSource(InputDevice.SOURCE_JOYSTICK))) continue;
            int lane = lane(pad, d.getVendorId(), d.getProductId());
            if (lane == 0) continue;
            String target = (String)address.invoke(d);
            if (target == null) continue;
            for (BluetoothDevice device : devices)
                if (device.getAddress().equalsIgnoreCase(target)) matches.putIfAbsent(lane, device);
        }
        pads.entrySet().removeIf(entry -> {
            Device old = entry.getValue();
            if (old.device.equals(matches.get(entry.getKey()))) return false;
            write(old, rest(entry.getKey(), old.seq++));
            return true;
        });
        for (Map.Entry<Integer,BluetoothDevice> entry : matches.entrySet()) {
            int lane = entry.getKey();
            if (pads.containsKey(lane)) continue;
            Device device = new Device(entry.getValue());
            if (lane != SONY) {
                if (!write(device, enable(device.seq++)))
                    throw new IllegalStateException("HD rumble initialization failed");
                device.wait = now + 65;
            }
            pads.put(lane, device);
        }
    }

    synchronized int update(int pad, byte[] frame, int loudest) throws Exception {
        if (closed) return -1;
        long now = SystemClock.elapsedRealtime();
        if (host == null) return now >= profileDeadline ? -1 : 0;
        refresh(pad, now);
        int mask = 0, queued = 0;
        for (int lane : pads.keySet()) mask |= lane;
        for (Map.Entry<Integer,Device> e : pads.entrySet()) {
            int lane = e.getKey();
            Device device = e.getValue();
            if (now < device.wait) continue;
            byte[] bytes = effect(lane, mask, frame, loudest, 0);
            if (!Arrays.equals(device.last, bytes) ||
                    (now - device.sentAt >= 80 && needsRefresh(lane, bytes))) {
                if (!write(device, effect(lane, mask, frame, loudest, device.seq++))) {
                    release();
                    scanAt = now + 1000;
                    return -1;
                }
                device.last = bytes;
                device.sentAt = now;
            }
            queued |= lane;
        }
        return queued;
    }
    @Override public synchronized void close() {
        closed = true;
        release();
        if (host != null) adapter.closeProfileProxy(HID_HOST, host);
        host = null;
    }
}
