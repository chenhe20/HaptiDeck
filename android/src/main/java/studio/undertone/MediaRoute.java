package studio.undertone;

import android.content.AttributionSource;
import android.content.Context;
import android.content.ContextWrapper;
import android.media.AudioAttributes;
import android.media.AudioFormat;
import android.media.AudioManager;
import android.media.AudioRecord;
import java.lang.reflect.Method;

/** A single, shell-owned session shared by the on-device service and the CLI. */
public class MediaRoute implements AutoCloseable {
    protected static final String APP_PACKAGE = "studio.undertone.music";
    protected final Context context;
    protected volatile AudioRecord sink;
    private final Class<?> policy, mix, rule;
    private final AudioManager manager;
    private final Method unregister;
    private Object registration;
    private boolean closed;

    protected static Object call(Object o, String method, Class<?> type, Object arg) throws Exception {
        return o.getClass().getMethod(method, type).invoke(o, arg);
    }
    private static Object build(Object o) throws Exception {
        return o.getClass().getMethod("build").invoke(o);
    }
    private static Class<?> type(String name) throws Exception {
        return Class.forName("android.media.audiopolicy." + name);
    }

    public MediaRoute(Context system) throws Exception {
        // Both entry points must run as the real shell user.
        String shell = "com.android.shell";
        int self = android.os.Process.myUid();
        if (self != 2000 || system.getPackageManager().getPackageUid(shell,0) != self)
            throw new SecurityException("Shell UID required");
        context = new ContextWrapper(system.createPackageContext(shell, 0)) {
            private final AttributionSource source = new AttributionSource.Builder(self)
                .setPackageName(shell).build();
            @Override public AttributionSource getAttributionSource() { return source; }
            @Override public String getOpPackageName() { return shell; }
        };
        manager = context.getSystemService(AudioManager.class);
        rule = type("AudioMixingRule");
        mix = type("AudioMix");
        policy = type("AudioPolicy");
        // Resolve cleanup before redirecting any playback.
        unregister = AudioManager.class.getMethod("unregisterAudioPolicy", policy);
    }

    public synchronized void start(int uid, boolean test) throws Exception {
        if (closed || registration != null) throw new IllegalStateException("Route unavailable");
        if (!test && (uid < 10000 || context.getPackageManager().getPackageUid(APP_PACKAGE, 0) != uid))
            throw new SecurityException("Unexpected playback UID");
        Object rb = type("AudioMixingRule$Builder").getConstructor().newInstance();
        Method add = rb.getClass().getMethod("addMixRule", int.class, Object.class);
        int matchUid = rule.getField("RULE_MATCH_UID").getInt(null);
        int usage = rule.getField("RULE_MATCH_ATTRIBUTE_USAGE").getInt(null);
        if (test) add.invoke(rb, matchUid, android.os.Process.myUid());
        else rb.getClass().getMethod("excludeMixRule", int.class, Object.class).invoke(rb, matchUid, uid);
        for (int value : new int[]{AudioAttributes.USAGE_MEDIA, AudioAttributes.USAGE_GAME})
            add.invoke(rb, usage, new AudioAttributes.Builder().setUsage(value).build());
        Object mb = type("AudioMix$Builder").getConstructor(rule).newInstance(build(rb));
        call(mb, "setRouteFlags", int.class, mix.getField("ROUTE_FLAG_LOOP_BACK").getInt(null));
        AudioFormat format = new AudioFormat.Builder().setSampleRate(48000)
            .setEncoding(AudioFormat.ENCODING_PCM_16BIT).setChannelMask(AudioFormat.CHANNEL_OUT_STEREO).build();
        call(mb, "setFormat", AudioFormat.class, format);
        Object m = build(mb);
        Object pb = type("AudioPolicy$Builder").getConstructor(Context.class).newInstance(context);
        call(pb, "addMix", mix, m);
        Object p = build(pb);
        if ((int)call(manager, "registerAudioPolicy", policy, p) != 0) throw new IllegalStateException("register");
        registration = p;
        try {
            sink = createSink(p, m);
            if (sink == null || sink.getState() != AudioRecord.STATE_INITIALIZED)
                throw new IllegalStateException("Audio sink unavailable");
            sink.startRecording();
            if (sink.getRecordingState() != AudioRecord.RECORDSTATE_RECORDING)
                throw new IllegalStateException("Audio sink inactive");
        } catch (Exception | Error failure) {
            try { close(); }
            catch (RuntimeException cleanup) { failure.addSuppressed(cleanup); }
            throw failure;
        }
    }

    private AudioRecord createSink(Object p, Object m) throws Exception {
        Method withBuilder;
        try {
            withBuilder = policy.getMethod("createAudioRecordSink", mix, AudioRecord.Builder.class);
        } catch (NoSuchMethodException olderPlatform) {
            // Android 13–16 AOSP exposes only the AudioMix overload.
            return (AudioRecord) policy.getMethod("createAudioRecordSink", mix).invoke(p, m);
        }
        AudioRecord.Builder builder = new AudioRecord.Builder().setBufferSizeInBytes(19200);
        call(builder, "setContext", Context.class, context);
        return (AudioRecord) withBuilder.invoke(p, m, builder);
    }

    @Override public synchronized void close() {
        if (closed) return;
        closed = true;
        AudioRecord record = sink;
        sink = null;
        try {
            if (record != null) record.release();
        } finally {
            if (registration != null) {
                try {
                    unregister.invoke(manager, registration);
                } catch (ReflectiveOperationException e) {
                    throw new IllegalStateException("Cannot release audio policy", e);
                } finally {
                    registration = null;
                }
            }
        }
    }
}
