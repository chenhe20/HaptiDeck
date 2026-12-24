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
  static { System.loadLibrary("undertone"); }
  static volatile int mode, selected;
  static volatile boolean linked;
  static volatile int[] profile = {54, 1,  1,  80, 1,  1,  1,  1,  0,  3, 0,
                                   55, 32, 94, 67, 72, 68, 78, 72, 45, 0};
  static final int[] meters = new int[5];
  static native int buttons(byte[] data, int lane, float[] axes);
  static volatile boolean noSignal, visualizing, callActive, filterReady;
  static final AtomicInteger events = new AtomicInteger();
  static native byte[] boot(boolean pro);
  static native long create(int rate);
  static native void destroy(long handle);
  static native void process(long handle, short[] data, int frames,
                             boolean local, float level, int taps, int held,
                             float[] axes, boolean light, boolean trigger,
                             float[] stats, byte[] packet, byte[] hd, int mask,
                             byte[] reports, int count, byte[] motors,
                             long time, float[] sensors, int selected,
                             int[] profile, float[] spectrum, float scratch, boolean sessionFx, boolean controlsMusic, int liveSides);
  static volatile int language;
  static boolean english() {
    return language == 2 ||
        (language == 0 &&
         !java.util.Locale.getDefault().getLanguage().equals("zh"));
  }
  static String display(String message) {
    if (!english())
      return message;
    switch (message) {
    case "混音连接中断":
      return "Audio route disconnected";
    case "等待开启":
      return "Paused";
    case "正在连接":
      return "Connecting";
    case "已停止":
      return "Stopped";
    case "手机震动":
      return "Phone vibration";
    case "未检测到可震动手柄":
      return "Waiting for controller";
    case "USB 输出不可用":
      return "USB unavailable";
    case "USB 发送失败":
      return "USB output failed";
    case "启动失败，请重新授权":
      return "Start failed. Renew permission.";
    case "播放失败 · 请选择 32 MB 内双声道 PCM16 WAV":
      return "Playback failed. Choose stereo PCM16 WAV up to 32 MB.";
    case "无法采集 · 请重新授权系统声音":
      return "Renew audio capture permission";
    case "系统音频授权已取消":
      return "Audio capture cancelled";
    case "需要系统音频权限":
      return "Audio permission required";
    case "蓝牙授权已取消":
      return "Bluetooth permission cancelled";
    case "需要附近设备权限":
      return "Nearby devices permission required";
    case "蓝牙搜索需要位置权限":
      return "Location permission required for Bluetooth";
    case "请开启蓝牙后重试":
      return "Turn on Bluetooth and retry";
    case "请允许蓝牙权限后重试":
      return "Allow Bluetooth and retry";
    case "请检查蓝牙开关和权限":
      return "Check Bluetooth permissions";
    case "连接中断 · 请重新长按 SYNC":
      return "Disconnected. Hold SYNC to reconnect.";
    default:
      return message.replace("震动 · 设置 → 蓝牙增强", "Settings → Enhanced Bluetooth")
          .replace("系统未开放震动", "Rumble unavailable")
          .replace("长按顶部 SYNC", "Hold SYNC on top")
          .replace("长按内侧 SYNC", "Hold SYNC on the rail")
          .replace("蓝牙搜索失败", "Bluetooth scan failed");
    }
  }
  static volatile String route = "等待开启";
  static volatile boolean running, local, routed, playerMode, hasSession;
  static volatile boolean fullRequested, fullFailed;
  private volatile LiveLink live;
  static volatile int tilt;
  static volatile int deckFlags, gateRate, charge, gateDepth, sweep;
  static volatile boolean padActive;
  static volatile int padSides;
  static volatile int spread, closingSpeed = -1;
  static volatile float peak, phase, wet, level = .8f;
  static volatile boolean light = true, trigger = true, phone = false;
  static volatile int held;
  static final AtomicInteger taps = new AtomicInteger();
  static volatile float scratch, scratchY;
  static volatile long scratchUntil;
  static volatile float[] axes = new float[6];
  static volatile int progress;
  static final String PAIRED = "studio.undertone.PAIRED";
  private Notification notification;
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
  public IBinder onBind(Intent intent) { return null; }
  @Override
  public int onStartCommand(Intent intent, int flags, int startId) {
    if (intent == null || STOP.equals(intent.getAction())) {
      stopSelf();
      return START_NOT_STICKY;
    }
    if (PAIRED.equals(intent.getAction())) {
      if (worker == null) stopSelf();
      else if (mode != 0)
        startForeground(21, notification,
            getForegroundServiceType() | ServiceInfo.FOREGROUND_SERVICE_TYPE_CONNECTED_DEVICE);
      return START_NOT_STICKY;
    }
    if (worker != null)
      return START_NOT_STICKY;
    local = intent.getBooleanExtra("local", false);
    playerMode = !local && !intent.hasExtra("grant");
    fullRequested = !local && !playerMode && intent.getBooleanExtra("fullmix", false);
    if (fullRequested) fullFailed = false;
    NotificationManager nm = getSystemService(NotificationManager.class);
    nm.createNotificationChannel(
        new NotificationChannel("pulse", english() ? "Haptics" : "音乐触感",
                                NotificationManager.IMPORTANCE_LOW));
    PendingIntent show = PendingIntent.getActivity(
        this, 0, new Intent(this, Main.class), PendingIntent.FLAG_IMMUTABLE);
    PendingIntent end = PendingIntent.getService(
        this, 1, new Intent(this, AudioService.class).setAction(STOP),
        PendingIntent.FLAG_IMMUTABLE);
    notification =
        new Notification.Builder(this, "pulse")
            .setContentTitle("HaptiDeck")
            .setContentText(
                english() ? (local ? "Playing" : "Listening to system audio")
                : local   ? "正在演奏"
                          : "正在分析系统声音")
            .setOngoing(true)
            .setSmallIcon(R.drawable.notification_wave)
            .setContentIntent(show)
            .addAction(new Notification.Action
                           .Builder(null, english() ? "Stop" : "停止", end)
                           .build())
            .build();
    route = "正在连接";
    try {
      startForeground(
          21, notification,
          (mode == 0 ? 0
                     : ServiceInfo.FOREGROUND_SERVICE_TYPE_CONNECTED_DEVICE) |
              (local || playerMode ? ServiceInfo.FOREGROUND_SERVICE_TYPE_MEDIA_PLAYBACK
                     : ServiceInfo.FOREGROUND_SERVICE_TYPE_MEDIA_PROJECTION));
      if (!local && !playerMode) {
        Intent grant = intent.getParcelableExtra("grant");
        projection = getSystemService(MediaProjectionManager.class)
                         .getMediaProjection(Activity.RESULT_OK, grant);
        if (projection == null)
          throw new SecurityException();
        projection.registerCallback(callback, main);
      }
      running = true;
      SwitchRadio radio = mode == 0 ? null : SwitchRadio.open(this, mode == 2);
      if (radio != null) radio.drain(new byte[63 * 16]);
      worker = new Thread(() -> runAudio(intent), "HaptiDeck audio");
      worker.start();
    } catch (RuntimeException error) {
      route = "启动失败，请重新授权";
      stopSelf();
    }
    return START_NOT_STICKY;
  }
  // PCM stereo WAV only. Skip metadata chunks, bound memory for files from
  // content providers.
  static final class Song {
    final ByteBuffer buf;
    int start, rate;
    Song(InputStream input) throws IOException {
      try (InputStream in = input;
           ByteArrayOutputStream out = new ByteArrayOutputStream()) {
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
  private void closeRoute() {
    LiveLink link = live;
    if (link != null) link.close();
    if (BuildConfig.DEBUG) SystemMix.stop();
    routed = false;
  }
  private void releaseProjection() {
    if (projection == null) return;
    projection.unregisterCallback(callback);
    projection.stop();
    projection = null;
  }

  // Remain in the existing foreground session. Never reopen a consent dialog
  // or ask for another projection after a disconnected or failed user service.
  private void fallback() {
    if (quit) return;
    fullRequested = false;
    fullFailed = true;
    live = null;
    releaseProjection();
    playerMode = true;
    noSignal = visualizing = filterReady = false;
    try {
      startForeground(21, notification, ServiceInfo.FOREGROUND_SERVICE_TYPE_MEDIA_PLAYBACK |
          (getForegroundServiceType() & ServiceInfo.FOREGROUND_SERVICE_TYPE_CONNECTED_DEVICE));
      worker = new Thread(() -> runAudio(new Intent()), "HaptiDeck audio");
      worker.start();
      android.util.Log.i("HaptiDeckFX", "LiveMix released, standard mode");
    } catch (RuntimeException e) {
      stopSelf();
    }
  }
  void runAudio(Intent intent) {
    Output out = null;
    PadLink bluetooth = null;
    boolean directPad = false;
    PadSensors sensors = null;
    int activePad = -1;
    long reportAt = 0;
    int peakLevel = 0, pulses = 0;
    java.util.Set<String> allowed = AudioScope.read(this);
    AudioTrack track = null;
    AudioRecord capture = null;
    long handle = 0;
    String error = null;
    try (MusicSpectrum spectrum = new MusicSpectrum(getSystemService(AudioManager.class));
         MusicEffects effects = local || fullRequested ? null : new MusicEffects(this, allowed)) {
      byte[] reports = new byte[63 * 16], motors = new byte[42 * 3];
      float[] motion = {-1, 1, -1, 1, -1, 1, -10, -10, -10, -10, 0, 0, 0};
      Song song = local ? new Song(intent.getData() == null
                                       ? getAssets().open("Beat.wav")
                                       : getContentResolver().openInputStream(
                                             intent.getData()))
                        : null;
      int rate = local ? song.rate : 48000, frames = rate / 50;
      android.os.Process.setThreadPriority(
          android.os.Process.THREAD_PRIORITY_AUDIO);
      AudioFormat fmt =
          new AudioFormat.Builder()
              .setEncoding(AudioFormat.ENCODING_PCM_16BIT)
              .setSampleRate(rate)
              .setChannelMask(local ? AudioFormat.CHANNEL_OUT_STEREO
                                    : AudioFormat.CHANNEL_IN_STEREO)
              .build();
      AudioFormat output = new AudioFormat.Builder(fmt)
          .setChannelMask(AudioFormat.CHANNEL_OUT_STEREO).build();
      AudioAttributes.Builder attrs = new AudioAttributes.Builder()
          .setUsage(AudioAttributes.USAGE_MEDIA);
      if (!local) attrs.setAllowedCapturePolicy(AudioAttributes.ALLOW_CAPTURE_BY_NONE);
      track = new AudioTrack.Builder()
                  .setAudioAttributes(attrs.build())
                  .setAudioFormat(output)
                  .setPerformanceMode(AudioTrack.PERFORMANCE_MODE_LOW_LATENCY)
                  .setBufferSizeInBytes(Math.max(frames * 8, AudioTrack.getMinBufferSize(
                      rate, AudioFormat.CHANNEL_OUT_STEREO, AudioFormat.ENCODING_PCM_16BIT)))
                  .build();
      track.play();
      SystemMix.Input mix = null;
      boolean direct = local;
      if (fullRequested) {
        LiveLink link = new LiveLink(this);
        live = link;
        if (quit) { link.close(); return; }
        mix = link.connect(this);
      } else if (!local && !playerMode) {
        AudioPlaybackCaptureConfiguration.Builder builder =
            new AudioPlaybackCaptureConfiguration.Builder(projection)
                .addMatchingUsage(AudioAttributes.USAGE_MEDIA)
                .addMatchingUsage(AudioAttributes.USAGE_GAME)
                .addMatchingUsage(AudioAttributes.USAGE_UNKNOWN);
        AudioScope.configure(this, allowed, builder);
        AudioPlaybackCaptureConfiguration cfg = builder.build();
        capture =
            new AudioRecord.Builder()
                .setAudioFormat(fmt)
                .setAudioPlaybackCaptureConfig(cfg)
                .setBufferSizeInBytes(Math.max(
                    frames * 16, AudioRecord.getMinBufferSize(rate, 12, 2) * 2))
                .build();
        capture.startRecording();
        if (capture.getRecordingState() != AudioRecord.RECORDSTATE_RECORDING)
          throw new IOException();
        if (BuildConfig.DEBUG && !quit && allowed.isEmpty()) SystemMix.enable();
      }
      handle = create(rate);
      short[] data = new short[frames * 2];
      float[] status = new float[30];
      boolean confirmedReturn = false, signal = false;
      long nextReport = 0, lastSignal = SystemClock.elapsedRealtime();
      int changed = 0;
      short[] reference = BuildConfig.DEBUG ? new short[data.length] : null;
      while (!quit) {
        int n = data.length;
        if (!direct && (mix != null || (BuildConfig.DEBUG && (mix = SystemMix.current()) != null))) {
          if (capture != null) capture.release();
          capture = null;
          track.pause();
          track.flush();
          track.play();
          direct = true;
        }
        if (local)
          song.fill(data);
        else if (mix != null) {
          mix.read(data);
          if (!routed) {
            android.util.Log.i("HaptiDeckFX", "exclusive route");
            routed = true;
          }
          if (BuildConfig.DEBUG) System.arraycopy(data, 0, reference, 0, n);
        } else if (playerMode) {
          // Clocked by the instrument output track. Never feed that output
          // back into the remix as if it were samples from the music player.
          java.util.Arrays.fill(data, (short)0);
        } else {
          n = capture.read(data, 0, n, AudioRecord.READ_BLOCKING);
          if (n <= 0)
            throw new IOException();
        }
        long time = SystemClock.elapsedRealtime();
        if (!local) {
          for (int j = 0; j < n; j++) {
            if (Math.abs((int)data[j]) > 8) {
              lastSignal = time;
              break;
            }
          }
          boolean silent = playerMode || time - lastSignal >= 1100;
          if (silent != noSignal) {
            noSignal = silent;
            android.util.Log.i("HaptiDeckFX", playerMode ? "player session mode" :
                silent ? "no media signal" : "media signal restored");
          }
        }
        int session = effects == null ? 0 : effects.session;
        hasSession = session > 0;
        if (noSignal && !direct) {
          boolean active = spectrum.read(time, session, allowed.isEmpty(), profile[16]*.01f);
          if (active != visualizing)
            android.util.Log.i("HaptiDeckFX", active ? "spectrum active" : "spectrum idle");
          visualizing = active;
          callActive = spectrum.inCall;
        } else {
          spectrum.close();
          visualizing = callActive = false;
        }
        // Keep the playback clock, mixer history and projection alive across
        // controller changes. Only replace the pad-specific resources.
        int pad = selected;
        boolean ble = pad == 1 || pad == 2;
        if (pad != activePad) {
          if (out != null) out.close();
          if (sensors != null) sensors.close();
          directPad = false;
          activePad = pad;
          // JNI writes all transport buffers even while BLE is still pairing.
          out = new Output(this, phone);
          sensors = !ble && Build.VERSION.SDK_INT >= 31 ? new PadSensors() : null;
          motion = new float[]{-1, 1, -1, 1, -1, 1, -10, -10, -10, -10, 0, 0, 0};
        }
        boolean enhanced = !ble && PadLink.enabled && out.wire == null;
        if (enhanced && bluetooth == null) bluetooth = new PadLink(this);
        if (!enhanced && bluetooth != null) {
          bluetooth.close();
          bluetooth = null;
        }
        SwitchRadio radio = ble ? SwitchRadio.current() : null;
        if (sensors != null)
          sensors.read(motion, time);
        float drag = pad == 0 && time < scratchUntil ? scratch : 0;
        motion[12]=pad==0 && time<scratchUntil ? scratchY : 0;
        boolean canFilter = !direct && noSignal && profile[4] != 0 &&
            (ble ? radio != null && radio.mask != 0 : padActive);
        boolean allowOutput = playerMode && !callActive && visualizing && allowed.isEmpty();
        filterReady = canFilter && effects != null && effects.ready && (session > 0 || allowOutput);
        process(handle, data, n / 2, direct, level, taps.getAndSet(0), held,
                axes, light, trigger, status, out.packet, out.hd,
                radio == null ? (ble ? 0 : -1) : radio.mask, reports,
                radio == null ? 0 : radio.drain(reports), motors, time, motion,
                pad, profile, visualizing ? spectrum.levels : null, drag,
                playerMode, filterReady, padSides);
        if (effects != null)
          effects.controls(status, time, canFilter ? profile[12] * .01f : 0, allowOutput);
        int flags=(int)status[25];
        if (BuildConfig.DEBUG && deckFlags!=flags && flags!=0)
          android.util.Log.d("HaptiDeckFX","deck flags="+flags+" rate="+(int)status[26]);
        deckFlags=flags;
        gateRate=(int)status[26];
        charge=(int)status[27];
        gateDepth=Math.round(status[28]*100);
        sweep=(int)status[29];
        // In parallel mode capture sets the pace. Direct mode must render every frame.
        if (quit) break;
        int written = track.write(data, 0, n, direct || playerMode ? AudioTrack.WRITE_BLOCKING
                                                    : AudioTrack.WRITE_NON_BLOCKING);
        if (written < 0 || (direct && written != n))
          throw new IOException();
        if (BuildConfig.DEBUG && mix != null) {
          if (!signal && status[0] > .01f) {
            signal = true;
            android.util.Log.i("HaptiDeckFX","music detected on exclusive route");
          }
          if (status[4] > .05f) {
            for (int i = 0; i < written; i++) {
              if (Math.abs(data[i] - reference[i]) > 128) { changed++; break; }
            }
          }
          if (time >= nextReport && changed > 0) {
            android.util.Log.i("HaptiDeckFX","remixed blocks=" + changed +
                " underruns=" + track.getUnderrunCount());
            nextReport = time + 5000;
            changed = 0;
          }
        } else if (BuildConfig.DEBUG && !local && !confirmedReturn && status[4] > .05f) {
          for (int i = 0; i < written; i++) {
            if (Math.abs((int)data[i]) > 128) {
              android.util.Log.i("HaptiDeckFX", "DJ return active, samples=" + written);
              confirmedReturn = true;
              break;
            }
          }
        }
        if (quit)
          break;
        if (pad != selected) continue;
        if (radio != null) {
          radio.send(motors);
          route = radio.label();
          linked = radio.mask != 0;
        } else if (!ble) {
          int targets = bluetooth == null ? 0 : bluetooth.offer(pad, out, status, time);
          if (targets != 0) {
            if (!directPad) out.close();
            directPad = true;
            linked = true;
            route = pad == 0 ? "DualSense" : pad == 3 ? "Switch Pro" :
                targets == 3 ? "Joy-Con L + R" : targets == 1 ? "Joy-Con L" : "Joy-Con R";
          } else {
            if (directPad) {
              out = new Output(this, phone);
              directPad = false;
            }
            out.send(status);
            linked = out.wire != null || out.left != null && !out.name.equals("手机震动");
          }
        } else linked = false;
        if (BuildConfig.DEBUG) {
          peakLevel = Math.max(peakLevel, (int)(status[0] * 1000));
          if ((status[2] >= 12 || status[3] >= 12) && linked) pulses++;
          if (time >= reportAt) {
            if (peakLevel != 0 || pulses != 0)
              android.util.Log.d("HaptiDeckFX", "wave peak=" + peakLevel + " motor blocks=" + pulses +
                  " linked=" + linked + " spectrum=" + visualizing);
            reportAt = time + 2000;
            peakLevel = pulses = 0;
          }
        }
        int width = Math.round(status[12] * 100);
        int speed = status[13] >= 0 ? (int)(status[13] * 100) : -1;
        if (width > 32 && spread <= 32) android.util.Log.i("HaptiDeckFX","field open");
        if (speed >= 0 && closingSpeed < 0) android.util.Log.i("HaptiDeckFX","field return " + speed);
        tilt = Math.round(status[17]*100);
        spread = width;
        closingSpeed = speed;
        meters[0] = (int)(status[0] * 1000);
        meters[1] = (int)(status[5] * 1000);
        meters[2] = (int)(status[6] * 1000);
        meters[3] = (int)(status[1] * 1000);
        meters[4] = (int)(status[4] * 1000);
        // Button edges and sticks reach the UI even without an audio session.
        int mask = (int)status[7] & ~((1 << 19) - 1);
        if (BuildConfig.DEBUG && (mask & (1 << 21)) != 0)
          android.util.Log.d("HaptiDeckInput","platter swipe");
        if (mask != 0)
          events.getAndUpdate(x -> x | mask);
        peak = status[0];
        phase = status[1];
        wet = status[4];
        progress++;
      }
    } catch (IOException | RuntimeException e) {
      if (BuildConfig.DEBUG && !quit) android.util.Log.w("HaptiDeckFX", "Audio stopped: " + e.getClass().getSimpleName());
      if (!quit)
        error = routed ? "混音连接中断" : local ? "播放失败 · 请选择 32 MB 内双声道 PCM16 WAV"
                      : "无法采集 · 请重新授权系统声音";
    } finally {
      if (bluetooth != null) bluetooth.close();
      if (out != null) out.close();
      if (sensors != null) sensors.close();
      if (!quit) closeRoute();
      if (handle != 0)
        destroy(handle);
      if (track != null)
        track.release();
      if (capture != null)
        capture.release();
      if (!quit && fullRequested) {
        main.post(this::fallback);
      } else if (!quit) {
        route = error;
        main.post(this::stopSelf);
      }
    }
  }
  @Override
  public void onDestroy() {
    quit = true;
    closeRoute();
    releaseProjection();
    fullRequested = false;
    if (worker != null)
      try {
        worker.join(400);
      } catch (InterruptedException ignored) {
        Thread.currentThread().interrupt();
      }
    running = false;
    SwitchRadio.playbackStopped();
    linked = false;
    events.set(0);
    hasSession = playerMode = noSignal = visualizing = callActive = filterReady = false;
    java.util.Arrays.fill(meters, 0);
    held = 0;
    taps.set(0);
    tilt = deckFlags = gateRate = charge = gateDepth = sweep = 0;
    scratchUntil = 0;
    axes = new float[6];
    spread = 0;
    closingSpeed = -1;
    peak = phase = wet = 0;
    if (!route.contains("失败") && !route.contains("无法") && !route.contains("中断"))
      route = "已停止";
    stopForeground(STOP_FOREGROUND_REMOVE);
    super.onDestroy();
  }
}
