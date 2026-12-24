package studio.undertone;
import static studio.undertone.AudioService.*;

import android.Manifest;
import android.app.*;
import android.content.*;
import android.content.pm.PackageManager;
import android.hardware.usb.*;
import android.media.projection.MediaProjectionManager;
import android.net.Uri;
import android.os.*;
import android.view.*;
import android.webkit.*;
import android.widget.*;
import java.io.*;
import java.util.Arrays;
import org.json.JSONObject;

public class Main extends Activity {
  private WebView panel;
  private final Handler ui = new Handler(Looper.getMainLooper());
  private boolean ready, pendingLocal, waiting, pairing;
  private Uri pendingSong;
  private boolean startOnConnect, resumed, requestCapture;
  private int generation;
  private String config = "";

  public void onCreate(Bundle b) {
    super.onCreate(b);
    if (Build.VERSION.SDK_INT >= 33)
      getOnBackInvokedDispatcher().registerOnBackInvokedCallback(
          android.window.OnBackInvokedDispatcher.PRIORITY_DEFAULT,
          () -> { if (ready) send("back|"); else finish(); });
    panel = new WebView(this);
    panel.setBackgroundColor(0xff18191f);
    FrameLayout root = new FrameLayout(this);
    root.setBackgroundColor(0xff18191f);
    root.setOnApplyWindowInsetsListener((v, insets) -> {
      v.setPadding(insets.getSystemWindowInsetLeft(),
                   insets.getSystemWindowInsetTop(),
                   insets.getSystemWindowInsetRight(),
                   insets.getSystemWindowInsetBottom());
      return insets;
    });
    root.addView(panel);
    setContentView(root);
    WebSettings settings = panel.getSettings();
    settings.setAllowFileAccess(false);
    settings.setAllowContentAccess(false);
    settings.setBlockNetworkLoads(true);
    settings.setJavaScriptEnabled(true);
    panel.setWebViewClient(new WebViewClient() {
      @Override
      public boolean shouldOverrideUrlLoading(WebView view,
                                              WebResourceRequest request) {
        return true;
      }
    });
    panel.addJavascriptInterface(new Object() {
      @JavascriptInterface
      public void send(String command) {
        if (command != null && command.length() < 1024)
          ui.post(() -> {
            if (!isDestroyed() && !isFinishing())
              dispatch(command);
          });
      }
    }, "HaptiDeck");
    configure(getPreferences(MODE_PRIVATE).getString("panel", ""), false);
    if (b != null) {
      requestCapture = b.getBoolean("requestCapture");
      pendingLocal = b.getBoolean("local");
      pendingSong = b.getParcelable("song");
      waiting = b.getBoolean("waiting");
      pairing = b.getBoolean("pairing");
      startOnConnect = b.getBoolean("startOnConnect");
    }
    try (InputStream in = getAssets().open("Panel.html");
         ByteArrayOutputStream out = new ByteArrayOutputStream()) {
      byte[] block = new byte[8192];
      int n;
      while ((n = in.read(block)) > 0)
        out.write(block, 0, n);
      panel.loadData(android.util.Base64.encodeToString(
                         out.toByteArray(), android.util.Base64.NO_WRAP),
                     "text/html; charset=utf-8", "base64");
    } catch (IOException ex) {
      throw new IllegalStateException(ex);
    }
  }
  @Override
  protected void onSaveInstanceState(Bundle state) {
    super.onSaveInstanceState(state);
    state.putBoolean("requestCapture", requestCapture);
    state.putBoolean("local", pendingLocal);
    state.putParcelable("song", pendingSong);
    state.putBoolean("waiting", waiting);
    state.putBoolean("pairing", pairing);
    state.putBoolean("startOnConnect", startOnConnect);
  }
  void send(String data) {
    if (ready && !isDestroyed())
      panel.evaluateJavascript("receive(" + JSONObject.quote(data) + ")", null);
  }
  void configure(String text, boolean save) {
    if (text.equals(config))
      return;
    String[] parts = text.split(",");
    if (parts.length != 108)
      return;
    int[] values = new int[108];
    try {
      for (int i = 0; i < values.length; i++) {
        values[i] = Integer.parseInt(parts[i]);
        if (values[i] < 0 || values[i] > 300)
          return;
      }
    } catch (NumberFormatException ex) {
      return;
    }
    if (values[0] > 4 || values[1] > 2 || values[2] > 1)
      return;
    language = values[1];
    if (selected != values[0]) {
      startOnConnect = false;
      resetPad();
      SwitchRadio.release();
      linked = false;
      route = running ? "正在连接" : "等待开启";
      selected = values[0];
      lastLow = -1;
      refreshPad();
    }
    mode = selected == 2 ? 1 : selected == 1 ? 2 : 0;
    phone = values[2] == 1;
    int i = 3 + selected * 21;
    int[] opts = Arrays.copyOfRange(values, i, i + 21);
    level = opts[0] / 100f;
    trigger = opts[1] != 0;
    light = opts[2] != 0;
    profile = opts;
    config = text;
    if (save)
      getPreferences(MODE_PRIVATE).edit().putString("panel", config).apply();
  }
  void dispatch(String s) {
    if (s.startsWith("cfg ")) {
      configure(s.substring(4), true);
      return;
    }
    if (s.matches("art [0-4]")) {
      int id = s.charAt(4) - '0';
      String[] names = {"DualSense", "Pro2", "Joy2", "Pro", "Joy"};
      try (InputStream in = getAssets().open(names[id] + ".png");
           ByteArrayOutputStream out = new ByteArrayOutputStream()) {
        byte[] block = new byte[8192];
        int n;
        while ((n = in.read(block)) > 0) out.write(block, 0, n);
        send("art|" + id + "|" + android.util.Base64.encodeToString(
            out.toByteArray(), android.util.Base64.NO_WRAP));
      } catch (IOException ignored) {} // Text instructions remain available.
      return;
    }
    switch (s) {
    case "scope":
      AudioScope.choose(this, () -> {
        send("scope|" + AudioScope.read(this).size());
        if (running && !local) restart(false, null);
      });
      return;
    case "ready":
      ready = true;
      send("init|" + config + "|" + (running ? 1 : 0));
      send("scope|" + AudioScope.read(this).size());
      publish();
      return;
    case "pair":
      if (mode != 0 && !waiting) {
        waiting = pairing = true;
        begin(false, null);
      }
      return;
    case "unpair":
      startOnConnect = false;
      if (mode != 0) {
        SwitchRadio.release();
        linked = false;
        route = "等待开启";
      }
      return;
    case "stop":
    case "quit":
      startOnConnect = false;
      generation++;
      stopService(new Intent(this, AudioService.class));
      if (s.equals("quit")) { SwitchRadio.release(); finishAndRemoveTask(); }
      return;
    case "hide":
      moveTaskToBack(true);
      return;
    case "bluetooth":
      try {
        startActivity(
            new Intent(android.provider.Settings.ACTION_BLUETOOTH_SETTINGS));
      } catch (ActivityNotFoundException ex) {
        send(english() ? "notice|Bluetooth settings unavailable"
                       : "notice|蓝牙设置不可用");
      }
      return;
    case "file":
      startOnConnect = false;
      startActivityForResult(new Intent(Intent.ACTION_OPEN_DOCUMENT)
                                 .addCategory(Intent.CATEGORY_OPENABLE)
                                 .setType("audio/*"),
                             8);
      return;
    case "capture":
      if (!waiting) {
        requestCapture = true;
        restart(false, null);
      }
      return;
    case "start":
    case "system":
    case "beat":
      restart(s.equals("beat"), null);
      return;
    }
  }
  void restart(boolean song, Uri uri) {
    if (waiting)
      return;
    startOnConnect = pairing = false;
    int id = ++generation;
    if (running)
      stopService(new Intent(this, AudioService.class));
    ui.post(new Runnable() {
      public void run() {
        if (isFinishing() || isDestroyed() || id != generation)
          return;
        if (running) {
          ui.postDelayed(this, 50);
          return;
        }
        waiting = true;
        begin(song, uri);
      }
    });
  }
  @Override
  public void onBackPressed() {
    if (ready)
      send("back|");
    else
      super.onBackPressed();
  }
  @Override
  protected void onDestroy() {
    ui.removeCallbacksAndMessages(null);
    ready = false;
    panel.removeJavascriptInterface("HaptiDeck");
    ((ViewGroup)panel.getParent()).removeView(panel);
    panel.destroy();
    super.onDestroy();
  }
  void begin(boolean song, Uri uri) {
    pendingLocal = song;
    pendingSong = uri;
    if (mode != 0) {
      String[] perms =
          Build.VERSION.SDK_INT >= 31
              ? new String[] {Manifest.permission.BLUETOOTH_SCAN,
                              Manifest.permission.BLUETOOTH_CONNECT}
              : new String[] {Manifest.permission.ACCESS_FINE_LOCATION};
      for (String perm : perms)
        if (checkSelfPermission(perm) != PackageManager.PERMISSION_GRANTED) {
          requestPermissions(perms, 10);
          return;
        }
      authorize();
      return;
    }
    UsbManager mgr = getSystemService(UsbManager.class);
    UsbDevice d = Output.find(mgr);
    if (d != null && !mgr.hasPermission(d)) {
      Intent action =
          new Intent(getPackageName() + ".USB").setPackage(getPackageName());
      BroadcastReceiver granted = new BroadcastReceiver() {
        public void onReceive(Context c, Intent i) {
          unregisterReceiver(this);
          authorize();
        }
      };
      if (Build.VERSION.SDK_INT >= 33)
        registerReceiver(granted, new IntentFilter(action.getAction()),
                         RECEIVER_NOT_EXPORTED);
      else
        registerReceiver(granted, new IntentFilter(action.getAction()));
      mgr.requestPermission(
          d, PendingIntent.getBroadcast(this, 0, action,
                                        PendingIntent.FLAG_IMMUTABLE));
      return;
    }
    authorize();
  }
  void authorize() {
    if (pairing) {
      waiting = pairing = false;
      if (mode != 0) {
        SwitchRadio.open(this, mode == 2);
        startOnConnect = !running;
        if (running)
          startService(new Intent(this, AudioService.class).setAction(AudioService.PAIRED));
        else route = "等待开启";
        publish();
      }
      return;
    }
    if (pendingLocal) {
      Intent i = new Intent(this, AudioService.class).putExtra("local", true);
      if (pendingSong != null)
        i.setData(pendingSong);
      waiting = false;
      startForegroundService(i);
      return;
    }
    if (checkSelfPermission(Manifest.permission.RECORD_AUDIO) !=
        PackageManager.PERMISSION_GRANTED) {
      String[] permissions =
          Build.VERSION.SDK_INT >= 33
              ? new String[] {Manifest.permission.RECORD_AUDIO,
                              Manifest.permission.POST_NOTIFICATIONS}
              : new String[] {Manifest.permission.RECORD_AUDIO};
      requestPermissions(permissions, 7);
      return;
    }
    if (!requestCapture) {
      waiting = false;
      send("page|main");
      startForegroundService(new Intent(this, AudioService.class));
      return;
    }
    requestCapture = false;
    startActivityForResult(getSystemService(MediaProjectionManager.class)
                               .createScreenCaptureIntent(),
                           9);
  }
  public void onRequestPermissionsResult(int code, String[] names,
                                         int[] grants) {
    if (code == 10) {
      if (grants.length == 0) {
        waiting = false;
        route = "蓝牙授权已取消";
        return;
      }
      for (int result : grants)
        if (result != PackageManager.PERMISSION_GRANTED) {
          waiting = false;
          route = Build.VERSION.SDK_INT >= 31 ? "需要附近设备权限"
                                              : "蓝牙搜索需要位置权限";
          return;
        }
      authorize();
      return;
    }
    if (code == 7 && grants.length > 0 &&
        grants[0] == PackageManager.PERMISSION_GRANTED)
      authorize();
    else {
      waiting = false;
      requestCapture = false;
      route = "需要系统音频权限";
    }
  }
  protected void onActivityResult(int request, int result, Intent data) {
    waiting = false;
    if (result != RESULT_OK || data == null) {
      if (request == 9) {
        send("notice|" + display("系统音频授权已取消"));
        restart(false, null);
      }
      return;
    }
    if (request == 8)
      restart(true, data.getData());
    if (request == 9) {
      send("page|main");
      startForegroundService(
          new Intent(this, AudioService.class).putExtra("grant", data));
    }
  }
  void publish() {
    if (!ready)
      return;
    SwitchRadio radio = mode != 0 ? SwitchRadio.current() : null;
    int mask = radio == null ? 0 : radio.mask;
    long now = SystemClock.elapsedRealtime();
    if (selected == 0 && padPresent && now >= nextBattery) refreshBattery();
    if (now >= batteryExpiry) lastLow = -1;
    // Consume the user's connection request once. A denial, reconnect or second
    // Joy-Con must never re-open the system consent dialog.
    if (startOnConnect && resumed && mask != 0 && !running && !waiting)
      restart(false, null);
    String label = radio == null || (!running && route != null &&
        (route.contains("权限") || route.contains("取消") || route.contains("失败") ||
         route.contains("无法") || route.contains("中断"))) ? route : radio.label();
    if (radio == null && !running && padPresent && ("等待开启".equals(route) || "已停止".equals(route)))
      label = english() ? "Connected" : "已连接";
    if (routed && running) label += english() ? " · Live mix" : " · 混音";
    StringBuilder msg = new StringBuilder("frame|")
                            .append(running ? 1 : 0)
                            .append(',')
                            .append(local && running ? 1 : 0)
                            .append(',')
                            .append(radio != null ? (mask != 0 ? 1 : 0) : (padPresent || running && linked ? 1 : 0));
    for (int v : meters)
      msg.append(',').append(v);
    int buttons = (radio == null ? preview : radio.preview).poll(sticks);
    int moved = (Math.max(Math.abs(sticks[0]), Math.abs(sticks[1])) > 420 ? 1 : 0) |
                (Math.max(Math.abs(sticks[2]), Math.abs(sticks[3])) > 420 ? 2 : 0);
    if (BuildConfig.DEBUG && (buttons != 0 || (moved & ~lastMoved) != 0))
      android.util.Log.d("HaptiDeckInput", "pad=" + selected + " presses=" +
          Integer.bitCount(buttons) + " sticks=" + moved);
    lastMoved = moved;
    msg.append(',').append(buttons | events.getAndSet(0));
    for (int v : sticks)
      msg.append(',').append(v);
    msg.append(',').append(radio != null ? 1 : 0).append(',').append(mask)
       .append(',').append(radio == null ? 0 : radio.connecting)
       .append(',').append(radio == null ? 0 : radio.failed)
       .append(',').append(radio == null ? 0 : radio.waking)
       .append(',').append(spread).append(',').append(closingSpeed)
       .append(',').append(visualizing ? 2 : noSignal ? 1 : 0)
       .append(',').append(routed ? 1 : 0).append(',').append(callActive ? 1 : 0)
       .append(',').append(selected == 0 ? lastLow : -1)
       .append(',').append(filterReady ? 1 : 0)
       .append(',').append(playerMode && running ? 1 : 0)
       .append(',').append(hasSession ? 1 : 0).append(',').append(tilt);
    send(msg.append('|').append(label == null ? "" : display(label).replace('|', ' ')).toString());
  }
  final Runnable refresh = new Runnable() {
    public void run() {
      publish();
      ui.postDelayed(this, running || padPresent || SwitchRadio.current() != null ? 33 : 220);
    }
  };
  protected void onResume() {
    super.onResume();
    resumed = true;
    refreshPad();
    SwitchRadio active = SwitchRadio.current();
    if (active != null) active.preview.poll(sticks);
    SwitchRadio.foreground(true);
    getSystemService(android.hardware.input.InputManager.class)
        .registerInputDeviceListener(disconnect, ui);
    ui.post(refresh);
  }
  protected void onPause() {
    resumed = false;
    ui.removeCallbacks(refresh);
    resetPad();
    getSystemService(android.hardware.input.InputManager.class)
        .unregisterInputDeviceListener(disconnect);
    SwitchRadio.foreground(false);
    super.onPause();
  }
  private final PadPreview preview = new PadPreview();
  private final int[] sticks = new int[4];
  private boolean padPresent;
  private int keys, hat, lastMoved;
  private void resetPad() {
    keys = hat = held = 0;
    scratchUntil = 0;
    lastTouch = 0;
    axes = new float[6];
    taps.set(0);
    preview.clear(2);
  }
  private int padId = -1, lastLow = -1;
  private long nextBattery, batteryExpiry;
  private void refreshPad() {
    int candidate = -1;
    if (selected == 0 || selected >= 3) {
      for (int id : InputDevice.getDeviceIds())
        if (Output.accept(InputDevice.getDevice(id))) {
          candidate = id;
          break;
        }
    }
    if (candidate != padId && candidate >= 0) lastLow = -1;
    padId = candidate;
    padPresent = padId >= 0;
    if (selected == 0 && padPresent) refreshBattery();
  }
  private void refreshBattery() {
    long time = SystemClock.elapsedRealtime();
    nextBattery = time + 5000;
    if (Build.VERSION.SDK_INT < 31) return;
    try {
      InputDevice pad = InputDevice.getDevice(padId);
      if (pad == null) return;
      android.hardware.BatteryState battery = pad.getBatteryState();
      float charge = battery.getCapacity();
      if (!battery.isPresent() || !(charge >= 0 && charge <= 1)) {
        nextBattery = time + 1000;
        return;
      }
      lastLow = charge <= .15f && battery.getStatus() == BatteryManager.BATTERY_STATUS_DISCHARGING
          ? Math.round(charge * 100) : -1;
      batteryExpiry = time + 120000;
    } catch (RuntimeException ignored) {
      // The OS may remove a low battery controller during this query.
    }
  }
  final android.hardware.input.InputManager.InputDeviceListener disconnect =
      new android.hardware.input.InputManager.InputDeviceListener() {
        public void onInputDeviceRemoved(int id) {
          if (id == padId || selected == 4) resetPad();
          refreshPad();
        }
        public void onInputDeviceAdded(int id) { refreshPad(); }
        public void onInputDeviceChanged(int id) { refreshPad(); }
      };

  private void input() {
    int down = keys | hat;
    int press = down & ~held;
    held = down;
    if (running && press != 0) taps.getAndUpdate(x -> x | press);
    preview.accept(2, down | (axes[4] > .25f ? 1024 : 0) |
                       (axes[5] > .25f ? 2048 : 0), axes);
  }
  private static final int[] IDS = {99,96,97,100,19,22,20,21,102,103,104,105,
                                     109,108,106,107,110};
  @Override public boolean dispatchKeyEvent(KeyEvent e) {
    if (Output.accept(e.getDevice())) {
      for (int i = 0; i < IDS.length; i++) {
        if (IDS[i] != e.getKeyCode()) continue;
        if (e.getAction() == KeyEvent.ACTION_DOWN) keys |= 1 << i;
        else if (e.getAction() == KeyEvent.ACTION_UP) keys &= ~(1 << i);
        input();
        return true;
      }
    }
    return super.dispatchKeyEvent(e);
  }
  private float axis(MotionEvent e, int id, int history) {
    float x = history < 0 ? e.getAxisValue(id) : e.getHistoricalAxisValue(id, history);
    return Math.abs(x) < .12f ? 0 : x;
  }
  private long lastTouch;
  private float previousX;
  private boolean platter(MotionEvent e) {
    if (selected != 0 || !(e.isFromSource(InputDevice.SOURCE_MOUSE) ||
        e.isFromSource(InputDevice.SOURCE_TOUCHPAD) ||
        e.isFromSource(InputDevice.SOURCE_MOUSE_RELATIVE))) return false;
    InputDevice device = e.getDevice();
    if (device == null || device.isVirtual() || device.getVendorId() != 0x054c ||
        (device.getProductId() != 0x0ce6 && device.getProductId() != 0x0df2)) return false;
    int action = e.getActionMasked();
    if (action == MotionEvent.ACTION_BUTTON_PRESS || action == MotionEvent.ACTION_BUTTON_RELEASE ||
        action == MotionEvent.ACTION_CANCEL || action == MotionEvent.ACTION_UP) {
      if (action == MotionEvent.ACTION_BUTTON_PRESS) keys |= 1<<17;
      else keys &= ~(1<<17);
      input();
      scratchUntil = 0;
    }
    if (action == MotionEvent.ACTION_CANCEL || action == MotionEvent.ACTION_UP ||
        action == MotionEvent.ACTION_HOVER_EXIT) {
      lastTouch = 0;
      scratchUntil = 0;
      return true;
    }
    if ((keys & (1<<17)) != 0) return true;
    long time = e.getEventTime();
    float dx = e.getAxisValue(MotionEvent.AXIS_RELATIVE_X);
    if (dx == 0 && e.isFromSource(InputDevice.SOURCE_MOUSE_RELATIVE)) dx = e.getX();
    if (dx == 0 && lastTouch != 0 && time-lastTouch < 90) dx = e.getX()-previousX;
    previousX = e.getX();
    lastTouch = time;
    if ((action == MotionEvent.ACTION_MOVE || action == MotionEvent.ACTION_HOVER_MOVE) &&
        Math.abs(dx) >= 1) {
      scratch = Math.max(-1f,Math.min(1f,dx/(11*getResources().getDisplayMetrics().density)));
      scratchUntil = android.os.SystemClock.elapsedRealtime()+70;
    }
    return true;
  }
  @Override public boolean dispatchTouchEvent(MotionEvent e) {
    return platter(e) || super.dispatchTouchEvent(e);
  }
  @Override public boolean dispatchGenericMotionEvent(MotionEvent e) {
    if (platter(e)) return true;
    InputDevice d = e.getDevice();
    if (!e.isFromSource(InputDevice.SOURCE_JOYSTICK) ||
        e.getActionMasked() != MotionEvent.ACTION_MOVE || !Output.accept(d))
      return super.dispatchGenericMotionEvent(e);
    int kind = Nintendo.kind(d.getVendorId(), d.getProductId());
    boolean alt = d.getMotionRange(MotionEvent.AXIS_RX) != null &&
                  d.getMotionRange(MotionEvent.AXIS_RY) != null &&
                  (d.getMotionRange(MotionEvent.AXIS_Z) == null ||
                   d.getMotionRange(MotionEvent.AXIS_RZ) == null);
    for (int i = 0; i <= e.getHistorySize(); i++) {
      int h = i < e.getHistorySize() ? i : -1;
      axes = Nintendo.axes(kind, axes, axis(e, 0, h), -axis(e, 1, h),
          axis(e, alt ? MotionEvent.AXIS_RX : MotionEvent.AXIS_Z, h),
          -axis(e, alt ? MotionEvent.AXIS_RY : MotionEvent.AXIS_RZ, h),
          Math.max(axis(e, MotionEvent.AXIS_LTRIGGER, h), axis(e, MotionEvent.AXIS_BRAKE, h)),
          Math.max(axis(e, MotionEvent.AXIS_RTRIGGER, h), axis(e, MotionEvent.AXIS_GAS, h)));
      if (kind != Nintendo.RIGHT) {
        float x = axis(e, 15, h), y = axis(e, 16, h);
        hat = (y < 0 ? 16 : 0) | (x > 0 ? 32 : 0) | (y > 0 ? 64 : 0) | (x < 0 ? 128 : 0);
      }
      input();
    }
    return true;
  }
}
