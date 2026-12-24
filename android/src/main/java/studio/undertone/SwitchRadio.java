package studio.undertone;

import android.bluetooth.*;
import android.bluetooth.le.*;
import android.content.Context;
import android.os.*;
import java.util.*;
import java.util.concurrent.atomic.AtomicReference;

// All Android GATT operations are serialized on a dedicated looper. Audio never
// waits on Bluetooth. There is one in-flight write and one latest frame per lane.
final class SwitchRadio implements AutoCloseable {
    static final UUID SERVICE = id("ab7de9be-89fe-49ad-828f-118f09df7fd0");
    static final UUID INPUT = id("ab7de9be-89fe-49ad-828f-118f09df7fd2");
    static final UUID CTRL = id("649d4ac9-8eb7-4e6c-af44-1ea54fe5f005");
    static final UUID REPLY = id("c765a961-d9d8-4d36-a20a-5315b111836a");
    static final UUID CCCD = id("00002902-0000-1000-8000-00805f9b34fb");
    static final UUID[] MOTOR = {id("289326cb-a471-485d-a8f4-240c14f18241"),
        id("fa19b0fb-cd1f-46a7-84a1-bbb09e00c149"), id("cc483f51-9258-427d-a939-630c31f72b05")};
    static final UUID[] ACK = {id("63a3810f-aec7-474b-9010-3d52403cb996"),
        id("640ca58e-0e88-410c-a7f3-426faf2b690b"), id("506d9f7d-4278-4e95-a549-326ba77657e0")};
    static UUID id(String value) {
        return UUID.fromString(value);
    }
    // Main-thread ownership. The audio worker borrows the same GATT links as
    // the connection screen. A stopped player does not require re-pairing.
    private static volatile SwitchRadio session;
    private static final Handler main = new Handler(Looper.getMainLooper());
    private static boolean visible;
    private static final Runnable idle = () -> {
        if (!visible && !AudioService.running) release();
    };
    static void foreground(boolean value) {
        visible = value;
        main.removeCallbacks(idle);
        if (!visible) main.postDelayed(idle, 30000);
    }
    static SwitchRadio current() { return session; }
    static SwitchRadio open(Context app, boolean pro) {
        if (session != null && session.pro != pro) release();
        if (session == null) session = new SwitchRadio(app.getApplicationContext(), pro);
        return session;
    }
    static void release() {
        if (session != null) session.close();
        session = null;
    }
    static void playbackStopped() {
        if (!visible) release();
        else if (session != null) session.send(new byte[126]);
    }
    static final String TAG = "HaptiDeckBLE";
    final Context app;
    final boolean pro;
    final HandlerThread thread = new HandlerThread("HaptiDeck BLE");
    final Handler io;
    final Link[] links = new Link[3];
    final PadPreview preview = new PadPreview();
    final ArrayDeque<byte[]> reports = new ArrayDeque<>();
    BluetoothLeScanner scanner;
    volatile int mask;
    volatile String state;
    volatile boolean closed;
    boolean scanning;
    volatile int connecting;
    volatile int failed, waking;
    final long[] retry = new long[3];
    final byte[] init;
    private SwitchRadio(Context context, boolean proMode) {
        app = context;
        pro = proMode;
        state = pro ? "Switch 2 Pro · 长按顶部 SYNC" : "Joy-Con 2 · 长按内侧 SYNC";
        init = AudioService.boot(pro);
        thread.start();
        io = new Handler(thread.getLooper());
        io.post(() -> {
            try {
                BluetoothManager manager = app.getSystemService(BluetoothManager.class);
                BluetoothAdapter adapter = manager == null ? null : manager.getAdapter();
                scanner = adapter == null ? null : adapter.getBluetoothLeScanner();
                if (scanner == null) {
                    state = "请开启蓝牙后重试";
                    return;
                }
                refreshScan();
            } catch (RuntimeException e) {
                state = "请允许蓝牙权限后重试";
            }
        });
    }
    void refreshScan() {
        if (closed || scanner == null)
            return;
        boolean need = pro ? mask != 4 : mask != 3;
        if (scanning == need)
            return;
        try {
            if (need)
                scanner.startScan(null,
                    new ScanSettings.Builder()
                        .setScanMode(
                            mask == 0 ? ScanSettings.SCAN_MODE_LOW_LATENCY : ScanSettings.SCAN_MODE_BALANCED)
                        .build(),
                    scan);
            else
                scanner.stopScan(scan);
            scanning = need;
        } catch (RuntimeException ex) {
            state = "请检查蓝牙开关和权限";
        }
    }
    final ScanCallback scan = new ScanCallback() {
        public void onScanFailed(int reason) {
            scanning = false;
            state = "蓝牙搜索失败 · " + reason;
            android.util.Log.w(TAG, "scan failed " + reason);
            if (!closed) io.postDelayed(SwitchRadio.this::refreshScan, 6500);
        }
        public void onScanResult(int type, ScanResult result) {
            ScanRecord record = result.getScanRecord();
            if (record == null || closed)
                return;
            android.util.SparseArray<byte[]> data = record.getManufacturerSpecificData();
            if (data == null)
                return;
            for (int i = 0; i < data.size(); i++) {
                int lane = Nintendo.bleLane(data.valueAt(i));
                if (lane < 0 || (lane == 2) != pro)
                    continue;
                boolean pairing = Nintendo.pairing(data.valueAt(i));
                io.post(() -> {
                    if (closed || links[lane] != null) return;
                    if (!pairing) {
                        if ((waking & (1 << lane)) == 0)
                            android.util.Log.i(TAG, "wake only lane=" + lane);
                        waking |= 1 << lane;
                        return;
                    }
                    waking &= ~(1 << lane);
                    if (closed || connecting != 0 || links[lane] != null || SystemClock.elapsedRealtime() < retry[lane])
                        return;
                    Link link = new Link(lane);
                    links[lane] = link;
                    state = "正在连接";
                    connecting = 1 << lane;
                    failed &= ~connecting;
                    android.util.Log.i(TAG, "connecting lane=" + lane);
                    try {
                        link.gatt = result.getDevice().connectGatt(app, false, link,
                            BluetoothDevice.TRANSPORT_LE, BluetoothDevice.PHY_LE_1M_MASK, io);
                        if (link.gatt == null)
                            link.fail();
                        else
                            io.postDelayed(link.timeout, 10000);
                    } catch (RuntimeException e) {
                        link.fail();
                    }
                });
            }
        }
    };
    int drain(byte[] out) {
        int n = 0;
        synchronized (reports) {
            while (!reports.isEmpty() && n + 63 <= out.length) {
                System.arraycopy(reports.remove(), 0, out, n, 63);
                n += 63;
            }
        }
        return n;
    }
    String label() {
        switch (mask) {
            case 1:
                return "Joy-Con 2 L";
            case 2:
                return "Joy-Con 2 R";
            case 3:
                return "Joy-Con 2 L + R";
            case 4:
                return "Switch 2 Pro";
            default:
                return state;
        }
    }
    final AtomicReference<byte[]> newest = new AtomicReference<>();
    void send(byte[] frame) {
        if (mask != 0 && newest.getAndSet(frame.clone()) == null)
            io.post(() -> {
                byte[] next = newest.getAndSet(null);
                if (closed || next == null)
                    return;
                for (Link link : links)
                    if (link != null && link.ready) {
                        int pos = link.slot * 42;
                        link.pending = Arrays.copyOfRange(next, pos, pos + 42);
                        link.pump();
                    }
            });
    }
    class Link extends BluetoothGattCallback {
        final int slot;
        BluetoothGatt gatt;
        BluetoothGattCharacteristic ctrl, motor;
        ArrayDeque<BluetoothGattCharacteristic> subscriptions = new ArrayDeque<>();
        int step, seq;
        boolean ready, busy, active;
        byte[] pending;
        long last;
        final Runnable timeout = () -> fail();
        final Runnable watchdog = new Runnable() {
            public void run() {
                if (!valid())
                    return;
                if (SystemClock.elapsedRealtime() - last > 2500)
                    fail();
                else
                    io.postDelayed(this, 500);
            }
        };
        final Runnable silence = () -> {
            if (valid() && active) {
                pending = new byte[42];
                pump();
            }
        };
        Link(int index) {
            slot = index;
        }
        boolean valid() {
            return !closed && links[slot] == this;
        }
        String stage = "link";
        int received;
        void fail() { fail(-1); }
        void fail(int reason) {
            if (!valid())
                return;
            android.util.Log.w(TAG,"lane=" + slot + " stage=" + stage + " status=" + reason);
            failed |= 1 << slot;
            state = "连接中断 · 请重新长按 SYNC";
            retry[slot] = SystemClock.elapsedRealtime() + 1000;
            shutdown();
            refreshScan();
        }
        void shutdown() {
            io.removeCallbacks(timeout);
            io.removeCallbacks(watchdog);
            io.removeCallbacks(silence);
            if (links[slot] == this) {
                links[slot] = null;
                connecting &= ~(1 << slot);
                mask &= ~(1 << slot);
                preview.clear(slot);
            }
            synchronized (reports) {
                reports.removeIf(b -> b[0] == slot);
            }
            if (gatt != null) {
                try {
                    gatt.disconnect();
                } catch (RuntimeException ignored) {
                }
                try {
                    gatt.close();
                } catch (RuntimeException ignored) {
                }
                gatt = null;
            }
        }
        public void onConnectionStateChange(BluetoothGatt g, int status, int next) {
            if (!valid())
                return;
            if (status != 0 || next == BluetoothProfile.STATE_DISCONNECTED) {
                fail(status);
                return;
            }
            if (next != BluetoothProfile.STATE_CONNECTED)
                return;
            try {
                stage = "mtu";
                if (!g.requestMtu(128))
                    fail();
            } catch (RuntimeException e) {
                fail();
            }
        }
        public void onMtuChanged(BluetoothGatt g, int mtu, int status) {
            if (!valid())
                return;
            try {
                if (status != 0 || mtu < 65) { fail(status); return; }
                if (!stage.equals("mtu")) return;
                stage = "services";
                if (!g.discoverServices()) fail();
            } catch (RuntimeException e) {
                fail();
            }
        }
        public void onServicesDiscovered(BluetoothGatt g, int status) {
            if (!valid())
                return;
            BluetoothGattService svc = g.getService(SERVICE);
            if (status != 0 || svc == null) {
                fail();
                return;
            }
            stage = "characteristics";
            ctrl = svc.getCharacteristic(CTRL);
            motor = svc.getCharacteristic(MOTOR[slot]);
            if (ctrl == null || motor == null || svc.getCharacteristic(INPUT) == null) {
                fail();
                return;
            }
            for (UUID id : new UUID[] {REPLY, ACK[slot], INPUT}) {
                BluetoothGattCharacteristic ch = svc.getCharacteristic(id);
                if (ch != null)
                    subscriptions.add(ch);
            }
            subscribe();
        }
        void subscribe() {
            if (!valid())
                return;
            if (subscriptions.isEmpty()) {
                pump();
                return;
            }
            stage = "subscribe";
            BluetoothGattCharacteristic ch = subscriptions.remove();
            try {
                BluetoothGattDescriptor desc = ch.getDescriptor(CCCD);
                if (desc == null || !gatt.setCharacteristicNotification(ch, true)) {
                    fail();
                    return;
                }
                byte[] value = (ch.getProperties() & BluetoothGattCharacteristic.PROPERTY_NOTIFY) != 0
                    ? BluetoothGattDescriptor.ENABLE_NOTIFICATION_VALUE
                    : BluetoothGattDescriptor.ENABLE_INDICATION_VALUE;
                if (Build.VERSION.SDK_INT >= 33) {
                    if (gatt.writeDescriptor(desc, value) != BluetoothStatusCodes.SUCCESS)
                        fail();
                } else if (!desc.setValue(value) || !gatt.writeDescriptor(desc))
                    fail();
            } catch (RuntimeException e) {
                fail();
            }
        }
        public void onDescriptorWrite(BluetoothGatt g, BluetoothGattDescriptor d, int status) {
            if (!valid())
                return;
            if (status != 0)
                fail();
            else
                subscribe();
        }
        void write(BluetoothGattCharacteristic ch, byte[] data) {
            int mode = (ch.getProperties() & BluetoothGattCharacteristic.PROPERTY_WRITE_NO_RESPONSE) != 0
                ? BluetoothGattCharacteristic.WRITE_TYPE_NO_RESPONSE
                : BluetoothGattCharacteristic.WRITE_TYPE_DEFAULT;
            busy = true;
            try {
                if (Build.VERSION.SDK_INT >= 33) {
                    if (gatt.writeCharacteristic(ch, data, mode) != BluetoothStatusCodes.SUCCESS)
                        fail();
                } else {
                    ch.setWriteType(mode);
                    if (!ch.setValue(data) || !gatt.writeCharacteristic(ch))
                        fail();
                }
            } catch (RuntimeException e) {
                fail();
            }
        }
        void pump() {
            if (!valid() || busy)
                return;
            if (step < 5) {
                stage = "init " + step;
                int i = step * 28;
                write(ctrl, Arrays.copyOfRange(init, i, i + 8 + init[i + 5]));
            } else if (ready && pending != null) {
                byte[] bytes = pending;
                pending = null;
                boolean on = ((bytes[1] | bytes[17]) & 64) != 0;
                if (!active && !on)
                    return;
                active = on;
                bytes[1] = (byte) ((bytes[1] & 64) | 16 | seq);
                if (slot == 2)
                    bytes[17] = (byte) ((bytes[17] & 64) | 16 | seq);
                seq = (seq + 1) & 15;
                io.removeCallbacks(silence);
                if (active)
                    io.postDelayed(silence, 120);
                io.removeCallbacks(timeout);
                io.postDelayed(timeout, 1500);
                write(motor, bytes);
            }
        }
        public void onCharacteristicWrite(BluetoothGatt g, BluetoothGattCharacteristic ch, int status) {
            if (!valid())
                return;
            if (status != 0) {
                fail();
                return;
            }
            if (ch == ctrl) {
                step++;
                io.postDelayed(() -> {
                    busy = false;
                    pump();
                }, 100);
            } else {
                busy = false;
                io.removeCallbacks(timeout);
                pump();
            }
        }
        public void onCharacteristicChanged(BluetoothGatt g, BluetoothGattCharacteristic ch) {
            receive(ch, ch.getValue());
        }
        public void onCharacteristicChanged(BluetoothGatt g, BluetoothGattCharacteristic ch, byte[] data) {
            receive(ch, data);
        }
        final float[] previewAxes = new float[4];
        void receive(BluetoothGattCharacteristic ch, byte[] data) {
            if (!valid() || !ch.getUuid().equals(INPUT) || step != 5 || data == null || data.length < 62)
                return;
            last = SystemClock.elapsedRealtime();
            if (++received == 1 || received % 1000 == 0)
                android.util.Log.i(TAG, "lane=" + slot + " inputs=" + received);
            if (!ready) {
                ready = true;
                stage = "stream";
                connecting &= ~(1 << slot);
                try { gatt.requestConnectionPriority(BluetoothGatt.CONNECTION_PRIORITY_HIGH); }
                catch (RuntimeException ignored) {}
                mask |= 1 << slot;
                refreshScan();
                io.removeCallbacks(timeout);
                io.postDelayed(watchdog, 500);
            }
            preview.accept(slot, AudioService.buttons(data, slot, previewAxes), previewAxes);
            byte[] report = new byte[63];
            report[0] = (byte) slot;
            System.arraycopy(data, 0, report, 1, 62);
            synchronized (reports) {
                if (reports.size() >= 16)
                    reports.remove();
                reports.add(report);
            }
        }
    }
    public void close() {
        io.post(() -> {
            try {
                if (scanner != null && scanning)
                    scanner.stopScan(scan);
            } catch (RuntimeException ignored) {
            }
            for (Link l : links)
                if (l != null && l.ready) {
                    l.pending = new byte[42];
                    l.pump();
                }
            io.postDelayed(() -> {
                closed = true;
                for (Link l : links)
                    if (l != null)
                        l.shutdown();
                thread.quitSafely();
            }, 90);
        });
    }
}
