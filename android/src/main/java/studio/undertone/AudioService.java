package studio.undertone;

import android.app.*;
import android.content.*;
import android.content.pm.ServiceInfo;
import android.media.*;
import android.media.projection.*;
import android.os.*;
import java.io.*;
import java.nio.*;
import java.util.concurrent.atomic.AtomicInteger;

public class AudioService extends Service {
    static {
        System.loadLibrary("undertone");
    }
    static volatile int mode;
    static native byte[] boot(boolean pro);
    static native long create(int rate);
    static native void destroy(long handle);
    static native void process(long handle, short[] data, int frames, boolean local, float level, int taps,
        int held, float[] axes, boolean light, boolean trigger, float[] stats, byte[] packet, byte[] hd,
        int mask,byte[] reports,int count,byte[] motors,long time,float[] sensors);
    static volatile String route = "等待开启";
    static volatile boolean running, local;
    static volatile float peak, phase, wet, level = .8f;
    static volatile boolean light = true, trigger = true, phone = false;
    static volatile int held;
    static final AtomicInteger taps = new AtomicInteger();
    static volatile float[] axes = new float[6];
    static volatile int progress;
    static final String STOP = "studio.undertone.STOP";
    final Handler main = new Handler(Looper.getMainLooper());
    volatile boolean quit = false;
    Thread worker;
    MediaProjection projection;
    final MediaProjection.Callback callback = new MediaProjection.Callback() {
        @Override
        public void onStop() {
            stopSelf();
        }
    };
    public IBinder onBind(Intent intent) {
        return null;
    }
    @Override
    public int onStartCommand(Intent intent, int flags, int startId) {
        if (intent == null || STOP.equals(intent.getAction())) {
            stopSelf();
            return START_NOT_STICKY;
        }
        if (worker != null)
            return START_NOT_STICKY;
        local = intent.getBooleanExtra("local", false);
        NotificationManager nm = getSystemService(NotificationManager.class);
        nm.createNotificationChannel(
            new NotificationChannel("pulse", "音乐触感", NotificationManager.IMPORTANCE_LOW));
        PendingIntent show =
            PendingIntent.getActivity(this, 0, new Intent(this, Main.class), PendingIntent.FLAG_IMMUTABLE);
        PendingIntent end = PendingIntent.getService(
            this, 1, new Intent(this, AudioService.class).setAction(STOP), PendingIntent.FLAG_IMMUTABLE);
        Notification n = new Notification.Builder(this, "pulse")
                             .setContentTitle("HaptiDeck")
                             .setContentText(local ? "正在演奏" : "正在分析系统声音")
                             .setOngoing(true)
                             .setSmallIcon(R.drawable.notification_wave)
                             .setContentIntent(show)
                             .addAction(new Notification.Action.Builder(null, "停止", end).build())
                             .build();
        route = "正在连接";
        try {
            startForeground(21, n, (mode==0 ? 0:ServiceInfo.FOREGROUND_SERVICE_TYPE_CONNECTED_DEVICE) |
                (local ? ServiceInfo.FOREGROUND_SERVICE_TYPE_MEDIA_PLAYBACK
                      : ServiceInfo.FOREGROUND_SERVICE_TYPE_MEDIA_PROJECTION));
            if (!local) {
                Intent grant = intent.getParcelableExtra("grant");
                projection = getSystemService(MediaProjectionManager.class)
                                 .getMediaProjection(Activity.RESULT_OK, grant);
                if (projection == null)
                    throw new SecurityException();
                projection.registerCallback(callback, main);
            }
            running = true;
            worker = new Thread(() -> runAudio(intent), "HaptiDeck audio");
            worker.start();
        } catch (RuntimeException error) {
            route = "启动失败，请重新授权";
            stopSelf();
        }
        return START_NOT_STICKY;
    }
    // PCM stereo WAV only. Skip metadata chunks, bound memory for files from content providers.
    static final class Song {
        final ByteBuffer buf;
        int start, rate;
        Song(InputStream input) throws IOException {
            try (InputStream in = input; ByteArrayOutputStream out = new ByteArrayOutputStream()) {
                byte[] chunk = new byte[16384];
                int n;
                while ((n = in.read(chunk)) != -1) {
                    if (out.size() + n > 32 * 1024 * 1024)
                        throw new IOException();
                    out.write(chunk, 0, n);
                }
                buf = ByteBuffer.wrap(out.toByteArray()).order(ByteOrder.LITTLE_ENDIAN);
            }
            if (buf.getInt() != 0x46464952 || buf.getInt(8) != 0x45564157)
                throw new IOException();
            buf.position(12);
            while (buf.remaining() >= 8) {
                int id = buf.getInt(), len = buf.getInt(), pos = buf.position();
                if (len < 0 || len > buf.remaining())
                    throw new IOException();
                if (id == 0x20746d66 && len >= 16) {
                    if (buf.getShort() != 1 || buf.getShort() != 2)
                        throw new IOException();
                    rate = buf.getInt();
                    if (rate < 16000 || rate > 96000 || buf.getShort(pos + 14) != 16)
                        throw new IOException();
                }
                if (id == 0x61746164 && rate > 0 && len >= 4) {
                    start = pos;
                    buf.limit(start + len / 4 * 4);
                    return;
                }
                buf.position(pos + len + (len % 2));
            }
            throw new IOException();
        }
        void fill(short[] samples) {
            for (int i = 0; i < samples.length; i++) {
                if (buf.remaining() < 2)
                    buf.position(start);
                samples[i] = buf.getShort();
            }
        }
    }
    void runAudio(Intent intent) {
        AudioTrack track = null;
        AudioRecord capture = null;
        long handle = 0;
        String error = null;
        try (Output out = new Output(this, phone);
             SwitchRadio radio=mode==0 ? null:new SwitchRadio(this,mode==2);
             PadSensors sensors=mode==0 && Build.VERSION.SDK_INT>=31 ? new PadSensors():null) {
            byte[] reports=new byte[63*16],motors=new byte[42*3];
            float[] motion=new float[6];
            Song song = local
                ? new Song(intent.getData() == null ? getAssets().open("Beat.wav")
                                                    : getContentResolver().openInputStream(intent.getData()))
                : null;
            int rate = local ? song.rate : 48000, frames = rate / 50;
            android.os.Process.setThreadPriority(android.os.Process.THREAD_PRIORITY_AUDIO);
            AudioFormat fmt =
                new AudioFormat.Builder()
                    .setEncoding(AudioFormat.ENCODING_PCM_16BIT)
                    .setSampleRate(rate)
                    .setChannelMask(local ? AudioFormat.CHANNEL_OUT_STEREO : AudioFormat.CHANNEL_IN_STEREO)
                    .build();
            if (local) {
                track =
                    new AudioTrack.Builder()
                        .setAudioAttributes(
                            new AudioAttributes.Builder().setUsage(AudioAttributes.USAGE_MEDIA).build())
                        .setAudioFormat(fmt)
                        .setBufferSizeInBytes(Math.max(frames * 8, AudioTrack.getMinBufferSize(rate, 12, 2)))
                        .build();
                track.play();
            } else {
                AudioPlaybackCaptureConfiguration cfg =
                    new AudioPlaybackCaptureConfiguration.Builder(projection)
                        .addMatchingUsage(AudioAttributes.USAGE_MEDIA)
                        .addMatchingUsage(AudioAttributes.USAGE_GAME)
                        .addMatchingUsage(AudioAttributes.USAGE_UNKNOWN)
                        .build();
                capture = new AudioRecord.Builder()
                              .setAudioFormat(fmt)
                              .setAudioPlaybackCaptureConfig(cfg)
                              .setBufferSizeInBytes(
                                  Math.max(frames * 16, AudioRecord.getMinBufferSize(rate, 12, 2) * 2))
                              .build();
                capture.startRecording();
                if (capture.getRecordingState() != AudioRecord.RECORDSTATE_RECORDING)
                    throw new IOException();
            }
            handle = create(rate);
            short[] data = new short[frames * 2];
            float[] status = new float[5];
            while (!quit) {
                int n = data.length;
                if (local)
                    song.fill(data);
                else {
                    n = capture.read(data, 0, n, AudioRecord.READ_BLOCKING);
                    if (n <= 0)
                        throw new IOException();
                }
                long time=SystemClock.elapsedRealtime();
                if(sensors!=null)sensors.read(motion,time);
                process(handle, data, n / 2, local, level, taps.getAndSet(0), held, axes, light, trigger,
                    status, out.packet, out.hd, radio==null ? -1:radio.mask,reports,
                    radio==null ? 0:radio.drain(reports),motors,time,motion);
                if (local && track.write(data, 0, n, AudioTrack.WRITE_BLOCKING) != n)
                    throw new IOException();
                if (quit)
                    break;
                if(radio==null)out.send(status);
                else {radio.send(motors);route=radio.label();}
                peak = status[0];
                phase = status[1];
                wet = status[4];
                progress++;
            }
        } catch (IOException | RuntimeException e) {
            if (!quit)
                error =
                    local ? "播放失败 · 请选择 32 MB 内双声道 PCM16 WAV" : "无法采集 · 请重新授权系统声音";
        } finally {
            if (handle != 0)
                destroy(handle);
            if (track != null)
                track.release();
            if (capture != null)
                capture.release();
            if (!quit) {
                route = error;
                main.post(this::stopSelf);
            }
        }
    }
    @Override
    public void onDestroy() {
        quit = true;
        if (projection != null) {
            projection.unregisterCallback(callback);
            projection.stop();
        }
        if (worker != null)
            try {
                worker.join(400);
            } catch (InterruptedException ignored) {
                Thread.currentThread().interrupt();
            }
        running = false;
        peak = phase = wet = 0;
        if (!route.contains("失败") && !route.contains("无法"))
            route = "已停止";
        stopForeground(STOP_FOREGROUND_REMOVE);
        super.onDestroy();
    }
}
