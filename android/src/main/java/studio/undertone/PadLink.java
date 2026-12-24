package studio.undertone;

import android.content.*;
import android.content.pm.PackageManager;
import android.os.*;
import rikka.shizuku.Shizuku;

// Conflate to one pending report. No Bluetooth, Binder or package-manager
// calls on the audio thread, even on loss of a controller or Shizuku.
final class PadLink implements ServiceConnection, AutoCloseable {
    static volatile boolean enabled;
    static volatile int state;
    private static volatile int generation;
    static void retry() { generation++; }
    private int attempt;
    private final Context context;
    private final HandlerThread thread = new HandlerThread("HaptiDeck controller output");
    private final Handler io;
    private final Binder owner = new Binder();
    private final Shizuku.UserServiceArgs args;
    private final Shizuku.OnBinderDeadListener dead = () -> disconnect();
    private volatile IPadOutput remote;
    private boolean binding;
    private volatile boolean closed;
    private long retryAt, nextCheck, bindDeadline;
    private final byte[] sony = new byte[48], hd = new byte[10];
    private int currentPad = -1, louder, dispatchedPad = -1;
    private volatile int active;
    private boolean pending;
    private volatile long lastOutput;
    private final Runnable send = this::dispatch;

    static String prerequisite(Context c) {
        String gate = LiveLink.shizuku(c);
        if (!"ready".equals(gate)) return gate;
        if (c.checkSelfPermission(android.Manifest.permission.BLUETOOTH_CONNECT)
                != PackageManager.PERMISSION_GRANTED) return "nearby";
        try {
            if (Shizuku.checkRemotePermission(android.Manifest.permission.BLUETOOTH_CONNECT)
                    != PackageManager.PERMISSION_GRANTED) return "unavailable";
        } catch (RuntimeException e) { return "unavailable"; }
        return "ready";
    }

    PadLink(Context context) {
        this.context = context.getApplicationContext();
        args = new Shizuku.UserServiceArgs(new ComponentName(context, PadOutputService.class))
                .daemon(false).processNameSuffix("padoutput").tag("padoutput").version(BuildConfig.VERSION_CODE);
        thread.start();
        io = new Handler(thread.getLooper());
    }

    // Called only by AudioService. A stale response never owns the next pad.
    synchronized int offer(int pad, Output out, float[] stats, long now) {
        if (closed) return 0;
        if (currentPad != pad) {
            currentPad = pad;
            active = 0;
        }
        if (pad == 0) System.arraycopy(out.packet, 0, sony, 0, 48);
        else System.arraycopy(out.hd, 0, hd, 0, 10);
        louder = stats[5] >= stats[6] ? ClassicFrames.LEFT : ClassicFrames.RIGHT;
        if (!pending) {
            pending = true;
            io.post(send);
        }
        return now - lastOutput < 250 ? active : 0;
    }

    private void dispatch() {
        int pad, stronger;
        byte[] report;
        synchronized (this) {
            pending = false;
            if (closed) return;
            pad = currentPad;
            stronger = louder;
            report = (pad == 0 ? sony : hd).clone();
        }
        long now = SystemClock.elapsedRealtime();
        if (!enabled || pad < 0 || pad == 1 || pad == 2) { disconnect(); return; }
        if (attempt != generation) {
            attempt = generation;
            retryAt = nextCheck = 0;
        }
        if (now < retryAt) return;
        if (now >= nextCheck) {
            nextCheck = now + 1500;
            if (!"ready".equals(prerequisite(context))) {
                disconnect();
                retryAt = nextCheck;
                return;
            }
        }
        try {
            if (!binding) {
                binding = true;
                bindDeadline = now + 6000;
                Shizuku.addBinderDeadListener(dead, io);
                Shizuku.bindUserService(args, this);
            }
            IPadOutput target = remote;
            if (target == null) {
                if (now > bindDeadline) fail();
                return;
            }
            int mask = target.update(owner, pad, report, stronger);
            if (mask < 0) { fail(); return; }
            synchronized (this) {
                if (closed || currentPad != pad) return;
                if (mask != active || dispatchedPad != pad)
                    android.util.Log.i("HaptiDeckPad", "Bluetooth queued pad=" + pad + " lanes=" + mask);
                dispatchedPad = pad;
                lastOutput = SystemClock.elapsedRealtime();
                state = active = mask;
            }
        } catch (RemoteException | RuntimeException e) { fail(); }
    }

    private void fail() {
        disconnect();
        if (!closed) state = -1;
        retryAt = SystemClock.elapsedRealtime() + 8000;
    }

    @Override public void onServiceConnected(ComponentName name, IBinder service) {
        io.post(() -> { if (binding && !closed) remote = IPadOutput.Stub.asInterface(service); });
    }
    @Override public void onServiceDisconnected(ComponentName name) {
        io.post(() -> { if (binding) disconnect(); });
    }
    private void disconnect() {
        active = 0;
        if (!closed) state = 0;
        if (!binding) return;
        binding = false;
        Shizuku.removeBinderDeadListener(dead);
        IPadOutput target = remote;
        remote = null;
        try { if (target != null) target.destroy(); } catch (RemoteException | RuntimeException ignored) {}
        try { if (Shizuku.pingBinder()) Shizuku.unbindUserService(args, this, true); }
        catch (RuntimeException ignored) {}
    }
    @Override public synchronized void close() {
        if (closed) return;
        closed = true;
        state = 0;
        io.removeCallbacksAndMessages(null);
        io.post(() -> { disconnect(); thread.quitSafely(); });
    }
}
