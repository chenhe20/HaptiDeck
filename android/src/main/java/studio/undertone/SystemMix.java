package studio.undertone;

import android.content.*;
import android.database.Cursor;
import android.net.Uri;
import android.os.*;
import android.system.*;
import java.io.*;
import java.nio.*;

// Write-only, shell-only PCM pipe for the optional on-device routing helper.
// Each MediaProjection session must explicitly enable its own single consumer.
public final class SystemMix extends ContentProvider {
  static final class Input implements Closeable {
    private final ParcelFileDescriptor fd;
    private final DataInputStream stream;
    private final byte[] pcm = new byte[3840];
    private final ShortBuffer samples = ByteBuffer.wrap(pcm).order(ByteOrder.LITTLE_ENDIAN).asShortBuffer();
    private final StructPollfd[] poll = {new StructPollfd()};
    Input(ParcelFileDescriptor reader) {
      fd = reader;
      stream = new DataInputStream(new ParcelFileDescriptor.AutoCloseInputStream(fd));
      poll[0].fd = fd.getFileDescriptor();
      poll[0].events = (short)OsConstants.POLLIN;
    }
    void read(short[] block) throws IOException {
      int pos = 0;
      try {
        while (pos < block.length * 2) {
          if (Os.poll(poll, 1000) <= 0) throw new IOException("Mix timeout");
          int count = stream.read(pcm, pos, block.length*2-pos);
          if (count < 1) throw new EOFException();
          pos += count;
        }
      } catch (ErrnoException e) { throw new IOException(e); }
      samples.rewind();
      samples.get(block);
    }
    public void close() throws IOException { stream.close(); }
  }
  private static boolean accepting;
  private static volatile Input pipe;
  static synchronized void enable() { accepting = true; }
  static synchronized void stop() {
    accepting = false;
    if (pipe != null) {
      try { pipe.close(); } catch (IOException ignored) {}
      pipe = null;
    }
  }
  static Input current() { return pipe; }
  private static void checkShell() {
    if (Binder.getCallingUid() != 2000) throw new SecurityException("ADB only");
  }
  @Override public boolean onCreate() { return true; }
  @Override public Bundle call(String method, String arg, Bundle extras) {
    checkShell();
    if (!"state".equals(method)) throw new IllegalArgumentException();
    synchronized (SystemMix.class) {
      Bundle result = new Bundle();
      result.putString("route", pipe != null ? "bound" : accepting ? "ready" : "idle");
      return result;
    }
  }
  @Override public ParcelFileDescriptor openFile(Uri uri, String mode) throws FileNotFoundException {
    checkShell();
    synchronized (SystemMix.class) {
      if (!accepting || pipe != null || !"w".equals(mode) || !"/pcm".equals(uri.getPath()))
        throw new FileNotFoundException("No active audio session");
      try {
        ParcelFileDescriptor[] pair = ParcelFileDescriptor.createPipe();
        pipe = new Input(pair[0]);
        accepting = false;
        return pair[1];
      } catch (IOException e) { throw new FileNotFoundException("Audio pipe failed"); }
    }
  }
  @Override public String getType(Uri uri) { return null; }
  @Override public Uri insert(Uri u, ContentValues v) { throw new UnsupportedOperationException(); }
  @Override public int update(Uri u, ContentValues v, String w, String[] a) { throw new UnsupportedOperationException(); }
  @Override public int delete(Uri u, String w, String[] a) { throw new UnsupportedOperationException(); }
  @Override public Cursor query(Uri u, String[] p, String w, String[] a, String s) { throw new UnsupportedOperationException(); }
}
