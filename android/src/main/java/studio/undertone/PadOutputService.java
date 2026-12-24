package studio.undertone;

import android.content.Context;
import android.os.*;
import android.util.Log;

// Separate from LiveMix: controller haptics never require recording or an
// active audio route. Never accept an address, arbitrary HID ID or command.
@androidx.annotation.Keep
public final class PadOutputService extends IPadOutput.Stub {
    private final Context context;
    private final int app;
    private final Handler handler = new Handler(Looper.getMainLooper());
    private IBinder owner;
    private ClassicHid link;
    private boolean stopping;
    private volatile long deadline = SystemClock.elapsedRealtime() + 8000;

    public PadOutputService(Context context) throws Exception {
        if (android.os.Process.myUid() != 2000) throw new SecurityException("Requires shell");
        this.context = context;
        app = context.getPackageManager().getPackageUid(BuildConfig.APPLICATION_ID, 0);
        if (app < android.os.Process.FIRST_APPLICATION_UID) throw new SecurityException();
        handler.postDelayed(this::watch, 200);
    }

    private void watch() {
        if (SystemClock.elapsedRealtime() >= deadline) stop();
        else handler.postDelayed(this::watch, 100);
    }

    @Override public synchronized int update(IBinder token, int pad, byte[] effects, int louder)
            throws RemoteException {
        if (Binder.getCallingUid() != app || token == null || (owner != null && owner != token))
            throw new SecurityException();
        if (stopping) return -1;
        boolean sony = pad == 0;
        if ((!sony && pad != 3 && pad != 4) || effects == null ||
                effects.length != (sony ? 48 : 10) || effects[0] != (sony ? 2 : 16))
            throw new IllegalArgumentException("Invalid controller frame");
        if (owner == null) {
            token.linkToDeath(() -> handler.post(this::stop), 0);
            owner = token;
        }
        long identity = Binder.clearCallingIdentity();
        try {
            if (link == null) link = new ClassicHid(context);
            int mask = link.update(pad, effects, louder);
            deadline = SystemClock.elapsedRealtime() + 600;
            return mask;
        } catch (Exception | LinkageError e) {
            Log.w("HaptiDeckPad", "Bluetooth output unavailable: " + e.getClass().getSimpleName());
            handler.post(this::stop);
            return -1;
        } finally {
            Binder.restoreCallingIdentity(identity);
        }
    }
    private synchronized void stop() {
        if (stopping) return;
        stopping = true;
        try { if (link != null) link.close(); }
        finally { System.exit(0); }
    }
    @Override public void destroy() {
        int caller = Binder.getCallingUid();
        if (caller == app || caller == 2000) handler.post(this::stop);
    }
}
