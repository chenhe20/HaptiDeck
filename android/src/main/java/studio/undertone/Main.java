package studio.undertone;
import static studio.undertone.AudioService.*;

import android.Manifest;
import android.app.*;
import android.content.*;
import android.content.pm.PackageManager;
import android.graphics.*;
import android.graphics.drawable.GradientDrawable;
import android.hardware.usb.*;
import android.media.projection.MediaProjectionManager;
import android.net.Uri;
import android.os.*;
import android.view.*;
import android.widget.*;

public class Main extends Activity {
    static final int BG = 0xff0d1117, PANEL = 0xff19212b, ACCENT = 0xffa9c7ff, TEXT = 0xfff1f6fb,
                     MUTED = 0xffa1afc1;
    TextView controller,state, caption, source, play, demo, file, amount;
    Switch handset;
    LinearLayout body;
    Scope scope;
    Handler ui = new Handler(Looper.getMainLooper());
    boolean pendingLocal;
    Uri pendingSong;
    int dp(int x) {
        return Math.round(x * getResources().getDisplayMetrics().density);
    }
    GradientDrawable shape(int c, int r) {
        GradientDrawable d = new GradientDrawable();
        d.setColor(c);
        d.setCornerRadius(dp(r));
        return d;
    }
    TextView text(String s, int size, int color, boolean bold) {
        TextView v = new TextView(this);
        v.setTextSize(size);
        v.setTextColor(color);
        v.setText(s);
        v.setTypeface(Typeface.create("sans-serif", bold ? Typeface.BOLD : Typeface.NORMAL));
        v.setGravity(Gravity.CENTER_VERTICAL);
        return v;
    }
    void add(View v, int height, int gap) {
        LinearLayout.LayoutParams p = new LinearLayout.LayoutParams(-1, height < 0 ? -2 : dp(height));
        p.topMargin = dp(gap);
        body.addView(v, p);
    }
    LinearLayout row() {
        LinearLayout r = new LinearLayout(this);
        r.setGravity(Gravity.CENTER_VERTICAL);
        return r;
    }
    void wide(LinearLayout r, View v) {
        r.addView(v, new LinearLayout.LayoutParams(0, -2, 1));
    }
    TextView button(String label, View.OnClickListener action) {
        TextView b = text(label, 16, TEXT, true);
        b.setGravity(Gravity.CENTER);
        b.setBackground(shape(PANEL, 18));
        b.setMinHeight(dp(54));
        b.setOnClickListener(action);
        return b;
    }
    Switch toggle(String title, boolean enabled, CompoundButton.OnCheckedChangeListener cb) {
        Switch v = new Switch(this);
        v.setText(title);
        v.setTextSize(16);
        v.setTextColor(TEXT);
        v.setChecked(enabled);
        v.setThumbTintList(android.content.res.ColorStateList.valueOf(enabled ? ACCENT : MUTED));
        v.setTrackTintList(android.content.res.ColorStateList.valueOf(0xff364955));
        v.setMinHeight(dp(49));
        v.setOnCheckedChangeListener((b, on) -> {
            v.setThumbTintList(android.content.res.ColorStateList.valueOf(on ? ACCENT : MUTED));
            cb.onCheckedChanged(b, on);
        });
        add(v, -1, 0);
        return v;
    }
    public void onCreate(Bundle b) {
        super.onCreate(b);
        ScrollView scroll = new ScrollView(this);
        scroll.setBackgroundColor(BG);
        body = new LinearLayout(this);
        body.setOrientation(LinearLayout.VERTICAL);
        scroll.setOnApplyWindowInsetsListener((v, in) -> {
            v.setPadding(dp(24), in.getSystemWindowInsetTop() + dp(26), dp(24),
                in.getSystemWindowInsetBottom() + dp(20));
            return in;
        });
        scroll.addView(body);
        setContentView(scroll);
        LinearLayout heading=row();
        wide(heading,text("HaptiDeck", 29, TEXT, true));
        controller=button("手柄 ▾", v -> chooseController());
        controller.setPadding(dp(13),0,dp(13),0);
        controller.setMinHeight(dp(44));
        heading.addView(controller);
        add(heading,-1,0);
        state = text(route, 15, MUTED, false);
        add(state, -1, 6);
        LinearLayout outer = body;
        body = new LinearLayout(this);
        body.setOrientation(LinearLayout.VERTICAL);
        body.setPadding(dp(18), dp(15), dp(18), dp(16));
        body.setBackground(shape(PANEL, 24));
        source = text("系统声音", 14, ACCENT, true);
        add(source, -1, 0);
        scope = new Scope();
        add(scope, 105, 6);
        caption = text("", 13, MUTED, false);
        add(caption, -1, 4);
        LinearLayout card = body;
        body = outer;
        add(card, -1, 23);
        LinearLayout r = row();
        wide(r, text("强度", 16, TEXT, false));
        amount = text("", 15, ACCENT, true);
        r.addView(amount);
        add(r, -1, 23);
        SeekBar bar = new SeekBar(this);
        bar.setProgress(Math.round(100 * level));
        bar.setPadding(dp(5), 0, dp(5), 0);
        bar.setProgressTintList(android.content.res.ColorStateList.valueOf(ACCENT));
        bar.setThumbTintList(android.content.res.ColorStateList.valueOf(ACCENT));
        bar.setOnSeekBarChangeListener(new SeekBar.OnSeekBarChangeListener() {
            public void onProgressChanged(SeekBar b, int n, boolean user) {
                level = n / 100f;
            }
            public void onStartTrackingTouch(SeekBar b) {}
            public void onStopTrackingTouch(SeekBar b) {}
        });
        add(bar, 42, 0);
        handset = toggle("无手柄时使用手机震动", phone, (v, on) -> phone = on);
        UsbManager mgr = getSystemService(UsbManager.class);
        UsbDevice wired = Output.find(mgr);
        if (wired != null && wired.getVendorId() == 0x54c) {
            toggle("灯光", light, (v, on) -> light = on);
            toggle("自适应扳机", trigger, (v, on) -> trigger = on);
        }
        play = button("开启系统声音", v -> {
            if (running)
                stopService(new Intent(this, AudioService.class));
            else
                begin(false, null);
        });
        play.setBackground(shape(ACCENT, 18));
        play.setTextColor(BG);
        add(play, -1, 20);
        LinearLayout second = row();
        demo = button("演奏节拍", v -> begin(true, null));
        file = button("打开 WAV",
            v
            -> startActivityForResult(new Intent(Intent.ACTION_OPEN_DOCUMENT)
                                          .addCategory(Intent.CATEGORY_OPENABLE)
                                          .setType("audio/*"),
                8));
        wide(second, demo);
        second.addView(new View(this), dp(12), 1);
        wide(second, file);
        add(second, -1, 12);
    }
    void chooseController() {
        new AlertDialog.Builder(this).setTitle("手柄").setSingleChoiceItems(
            new String[]{"系统手柄 · Switch Pro / Joy-Con / DualSense","Joy-Con 2 · 长按内侧 SYNC","Switch 2 Pro · 长按顶部 SYNC"},
            mode,(dialog,which)->{
                dialog.dismiss(); mode=which;
                route=mode==1 ? "Joy-Con 2 · 启动后长按内侧 SYNC" :
                    mode==2 ? "Switch 2 Pro · 启动后长按顶部 SYNC":"系统手柄";
            }).show();
    }
    void begin(boolean song, Uri uri) {
        pendingLocal = song;
        pendingSong = uri;
        if(mode!=0){
            String[] perms=Build.VERSION.SDK_INT>=31 ?
                new String[]{Manifest.permission.BLUETOOTH_SCAN,Manifest.permission.BLUETOOTH_CONNECT}:
                new String[]{Manifest.permission.ACCESS_FINE_LOCATION};
            for(String perm:perms)if(checkSelfPermission(perm)!=PackageManager.PERMISSION_GRANTED){
                requestPermissions(perms,10);return;
            }
            authorize();return;
        }
        UsbManager mgr = getSystemService(UsbManager.class);
        UsbDevice d = Output.find(mgr);
        if (d != null && !mgr.hasPermission(d)) {
            Intent action = new Intent(getPackageName() + ".USB").setPackage(getPackageName());
            BroadcastReceiver granted = new BroadcastReceiver() {
                public void onReceive(Context c, Intent i) {
                    unregisterReceiver(this);
                    authorize();
                }
            };
            if (Build.VERSION.SDK_INT >= 33)
                registerReceiver(granted, new IntentFilter(action.getAction()), RECEIVER_NOT_EXPORTED);
            else
                registerReceiver(granted, new IntentFilter(action.getAction()));
            mgr.requestPermission(
                d, PendingIntent.getBroadcast(this, 0, action, PendingIntent.FLAG_IMMUTABLE));
            return;
        }
        authorize();
    }
    void authorize() {
        if (pendingLocal) {
            Intent i = new Intent(this, AudioService.class).putExtra("local", true);
            if (pendingSong != null)
                i.setData(pendingSong);
            startForegroundService(i);
            return;
        }
        if (checkSelfPermission(Manifest.permission.RECORD_AUDIO) != PackageManager.PERMISSION_GRANTED) {
            String[] permissions = Build.VERSION.SDK_INT >= 33
                ? new String[] {Manifest.permission.RECORD_AUDIO, Manifest.permission.POST_NOTIFICATIONS}
                : new String[] {Manifest.permission.RECORD_AUDIO};
            requestPermissions(permissions, 7);
            return;
        }
        startActivityForResult(getSystemService(MediaProjectionManager.class).createScreenCaptureIntent(), 9);
    }
    public void onRequestPermissionsResult(int code, String[] names, int[] grants) {
        if(code==10){
            if(grants.length==0){route="蓝牙授权已取消";return;}
            for(int result:grants)if(result!=PackageManager.PERMISSION_GRANTED){
                route=Build.VERSION.SDK_INT>=31 ? "需要附近设备权限":"蓝牙搜索需要位置权限";return;
            }
            authorize();return;
        }
        if (code == 7 && grants.length > 0 && grants[0] == PackageManager.PERMISSION_GRANTED)
            authorize();
        else
            route = "需要系统音频权限";
    }
    protected void onActivityResult(int request, int result, Intent data) {
        if (result != RESULT_OK || data == null)
            return;
        if (request == 8)
            begin(true, data.getData());
        if (request == 9)
            startForegroundService(new Intent(this, AudioService.class).putExtra("grant", data));
    }
    class Scope extends View {
        final Paint p = new Paint(Paint.ANTI_ALIAS_FLAG);
        final float[] samples = new float[94];
        int seen;
        Scope() {
            super(Main.this);
        }
        protected void onDraw(Canvas c) {
            if (!running)
                java.util.Arrays.fill(samples, 0);
            if (progress != seen) {
                System.arraycopy(samples, 1, samples, 0, 93);
                samples[93] = peak;
                seen = progress;
            }
            float w = getWidth() / 94f, mid = getHeight() * .5f;
            p.setStrokeCap(Paint.Cap.ROUND);
            p.setStrokeWidth(w * .58f);
            for (int j = 0; j < 94; j++) {
                float h = mid * .91f * (float) Math.sqrt(samples[j]);
                p.setColor(Color.rgb(102 + j, 201 - j / 3, 255));
                c.drawLine((j + .5f) * w, mid - h, (j + .5f) * w, mid + h + .5f, p);
            }
        }
    }
    final Runnable refresh = new Runnable() {
        public void run() {
            boolean active = running;
            state.setText(route);
            amount.setText(Math.round(level * 100) + "%");
            source.setText(active && local ? "演奏" : "系统声音");
            caption.setText("相位  " + Math.round(phase * 100) + "%"
                + (active && local ? "       混音  " + Math.round(wet * 100) + "%" : ""));
            play.setText(active ? "停止" : "开启系统声音");
            controller.setEnabled(!active);
            controller.setAlpha(active?.6f:1);
            handset.setVisibility(mode==0 ? View.VISIBLE:View.GONE);
            handset.setEnabled(!active);
            demo.setEnabled(!active);
            file.setEnabled(!active);
            demo.setAlpha(active ? .42f : 1);
            file.setAlpha(active ? .42f : 1);
            scope.invalidate();
            ui.postDelayed(this, active ? 32 : 220);
        }
    };
    protected void onResume() {
        super.onResume();
        getSystemService(android.hardware.input.InputManager.class)
            .registerInputDeviceListener(disconnect, ui);
        ui.post(refresh);
    }
    protected void onPause() {
        ui.removeCallbacks(refresh);
        held = 0;
        axes = new float[6];
        taps.set(0);
        getSystemService(android.hardware.input.InputManager.class).unregisterInputDeviceListener(disconnect);
        super.onPause();
    }
    final android.hardware.input.InputManager.InputDeviceListener disconnect =
        new android.hardware.input.InputManager.InputDeviceListener() {
            public void onInputDeviceRemoved(int id) {
                held = 0;
                taps.set(0);
                axes = new float[6];
            }
            public void onInputDeviceAdded(int id) {}
            public void onInputDeviceChanged(int id) {}
        };
    public boolean dispatchKeyEvent(KeyEvent e) {
        if (!running
            || !e.isFromSource(InputDevice.SOURCE_GAMEPAD) && !e.isFromSource(InputDevice.SOURCE_DPAD))
            return super.dispatchKeyEvent(e);
        int[] ids = {99, 96, 97, 100, 19, 22, 20, 21, 102, 103, 104, 105, 109, 108, 106, 107, 110};
        for (int i = 0; i < ids.length; i++)
            if (ids[i] == e.getKeyCode()) {
                int mask = 1 << i;
                if (e.getAction() == KeyEvent.ACTION_DOWN) {
                    if (e.getRepeatCount() == 0)
                        taps.getAndUpdate(x -> x | mask);
                    held |= mask;
                } else
                    held &= ~mask;
                return true;
            }
        return super.dispatchKeyEvent(e);
    }
    float axis(MotionEvent e, int id) {
        float x = e.getAxisValue(id);
        return Math.abs(x) < .12f ? 0 : x;
    }
    public boolean onGenericMotionEvent(MotionEvent e) {
        if (running && e.isFromSource(InputDevice.SOURCE_JOYSTICK)) {
            InputDevice device = e.getDevice();
            int kind = device == null ? 0 : Nintendo.kind(device.getVendorId(), device.getProductId());
            axes = Nintendo.axes(
                kind, axes, axis(e, 0), -axis(e, 1), axis(e, 11), -axis(e, 14), axis(e, 17), axis(e, 18));
            if (kind == Nintendo.RIGHT)
                return true;
            float x = axis(e, 15), y = axis(e, 16);
            held = (held & ~240) | (y < 0 ? 16 : 0) | (x > 0 ? 32 : 0) | (y > 0 ? 64 : 0) | (x < 0 ? 128 : 0);
            return true;
        }
        return super.onGenericMotionEvent(e);
    }
}
