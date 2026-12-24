import android.content.Context;
import android.media.*;
import android.os.Looper;
import android.os.SystemClock;
import java.io.*;
import studio.undertone.MediaRoute;

public final class Route extends MediaRoute {
    private static Context systemContext() throws Exception {
        Class<?> thread = Class.forName("android.app.ActivityThread");
        Object runtime = thread.getMethod("systemMain").invoke(null);
        return (Context) thread.getMethod("getSystemContext").invoke(runtime);
    }

    Route() throws Exception { super(systemContext()); }

    void test() throws Exception {
        AudioTrack.Builder b = new AudioTrack.Builder()
          .setAudioAttributes(new AudioAttributes.Builder().setUsage(AudioAttributes.USAGE_MEDIA).build())
          .setAudioFormat(new AudioFormat.Builder().setSampleRate(48000)
          .setEncoding(AudioFormat.ENCODING_PCM_16BIT).setChannelMask(AudioFormat.CHANNEL_OUT_STEREO).build())
          .setBufferSizeInBytes(19200);
        call(b, "setContext", Context.class, context);
        AudioTrack track = b.build();
        try {
            track.play();
            short[] data = new short[1920], out = data.clone();
            for (int i=0;i<960;i++) data[2*i]=data[2*i+1]=(short)(450*Math.sin(2*Math.PI*i/48));
            int peak=0;
            for (int j=0;j<30;j++){
                track.write(data,0,data.length,AudioTrack.WRITE_NON_BLOCKING);
                int n=sink.read(out,0,out.length);
                if(n<=0) throw new IllegalStateException("read "+n);
                for(int i=0;i<n;i++)peak=Math.max(peak,Math.abs((int)out[i]));
            }
            System.out.println("test route type="+track.getRoutedDevice().getType()+" submix="+AudioDeviceInfo.TYPE_REMOTE_SUBMIX+" peak="+peak);
        } finally { track.release(); }
    }

    // The write-only provider accepts audio only while a user-authorized session
    // is live. "content" uses Binder on-device. PCM never goes to the adb host.
    private static final String URI = "content://studio.undertone.music.route/pcm";
    private static volatile long deadline;
    private static String state() throws IOException, InterruptedException {
        Process query = new ProcessBuilder("/system/bin/content", "call", "--uri", URI,
                "--method", "state", "--user", "0").redirectErrorStream(true).start();
        String line;
        try (BufferedReader reader = new BufferedReader(new InputStreamReader(query.getInputStream()))) {
            line = reader.readLine();
        }
        // The command stays alive briefly after returning its result. Do not
        // delay the first PCM frame while its Android runtime shuts down.
        if (line == null || !line.contains("route=")) throw new IOException("HaptiDeck provider unavailable");
        return line;
    }
    private void serve() throws Exception {
        String pkg = APP_PACKAGE;
        int app = context.getPackageManager().getPackageUid(pkg, 0);
        android.content.pm.ProviderInfo provider = context.getPackageManager()
                .resolveContentProvider(pkg+".route",0);
        if (app < 10000 || provider == null || !pkg.equals(provider.packageName)
                || app != provider.applicationInfo.uid)
            throw new SecurityException("Unexpected audio provider");
        deadline = SystemClock.elapsedRealtime()+120000;
        Thread watch = new Thread(() -> {
            while (SystemClock.elapsedRealtime() < deadline) SystemClock.sleep(250);
            System.err.println("route timed out");
            try { close(); }
            finally { System.exit(1); }
        });
        watch.setDaemon(true);
        watch.start();
        System.out.println("waiting for HaptiDeck");
        while (!state().contains("route=ready")) SystemClock.sleep(900);
        deadline = SystemClock.elapsedRealtime()+3000;
        Process writer = new ProcessBuilder("/system/bin/content","write","--uri", URI,
            "--user","0").redirectErrorStream(true).start();
        try (OutputStream stream=writer.getOutputStream()) {
            stream.write(new byte[3840]);
            stream.flush();
            while (!state().contains("route=bound")) {
                if (!writer.isAlive()) throw new IOException("No audio session");
                SystemClock.sleep(30);
            }
            start(app,false);
            System.out.println("route active");
            byte[] pcm=new byte[1920];
            android.os.Process.setThreadPriority(android.os.Process.THREAD_PRIORITY_AUDIO);
            long count=0;
            while (true) {
                int n=sink.read(pcm,0,pcm.length);
                if (n<=0 || n%4!=0) throw new IOException("audio read "+n);
                try { stream.write(pcm,0,n); stream.flush(); }
                catch (IOException closed) { break; }
                deadline=SystemClock.elapsedRealtime()+1500;
                if (++count==100) System.out.println("audio pipe active");
            }
        } catch (IOException e) {
            if (sink==null) throw e;
            System.out.println("audio session ended");
        } finally { writer.destroy(); }
    }
    public static void main(String[] args) throws Exception {
        Looper.prepareMainLooper();
        try (Route r=new Route()) {
            if (args.length==1 && "test".equals(args[0])) { r.start(-1,true); r.test(); }
            else if (args.length==1 && "once".equals(args[0])) r.serve();
            else throw new IllegalArgumentException("expected test or once");
        } catch (Exception e) {
            e.printStackTrace();
            System.exit(1);
        }
        System.exit(0);
    }
}
