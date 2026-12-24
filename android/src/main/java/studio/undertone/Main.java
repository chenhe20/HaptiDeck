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
import rikka.shizuku.Shizuku;

public class Main extends Activity {
  private WebView panel;
  private final Handler ui = new Handler(Looper.getMainLooper());
  private boolean ready, pendingLocal, waiting, pairing;
  private Uri pendingSong;
  private boolean startOnConnect, resumed, requestCapture;
  private boolean mixEnabled, requestFull;
  private String lastMixState, lastPadLink;
  private long nextMixCheck;
  private final Shizuku.OnRequestPermissionResultListener permission = (code, result) -> {
    if (code == LiveLink.REQUEST && !isDestroyed()) {
      if (result != PackageManager.PERMISSION_GRANTED)
        send(english() ? "notice|Shizuku access denied" : "notice|未授权 Shizuku");
      showMix();
    }
  };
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
    PadLink.enabled = getPreferences(MODE_PRIVATE).getBoolean("padlink", false);
    mixEnabled = getPreferences(MODE_PRIVATE).getBoolean("fullmix", false);
    Shizuku.addRequestPermissionResultListener(permission);
    configure(getPreferences(MODE_PRIVATE).getString("panel", ""), false);
    if (b != null) {
      requestCapture = b.getBoolean("requestCapture");
      requestFull = b.getBoolean("requestFull");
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
    state.putBoolean("requestFull", requestFull);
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
  private String mixState() {
    if (!mixEnabled) return "off";
    if (fullRequested) return routed ? "active" : "connecting";
    String step = LiveLink.prerequisite(this);
    return fullFailed && "ready".equals(step) ? "failed" : step;
  }
  private String padLinkState() {
    if (!PadLink.enabled) return "off";
    String step = PadLink.prerequisite(this);
    if (!"ready".equals(step)) return step;
    return PadLink.state < 0 ? "failed" : PadLink.state > 0 ? "active" : "ready";
  }
  private void showMix() {
    nextMixCheck = SystemClock.elapsedRealtime() + 1000;
    String step = mixState();
    if (ready && !step.equals(lastMixState)) {
      lastMixState = step;
      send("fullmix|" + step);
    }
    step = padLinkState();
    if (ready && !step.equals(lastPadLink)) {
      lastPadLink = step;
      send("padlink|" + step);
    }
  }
  private void advanceMix(boolean bluetooth) {
    if (waiting || !(bluetooth ? PadLink.enabled : mixEnabled)) return;
    try {
      switch (bluetooth ? padLinkState() : mixState()) {
      case "nearby":
        requestPermissions(new String[]{Manifest.permission.BLUETOOTH_CONNECT}, 12);
        break;
      case "install":
        try {
          startActivity(new Intent(Intent.ACTION_VIEW, Uri.parse("market://details?id=" + LiveLink.MANAGER))
              .setPackage("com.android.vending"));
        } catch (ActivityNotFoundException missing) {
          startActivity(new Intent(Intent.ACTION_VIEW, Uri.parse("https://shizuku.rikka.app/download/")));
        }
        break;
      case "allow":
        if (!Shizuku.shouldShowRequestPermissionRationale()) {
          Shizuku.requestPermission(LiveLink.REQUEST);
          break;
        }
        // The user has previously declined future permission dialogs.
      case "start":
        Intent manager = getPackageManager().getLaunchIntentForPackage(LiveLink.MANAGER);
        if (manager == null) throw new ActivityNotFoundException();
        startActivity(manager);
        break;
      case "scope":
        dispatch("scope");
        break;
      case "ready":
      case "failed":
        if (bluetooth) {
          PadLink.retry();
          break;
        }
        // Keep the current session intact until the user actually consents.
        startOnConnect = pairing = false;
        waiting = requestFull = requestCapture = true;
        begin(false, null);
        break;
      }
    } catch (RuntimeException e) {
      send(english() ? "notice|Open Shizuku and check access" : "notice|请打开 Shizuku 检查授权");
    }
    showMix();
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
    case "padlink on":
    case "padlink off":
      PadLink.enabled = s.equals("padlink on");
      getPreferences(MODE_PRIVATE).edit().putBoolean("padlink", PadLink.enabled).apply();
      lastPadLink = null;
      showMix();
      return;
    case "padlink next":
      advanceMix(true);
      return;
    case "fullmix on":
    case "fullmix off":
      mixEnabled = s.equals("fullmix on");
      getPreferences(MODE_PRIVATE).edit().putBoolean("fullmix", mixEnabled).apply();
      fullFailed = false;
      if (!mixEnabled && fullRequested)
        afterAudioStops(() -> startForegroundService(new Intent(this, AudioService.class)));
      lastMixState = null;
      showMix();
      return;
    case "fullmix next":
      advanceMix(false);
      return;
    case "scope":
      AudioScope.choose(this, () -> {
        send("scope|" + AudioScope.read(this).size());
        if (running && !local) restart(false, null);
        showMix();
      });
      return;
    case "ready":
      ready = true;
      showMix();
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
      waiting = requestFull = requestCapture = false;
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
      // Both the home action and master switch honor the same preference.
      // Disabling ordinary capture and automatic reconnects never request a grant.
      if ((!running || local) && mixEnabled && "ready".equals(mixState())) advanceMix(false);
      else restart(false, null);
      return;
    case "beat":
      restart(true, null);
      return;
    }
  }
  void restart(boolean song, Uri uri) {
    if (waiting)
      return;
    afterAudioStops(() -> {
      waiting = true;
      begin(song, uri);
    });
  }
  private void afterAudioStops(Runnable action) {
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
        action.run();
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
    Shizuku.removeRequestPermissionResultListener(permission);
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
    MediaProjectionManager manager = getSystemService(MediaProjectionManager.class);
    Intent consent = requestFull && Build.VERSION.SDK_INT >= 34
        ? manager.createScreenCaptureIntent(android.media.projection.MediaProjectionConfig.createConfigForDefaultDisplay())
        : manager.createScreenCaptureIntent();
    startActivityForResult(consent, 9);
  }
  public void onRequestPermissionsResult(int code, String[] names,
                                         int[] grants) {
    if (code == 12) {
      showMix();
      return;
    }
    if (code == 10) {
      if (grants.length == 0) {
        waiting = requestFull = requestCapture = false;
        route = "蓝牙授权已取消";
        return;
      }
      for (int result : grants)
        if (result != PackageManager.PERMISSION_GRANTED) {
          waiting = requestFull = requestCapture = false;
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
      requestFull = requestCapture = false;
      route = "需要系统音频权限";
    }
  }
  protected void onActivityResult(int request, int result, Intent data) {
    if (request == 9 && !waiting) return;
    boolean full = request == 9 && requestFull;
    if (request == 9) requestFull = false;
    waiting = false;
    if (result != RESULT_OK || data == null ||
        (full && (!mixEnabled || !"ready".equals(LiveLink.prerequisite(this))))) {
      if (request == 9) {
        send("notice|" + display("系统音频授权已取消"));
        if (!full) restart(false, null);
        showMix();
      }
      return;
    }
    if (request == 8)
      restart(true, data.getData());
    if (request == 9) {
      send("page|main");
      Intent session = new Intent(this, AudioService.class)
          .putExtra("grant", data).putExtra("fullmix", full);
      if (full) afterAudioStops(() -> {
        if (mixEnabled) startForegroundService(session);
      });
      else startForegroundService(session);
    }
  }
  void publish() {
    if (!ready)
      return;
    SwitchRadio radio = mode != 0 ? SwitchRadio.current() : null;
    int mask = radio == null ? 0 : radio.mask;
    long now = SystemClock.elapsedRealtime();
    if ((mixEnabled || PadLink.enabled) && now >= nextMixCheck) showMix();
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
    PadPreview active = radio == null ? preview : radio.preview;
    int buttons = active.poll(sticks);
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
       .append(',').append(hasSession ? 1 : 0).append(',').append(tilt)
       .append(',').append(deckFlags).append(',').append(gateRate).append(',').append(charge)
       .append(',').append(gateDepth).append(',').append(sweep).append(',').append(active.heldMask());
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
    showMix();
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
    padActive = false;
    padSides = 0;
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
  // Joy-Con halves may hold the same mapped key. A release on one lane
  // must not cancel the other lane or a separate touchpad button event.
  private final int[] deviceKeys = new int[3];
  private int pointerKeys, hat, lastMoved;
  private void resetPad() {
    Arrays.fill(deviceKeys,0);
    pointerKeys = hat = held = 0;
    scratchUntil = 0;
    lastTouch = 0;
    axes = new float[6];
    taps.set(0);
    preview.clear(2);
  }
  private int padId = -1, lastLow = -1;
  private long nextBattery, batteryExpiry;
  private void refreshPad() {
    int candidate = -1, sides = 0;
    if (selected == 0 || selected >= 3) {
      for (int id : InputDevice.getDeviceIds()) {
        InputDevice device = InputDevice.getDevice(id);
        if (!Output.accept(device)) continue;
        if (candidate < 0) candidate = id;
        int kind = Nintendo.kind(device.getVendorId(), device.getProductId());
        sides |= kind == Nintendo.LEFT ? 1 : kind == Nintendo.RIGHT ? 2 : 3;
      }
    }
    padSides = sides;
    if (candidate != padId && candidate >= 0) lastLow = -1;
    padId = candidate;
    padPresent = padId >= 0;
    padActive = resumed && padPresent;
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
    int down = deviceKeys[0] | deviceKeys[1] | deviceKeys[2] | pointerKeys | hat;
    int press = down & ~held;
    held = down;
    if (running && press != 0) taps.getAndUpdate(x -> x | press);
    preview.accept(2, down | (axes[4] > .25f ? 1024 : 0) |
                       (axes[5] > .25f ? 2048 : 0), axes);
  }
  private static final int[] IDS = {
    KeyEvent.KEYCODE_BUTTON_X, KeyEvent.KEYCODE_BUTTON_A, KeyEvent.KEYCODE_BUTTON_B,
    KeyEvent.KEYCODE_BUTTON_Y, KeyEvent.KEYCODE_DPAD_UP, KeyEvent.KEYCODE_DPAD_RIGHT,
    KeyEvent.KEYCODE_DPAD_DOWN, KeyEvent.KEYCODE_DPAD_LEFT, KeyEvent.KEYCODE_BUTTON_L1,
    KeyEvent.KEYCODE_BUTTON_R1, KeyEvent.KEYCODE_BUTTON_L2, KeyEvent.KEYCODE_BUTTON_R2,
    KeyEvent.KEYCODE_BUTTON_SELECT, KeyEvent.KEYCODE_BUTTON_START,
    KeyEvent.KEYCODE_BUTTON_THUMBL, KeyEvent.KEYCODE_BUTTON_THUMBR,
    KeyEvent.KEYCODE_BUTTON_MODE
  };
  static int buttonIndex(int pad, int code, int scan) {
    if (code == KeyEvent.KEYCODE_HOME && scan == 0x13c) return 16;
    if (pad == 0) {
      if (code == KeyEvent.KEYCODE_BUTTON_1) return 17;
      if (code == KeyEvent.KEYCODE_BUTTON_2 || code == KeyEvent.KEYCODE_MUTE ||
          (code == KeyEvent.KEYCODE_UNKNOWN && scan == 248)) return 18;
    }
    // hid-nintendo sends Capture as BTN_Z. AOSP maps that to BUTTON_MODE
    // on the original Pro, while a driver can expose it as BUTTON_Z.
    if (pad == 3 || pad == 4) {
      if (scan == 0x135 || code == KeyEvent.KEYCODE_BUTTON_Z ||
          code == KeyEvent.KEYCODE_MEDIA_RECORD) return 17;
      if (code == KeyEvent.KEYCODE_BUTTON_C) return 18;
    }
    for (int i=0; i<IDS.length; i++) if (IDS[i]==code) return i;
    return -1;
  }
  @Override public boolean dispatchKeyEvent(KeyEvent e) {
    InputDevice d=e.getDevice();
    int i=buttonIndex(selected,e.getKeyCode(),e.getScanCode());
    if (i>=0 && (Output.accept(d) || (selected==0 && i>=17 && Output.sony(d)))) {
      int kind=Nintendo.kind(d.getVendorId(),d.getProductId());
      int lane=kind==Nintendo.LEFT ? 0 : kind==Nintendo.RIGHT ? 1 : 2;
      if(e.getAction()==KeyEvent.ACTION_DOWN) deviceKeys[lane]|=1<<i;
      else if(e.getAction()==KeyEvent.ACTION_UP) deviceKeys[lane]&=~(1<<i);
      else return super.dispatchKeyEvent(e);
      input();
      return true;
    }
    return super.dispatchKeyEvent(e);
  }
  private float axis(MotionEvent e, int id, int history) {
    float x = history < 0 ? e.getAxisValue(id) : e.getHistoricalAxisValue(id, history);
    return Math.abs(x) < .12f ? 0 : x;
  }
  private long lastTouch;
  private float previousX, previousY;
  private boolean platter(MotionEvent e) {
    if (selected != 0 || !(e.isFromSource(InputDevice.SOURCE_MOUSE) ||
        e.isFromSource(InputDevice.SOURCE_TOUCHPAD) ||
        e.isFromSource(InputDevice.SOURCE_MOUSE_RELATIVE))) return false;
    InputDevice device = e.getDevice();
    if (!Output.sony(device)) return false;
    int action = e.getActionMasked();
    boolean press = action==MotionEvent.ACTION_BUTTON_PRESS ||
        (action==MotionEvent.ACTION_DOWN && (e.getButtonState() & MotionEvent.BUTTON_PRIMARY)!=0);
    if (press || action==MotionEvent.ACTION_BUTTON_RELEASE ||
        action==MotionEvent.ACTION_CANCEL || action==MotionEvent.ACTION_UP ||
        action==MotionEvent.ACTION_HOVER_EXIT) {
      pointerKeys=press ? 1<<17 : 0;
      input();
      scratchUntil=0;
    }
    if (action == MotionEvent.ACTION_CANCEL || action == MotionEvent.ACTION_UP ||
        action == MotionEvent.ACTION_HOVER_EXIT) {
      lastTouch = 0;
      scratchUntil = 0;
      return true;
    }
    if (((deviceKeys[2]|pointerKeys) & (1<<17)) != 0) return true;
    long time = e.getEventTime();
    float dx = e.getAxisValue(MotionEvent.AXIS_RELATIVE_X);
    if (dx == 0 && e.isFromSource(InputDevice.SOURCE_MOUSE_RELATIVE)) dx = e.getX();
    if (dx == 0 && lastTouch != 0 && time-lastTouch < 90) dx = e.getX()-previousX;
    float dy=e.getAxisValue(MotionEvent.AXIS_RELATIVE_Y);
    if (dy==0 && e.isFromSource(InputDevice.SOURCE_MOUSE_RELATIVE)) dy=e.getY();
    if (dy==0 && lastTouch!=0 && time-lastTouch<90) dy=e.getY()-previousY;
    previousX = e.getX();
    previousY = e.getY();
    lastTouch = time;
    if ((action == MotionEvent.ACTION_MOVE || action == MotionEvent.ACTION_HOVER_MOVE) &&
        Math.max(Math.abs(dx),Math.abs(dy)) >= 1) {
      float scale=11*getResources().getDisplayMetrics().density;
      boolean vertical=filterReady && Math.abs(dy)>1.3f*Math.abs(dx);
      scratchY=vertical ? Math.max(-1f,Math.min(1f,-dy/scale)) : 0;
      scratch=vertical ? 0 : Math.max(-1f,Math.min(1f,dx/scale));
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
