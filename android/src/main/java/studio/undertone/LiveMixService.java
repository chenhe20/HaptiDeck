package studio.undertone;

import android.content.Context;
import android.os.Binder;
import android.os.IBinder;
import android.os.ParcelFileDescriptor;
import android.os.RemoteException;
import android.os.SystemClock;
import android.util.Log;
import java.io.IOException;
import java.io.OutputStream;
import java.util.concurrent.atomic.AtomicBoolean;

// Shizuku constructs this object in its own app_process. There is no manifest
// Service, command interpreter, package selector or arbitrary file interface.
@androidx.annotation.Keep
public final class LiveMixService extends ILiveMix.Stub {
  private final Context context;
  private final int app;
  private final AtomicBoolean opened = new AtomicBoolean();
  private volatile boolean stopping;
  private volatile long deadline = SystemClock.elapsedRealtime() + 10000;
  private IBinder client;

  public LiveMixService(Context context) throws Exception {
    if (android.os.Process.myUid() != 2000) throw new SecurityException("Requires shell");
    this.context = context;
    app = context.getPackageManager().getPackageUid(BuildConfig.APPLICATION_ID, 0);
    if (app < android.os.Process.FIRST_APPLICATION_UID) throw new SecurityException();
    // If the sink stalls, the app hangs or a pending bind is cancelled, process
    // death also releases the policy registered with AudioService in Android.
    new Thread(() -> {
      while (SystemClock.elapsedRealtime() < deadline) SystemClock.sleep(100);
      System.exit(0);
    }, "LiveMix timeout").start();
  }

  @Override public ParcelFileDescriptor open(IBinder owner) throws RemoteException {
    if (Binder.getCallingUid() != app || owner == null) throw new SecurityException();
    if (!opened.compareAndSet(false, true) || stopping) throw new IllegalStateException();
    client = owner;
    client.linkToDeath(this::shutdown, 0);
    try {
      ParcelFileDescriptor[] pipe = ParcelFileDescriptor.createPipe();
      new Thread(() -> stream(pipe[1]), "LiveMix PCM").start();
      return pipe[0];
    } catch (IOException e) {
      shutdown();
      throw new IllegalStateException(e);
    }
  }

  private void stream(ParcelFileDescriptor writer) {
    try (OutputStream stream = new ParcelFileDescriptor.AutoCloseOutputStream(writer);
         MediaRoute route = new MediaRoute(context)) {
      if (stopping) return;
      route.start(app, false);
      byte[] pcm = new byte[1920];
      android.os.Process.setThreadPriority(android.os.Process.THREAD_PRIORITY_AUDIO);
      while (!stopping) {
        deadline = SystemClock.elapsedRealtime() + 1500;
        int n = route.sink.read(pcm, 0, pcm.length);
        if (n <= 0 || n % 4 != 0) throw new IOException("Audio read " + n);
        stream.write(pcm, 0, n);
      }
    } catch (Exception e) {
      if (!stopping) Log.w("HaptiDeckFX", "LiveMix route ended: " + e.getClass().getSimpleName());
    } finally {
      System.exit(0);
    }
  }

  private void shutdown() {
    stopping = true;
    deadline = SystemClock.elapsedRealtime() + 400;
  }

  @Override public void destroy() {
    int caller = Binder.getCallingUid();
    if (caller == app || caller == 2000) shutdown();
  }
}
