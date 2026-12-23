package studio.undertone;

import android.hardware.lights.*;
import android.view.InputDevice;

// Only the selected controller's RGB lamp. Never open the phone's light
// manager or write to the white player indicators.
@android.annotation.TargetApi(31)
final class PadLight implements AutoCloseable {
    private LightsManager.LightsSession session;
    private Light rgb;
    private int device = -1, last;
    private long next;
    void select(InputDevice pad) {
        if (pad != null && device == pad.getId()) return;
        close();
        if (pad == null) return;
        device = pad.getId();
        try {
            LightsManager manager = pad.getLightsManager();
            for (Light light : manager.getLights()) {
                if (light.getType() == Light.LIGHT_TYPE_INPUT && light.hasRgbControl()) {
                    session = manager.openSession();
                    rgb = light;
                    last = 0;
                    return;
                }
            }
        } catch (RuntimeException | LinkageError unsupported) { close(); }
    }
    void send(byte[] packet, long now) {
        if (session == null || now < next) return;
        int color = 0xff000000 | ((packet[45]&255)<<16) | ((packet[46]&255)<<8) | (packet[47]&255);
        if (color == last) return;
        try {
            LightState state = new LightState.Builder().setColor(color).build();
            session.requestLights(new LightsRequest.Builder().addLight(rgb,state).build());
            last = color;
            next = now+32;
        } catch (RuntimeException | LinkageError lost) { close(); }
    }
    public void close() {
        if (session != null) {
            try { session.close(); } catch (RuntimeException ignored) {}
        }
        device = -1;
        session = null;
        rgb = null;
    }
}
