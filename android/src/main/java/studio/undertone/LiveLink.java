package studio.undertone;

import android.content.*;
import android.content.pm.PackageManager;
import android.os.*;
import java.io.IOException;
import java.util.concurrent.CountDownLatch;
import java.util.concurrent.TimeUnit;
import rikka.shizuku.Shizuku;

// One binding per explicit system-audio grant. Binder carries only control
// messages and the read end of the pipe, never a transaction per audio block.
final class LiveLink implements ServiceConnection, AutoCloseable {
  static final String MANAGER = "moe.shizuku.privileged.api";
  static final int REQUEST = 42;

  static String shizuku(Context context) {
    if (Build.VERSION.SDK_INT < 33 || !context.getSystemService(UserManager.class).isSystemUser())
      return "unavailable";
    try {
      context.getPackageManager().getApplicationInfo(MANAGER, 0);
      if (!Shizuku.pingBinder()) return "start";
      if (Shizuku.getVersion() < 13 || Shizuku.getUid() != 2000) return "unavailable";
      if (Shizuku.checkSelfPermission() != PackageManager.PERMISSION_GRANTED) return "allow";
      return "ready";
    } catch (PackageManager.NameNotFoundException e) {
      return "install";
    } catch (RuntimeException e) {
      return "unavailable";
    }
  }
  static String prerequisite(Context context) {
    String status = shizuku(context);
    if (!"ready".equals(status)) return status;
    try {
      if (Shizuku.checkRemotePermission("android.permission.MODIFY_AUDIO_ROUTING")
          != PackageManager.PERMISSION_GRANTED) return "unavailable";
      return AudioScope.read(context).isEmpty() ? "ready" : "scope";
    } catch (RuntimeException e) {
      return "unavailable";
    }
  }

  private final Shizuku.UserServiceArgs args;
  private final CountDownLatch bound = new CountDownLatch(1);
  private final Binder owner = new Binder();
  private final Shizuku.OnBinderDeadListener dead = this::close;
  private volatile ILiveMix remote;
  private boolean closed, requested;
  private SystemMix.Input input;

  LiveLink(Context context) {
    args = new Shizuku.UserServiceArgs(new ComponentName(context, LiveMixService.class))
        .daemon(false).processNameSuffix("livemix").tag("livemix").version(BuildConfig.VERSION_CODE);
  }

  SystemMix.Input connect(Context context) throws IOException {
    if (!"ready".equals(prerequisite(context))) throw new IOException("Missing authorization");
    synchronized (this) {
      if (closed) throw new IOException("Cancelled");
      Shizuku.addBinderDeadListener(dead);
      requested = true;
      Shizuku.bindUserService(args, this);
    }
    try {
      if (!bound.await(6, TimeUnit.SECONDS) || remote == null) throw new IOException("No service");
      ParcelFileDescriptor reader = remote.open(owner);
      synchronized (this) {
        if (closed) {
          reader.close();
          throw new IOException("Disconnected");
        }
        return input = new SystemMix.Input(reader);
      }
    } catch (InterruptedException e) {
      Thread.currentThread().interrupt();
      throw new IOException(e);
    } catch (RemoteException e) {
      throw new IOException(e);
    }
  }

  @Override public synchronized void onServiceConnected(ComponentName name, IBinder service) {
    if (closed) return;
    remote = ILiveMix.Stub.asInterface(service);
    bound.countDown();
  }
  @Override public void onServiceDisconnected(ComponentName name) { close(); }

  @Override public synchronized void close() {
    if (closed) return;
    closed = true;
    bound.countDown();
    if (input != null) try { input.close(); } catch (IOException ignored) {}
    if (!requested) return;
    Shizuku.removeBinderDeadListener(dead);
    try {
      if (remote != null) remote.destroy();
    } catch (RemoteException | RuntimeException ignored) {}
    try {
      if (Shizuku.pingBinder()) Shizuku.unbindUserService(args, this, true);
    } catch (RuntimeException ignored) {}
  }
}
