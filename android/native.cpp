#include "../portable/Switch2.hpp"
#include <jni.h>
using namespace undertone;
struct Session : Player {
  using Player::Player;
  SwitchInput lanes[3];
  Wrist wrists[3];
  uint32_t previous = 0;
};
extern "C" JNIEXPORT jbyteArray JNICALL
Java_studio_undertone_AudioService_boot(JNIEnv *env, jclass, jboolean pro) {
  auto commands = switchBoot(pro);
  auto bytes = env->NewByteArray(sizeof commands);
  if (bytes)
    env->SetByteArrayRegion(bytes, 0, sizeof commands,
                            reinterpret_cast<jbyte *>(commands.data()));
  return bytes;
}
extern "C" JNIEXPORT jlong JNICALL
Java_studio_undertone_AudioService_create(JNIEnv *, jclass, jint sr) {
  return reinterpret_cast<jlong>(new Session(sr));
}
extern "C" JNIEXPORT void JNICALL
Java_studio_undertone_AudioService_destroy(JNIEnv *, jclass, jlong p) {
  delete reinterpret_cast<Session *>(p);
}
extern "C" JNIEXPORT void JNICALL Java_studio_undertone_AudioService_process(
    JNIEnv *env, jclass, jlong ptr, jshortArray data, jint frames,
    jboolean direct, jfloat level, jint taps, jint held, jfloatArray axes,
    jboolean light, jboolean trigger, jfloatArray stats, jbyteArray usb,
    jbyteArray hd, jint mask, jbyteArray reports, jint count, jbyteArray motors,
    jlong time, jfloatArray sensors, jint selected, jintArray config) {
  float input[3840], output[3840], a[6];
  jshort samples[3840];
  if (frames <= 0 || frames > 1920)
    return;
  env->GetShortArrayRegion(data, 0, frames * 2, samples);
  env->GetFloatArrayRegion(axes, 0, 6, a);
  for (int i = 0; i < frames * 2; i++)
    input[i] = samples[i] / 32768.f;
  Controls c{uint32_t(held), uint32_t(taps), a[0], a[1],
             a[2],           a[3],           a[4], a[5]};
  if (held & 1024)
    c.lt = 1;
  if (held & 2048)
    c.rt = 1;
  auto *s = reinterpret_cast<Session *>(ptr);
  jint params[Profile::Count];
  env->GetIntArrayRegion(config, 0, Profile::Count, params);
  s->profile.read(selected, params);
  double now = time * .001;
  if (mask >= 0) {
    c = {};
    uint8_t buf[63 * 16];
    if (count < 0 || count > int(sizeof buf) || count % 63)
      return;
    env->GetByteArrayRegion(reports, 0, count, reinterpret_cast<jbyte *>(buf));
    for (int i = 0; i < count; i += 63) {
      int slot = buf[i];
      if (slot < 3 && (mask & (1 << slot)))
        s->lanes[slot].read(buf + i + 1, 62, slot, now);
    }
    for (int i = 0; i < 3; i++) {
      if (mask & (1 << i))
        s->lanes[i].merge(c, now);
      else
        s->lanes[i] = {};
    }
  } else {
    float motion[8];
    env->GetFloatArrayRegion(sensors, 0, 8, motion);
    c.rollL = motion[6];
    c.rollR = motion[7];
    for (int i = 0; i < 3; i++) {
      if (motion[i * 2] < 0)
        continue;
      float hit = s->wrists[i].read(motion[i * 2] * s->profile.sensitivity(),
                                    motion[i * 2 + 1], now);
      if (i != Right)
        c.hitL = std::max(c.hitL, hit);
      if (i != Left && selected != 0)
        c.hitR = std::max(c.hitR, hit);
    }
  }
  auto v = s->tick(input, output, frames, level, c, !direct, true);
  for (int i = 0; mask > 0 && i < 3; i++)
    if (mask & (1 << i)) {
      auto frame = switchMotor(v, i, mask != 3);
      env->SetByteArrayRegion(motors, i * 42, 42,
                              reinterpret_cast<jbyte *>(frame.data()));
    }
  for (int i = 0; i < frames * 2; i++)
    samples[i] = std::clamp(output[i], -1.f, 1.f) * 32767;
  env->SetShortArrayRegion(data, 0, frames * 2, samples);
  auto pressed =
      c.held | (c.lt > .25f ? 1024u : 0u) | (c.rt > .25f ? 2048u : 0u);
  auto actions = c.events();
  if (s->field.open || s->field.candidate >= 0) {
    if (c.rollHitL) actions &= ~(1u << 19);
    if (c.rollHitR) actions &= ~(1u << 20);
  }
  float values[] = {v.wave,       v.phase,
                    float(v.low), float(v.high),
                    v.wet,        v.left,
                    v.right,      float(actions | (pressed & ~s->previous)),
                    c.lx,         c.ly,
                    c.rx,         c.ry,
                    s->field.spread, s->field.closing() ? s->field.lastSpeed : -1.f};
  s->previous = pressed;
  env->SetFloatArrayRegion(stats, 0, sizeof(values)/sizeof(float), values);
  auto packet = v.nintendo();
  env->SetByteArrayRegion(hd, 0, 10, reinterpret_cast<jbyte *>(packet.data()));
  auto bytes = v.effects(light, trigger);
  env->SetByteArrayRegion(usb, 1, 47, reinterpret_cast<jbyte *>(bytes.data()));
}
