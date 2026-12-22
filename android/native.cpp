#include "../portable/Player.hpp"
#include <jni.h>
using namespace undertone;
extern "C" JNIEXPORT jlong JNICALL Java_studio_undertone_AudioService_create(JNIEnv *, jclass, jint sr) {
    return reinterpret_cast<jlong>(new Player(sr));
}
extern "C" JNIEXPORT void JNICALL Java_studio_undertone_AudioService_destroy(JNIEnv *, jclass, jlong p) {
    delete reinterpret_cast<Player *>(p);
}
extern "C" JNIEXPORT void JNICALL Java_studio_undertone_AudioService_process(
    JNIEnv *env, jclass, jlong ptr, jshortArray data, jint frames, jboolean local, jfloat level, jint taps,
    jint held, jfloatArray axes, jboolean light, jboolean trigger, jfloatArray stats, jbyteArray usb,
    jbyteArray hd) {
    float input[3840], output[3840], a[6];
    jshort samples[3840];
    if (frames <= 0 || frames > 1920)
        return;
    env->GetShortArrayRegion(data, 0, frames * 2, samples);
    env->GetFloatArrayRegion(axes, 0, 6, a);
    for (int i = 0; i < frames * 2; i++)
        input[i] = samples[i] / 32768.f;
    Controls c{uint32_t(held), uint32_t(taps), a[0], a[1], a[2], a[3], a[4], a[5]};
    if (held & 1024)
        c.lt = 1;
    if (held & 2048)
        c.rt = 1;
    auto v = reinterpret_cast<Player *>(ptr)->tick(input, local ? output : nullptr, frames, level, c);
    if (local) {
        for (int i = 0; i < frames * 2; i++)
            samples[i] = std::clamp(output[i], -1.f, 1.f) * 32767;
        env->SetShortArrayRegion(data, 0, frames * 2, samples);
    }
    float values[] = {v.wave, v.phase, float(v.low), float(v.high), v.wet};
    env->SetFloatArrayRegion(stats, 0, 5, values);
    auto packet = v.nintendo();
    env->SetByteArrayRegion(hd, 0, 10, reinterpret_cast<jbyte *>(packet.data()));
    auto bytes = v.effects(light, trigger);
    env->SetByteArrayRegion(usb, 1, 47, reinterpret_cast<jbyte *>(bytes.data()));
}
