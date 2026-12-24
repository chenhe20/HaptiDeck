package studio.undertone;
import android.hardware.*;
import android.os.*;
import android.view.InputDevice;

// Only use sensors exposed by the controller. Never use the phone's gyro.
@android.annotation.TargetApi(31)
final class PadSensors implements AutoCloseable {
    private final Handler main = new Handler(Looper.getMainLooper());
    private final Lane[] lanes = {new Lane(), new Lane(), new Lane()};
    private long next;
    private static final class Lane implements SensorEventListener {
        SensorManager manager;
        int id = -1;
        float rate = -1, gravity = 1, angle = -10, roll = -10;
        long lastGravity, lastGyro;
        float pitch, yaw;
        synchronized void attach(InputDevice device) {
            if (device != null && id == device.getId())
                return;
            if (manager != null)
                manager.unregisterListener(this);
            manager = null;
            id = -1;
            rate = -1;angle=roll=-10;
            gravity = 1;lastGravity=lastGyro=0;pitch=yaw=0;
            if (device == null)
                return;
            try {
                id = device.getId();
                manager = device.getSensorManager();
                for (int type : new int[] {Sensor.TYPE_GYROSCOPE, Sensor.TYPE_ACCELEROMETER}) {
                    Sensor sensor = manager.getDefaultSensor(type);
                    if (sensor != null)
                        manager.registerListener(this, sensor, SensorManager.SENSOR_DELAY_GAME);
                }
            } catch (RuntimeException ignored) {
                id = -1;
            }
        }
        public synchronized void onSensorChanged(SensorEvent e) {
            if (id < 0)
                return;
            float[] a = e.values;
            float v = (float) Math.sqrt(a[0] * a[0] + a[1] * a[1] + a[2] * a[2]);
            if (e.sensor.getType() == Sensor.TYPE_GYROSCOPE) {
                float dt=(e.timestamp-lastGyro)*1e-9f;
                if(dt>0 && dt<.12f && Math.abs(a[2])>.105f) yaw+=a[2]*dt;
                lastGyro=e.timestamp;
                rate = Math.max(rate, v * 57.29578f);
            } else {
                gravity = v / 9.80665f;
                lastGravity = android.os.SystemClock.elapsedRealtime();
                roll = gravity > .745f && gravity < 1.26f
                    ? (float)Math.asin(Math.max(-1,Math.min(1,a[0]/v))) : -10;
                pitch=(float)Math.atan2(a[1],Math.hypot(a[0],a[2]));
                angle=gravity>.67f&&gravity<1.36f ? (float)Math.atan2(a[0],a[2]):-10;
            }
        }
        public void onAccuracyChanged(Sensor s, int accuracy) {}
    }
    private final Runnable refresh = () -> {
        InputDevice[] found = new InputDevice[3];
        for (int id : InputDevice.getDeviceIds()) {
            InputDevice pad = InputDevice.getDevice(id);
            if (!Output.accept(pad) || pad.isVirtual())
                continue;
            int kind = Nintendo.kind(pad.getVendorId(), pad.getProductId());
            found[kind == Nintendo.LEFT ? 0 : kind == Nintendo.RIGHT ? 1 : 2] = pad;
        }
        for (int i = 0; i < 3; i++) lanes[i].attach(found[i]);
    };
    void read(float[] values, long time) {
        if (time >= next) {
            next = time + 1500;
            main.post(refresh);
        }
        values[9]=-10;
        for (int i = 0; i < 3; i++) {
            Lane lane = lanes[i];
            synchronized (lane) {
                values[i * 2] = lane.rate;
                values[i * 2 + 1] = lane.gravity;
                boolean fresh=time-lane.lastGravity<140 && lane.id>=0;
                if(i<2)values[6+i]=!fresh || lane.angle<-4?-10:i==0?lane.angle:-lane.angle;
                if(i==2)values[8]=fresh ? lane.roll : -10;
                // Prefer the right Joy-Con when both halves are connected.
                if(fresh && lane.roll>-4) {
                    values[9]=lane.pitch;values[10]=lane.roll;values[11]=lane.yaw;
                }
                lane.rate = -1;
            }
        }
    }
    public void close() {
        main.removeCallbacks(refresh);
        main.post(() -> {
            for (Lane l : lanes) l.attach(null);
        });
    }
}
