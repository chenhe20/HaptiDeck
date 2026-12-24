#include "../portable/Switch2.hpp"
#include <jni.h>
#include "SessionVoice.hpp"
#include "SessionJam.hpp"
#include "Deck.hpp"
using namespace undertone;
struct Session : Player {
  SwitchInput lanes[3];
  Wrist wrists[3];
  uint32_t previous = 0;
  SessionVoice voice;
  SessionJam jam;
  Deck deck;
  Deck::Pose pose;
  Deck::Modifier modifier;
  int lastMask=-1;
  bool wasMixing=false;
  StickHold stick;
  MusicStage stage;
  bool touching = false;
  float sampleRate;
  explicit Session(double sr) : Player(sr), sampleRate(float(sr)) {}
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
extern "C" JNIEXPORT jint JNICALL
Java_studio_undertone_AudioService_buttons(JNIEnv *env, jclass, jbyteArray data,
                                           jint lane, jfloatArray axes) {
  if (lane < Left || lane > Pro || env->GetArrayLength(data) < 62 ||
      env->GetArrayLength(axes) < 4)
    return 0;
  uint8_t buf[16];
  env->GetByteArrayRegion(data, 0, sizeof buf, reinterpret_cast<jbyte *>(buf));
  SwitchInput input;
  input.readButtons(buf, lane);
  auto &c = input.c;
  float values[] = {c.lx, c.ly, c.rx, c.ry};
  env->SetFloatArrayRegion(axes, 0, 4, values);
  return c.held;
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
    jlong time, jfloatArray sensors, jint selected, jintArray config,
    jfloatArray spectrum, jfloat scratch, jboolean sessionFx, jboolean controlsMusic, jint liveSides) {
  float input[3840], output[3840], a[6];
  jshort samples[3840];
  if (frames <= 0 || frames > 1920 || env->GetArrayLength(stats)<30)
    return;
  env->GetShortArrayRegion(data, 0, frames * 2, samples);
  env->GetFloatArrayRegion(axes, 0, 6, a);
  for (int i = 0; i < frames * 2; i++)
    input[i] = samples[i] / 32768.f;
  Controls c{uint32_t(held), uint32_t(taps), a[0], a[1],
             a[2],           a[3],           a[4], a[5]};
  if ((held & 1024) && c.lt <= 0)
    c.lt = 1;
  if ((held & 2048) && c.rt <= 0)
    c.rt = 1;
  auto *s = reinterpret_cast<Session *>(ptr);
  jint params[Profile::Count];
  env->GetIntArrayRegion(config, 0, Profile::Count, params);
  if (s->profile.pad != selected) {
    for (auto &lane : s->lanes) lane = {};
    for (auto &wrist : s->wrists) wrist = {};
    s->field = {};
    s->previous = 0;
    s->voice = {};
    s->jam = {};
    s->stage = {};
    s->deck = {}; s->pose = {}; s->modifier={};
    s->stick = {};
    s->touching = false;
  }
  s->profile.read(selected, params);
  double now = time * .001;
  float roll = -10, touch=0;
  if(mask!=s->lastMask) {
    s->lastMask=mask;
    s->deck={}; s->pose={}; s->modifier={}; s->jam={}; s->previous=0;
  }
  if (mask >= 0) {
    c = {};
    uint8_t buf[63 * 16];
    if (count < 0 || count > int(sizeof buf) || count % 63)
      return;
    env->GetByteArrayRegion(reports, 0, count, reinterpret_cast<jbyte *>(buf));
    for (int i = 0; i < count; i += 63) {
      int slot = buf[i];
      // Use a single reference hand throughout a Joy-Con gesture.
      int reference=(mask&4)?Pro:(mask&2)?Right:Left;
      if (slot == reference && (mask & (1<<slot))) s->pose.read(buf+i+1,now);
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
    float motion[13]={-1,1,-1,1,-1,1,-10,-10,-10,-10,0,0,0};
    env->GetFloatArrayRegion(sensors, 0, std::min(13,int(env->GetArrayLength(sensors))), motion);
    if(motion[9]>-4) s->pose={now,motion[9],motion[10],motion[11]};
    if(selected==0 && controlsMusic)touch=motion[12];
    roll = motion[8];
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
  c.nintendo = selected != 0;
  c.zLive = mask < 0 ? (liveSides & 3) : 0;
  for (int i = 0; i < 3; ++i)
    if (mask > 0 && (mask & (1 << i)) && now - s->lanes[i].last <= .28)
      c.zLive |= i == Pro ? 3 : (1 << i);
  c.drag = selected == 0 ? scratch : 0;
  if (selected == 0) {
    if (s->profile.v[Profile::DJ]) {
      // In player mode L3 belongs to the deck. Keep R3's long-press echo.
      // Preserve both physical buttons until the reset chord is released.
      unsigned both=Deck::BassLock|Deck::BeatLock;
      if(controlsMusic && ((c.held&both)==both || s->modifier.ignore)) {
        s->stick={};
      } else {
        unsigned heldL=controlsMusic ? c.held&Deck::BassLock : 0;
        unsigned tapL=controlsMusic ? c.taps&Deck::BassLock : 0;
        c.held&=~heldL;c.taps&=~tapL;
        c.tilt=s->stick.resolve(now,roll,c.held,c.taps);
        c.held|=heldL;c.taps|=tapL;
      }
    }
    else s->stick = {};
    if (!controlsMusic && !s->profile.v[Profile::Keys]) {
      c.lt=c.rt=0;
      c.held &= ~3072u;
      c.taps &= ~3072u;
    }
  }
  float bands[5]{};
  if (spectrum && !direct) {
    env->GetFloatArrayRegion(spectrum,0,5,bands);
    c.spectrum=bands;
  }
  c.stage=&s->stage;
  c.sessionKit=sessionFx;
  auto pressed = c.held | (c.lt > .25f ? 1024u : 0u) | (c.rt > .25f ? 2048u : 0u);
  unsigned edges=c.taps | (pressed & ~s->previous);
  bool play=sessionFx && s->profile.v[Profile::DJ];
  bool mixing=controlsMusic && !direct && s->profile.v[Profile::DJ] &&
               s->profile.v[Profile::Volume] && mask!=0;
  if (mask>0) {
    bool fresh=false;
    for(int i=0;i<3;i++) if((mask&(1<<i)) && now-s->lanes[i].last<.28) fresh=true;
    mixing &= fresh;
  }
  if(mixing!=s->wasMixing) {
    s->voice={};s->jam={};s->deck={};s->modifier={};s->wasMixing=mixing;
  }
  if (mixing) {
    bool motionEnabled=s->profile.v[Profile::Motion]!=0;
    unsigned down=pressed, hit=edges;
    s->modifier.apply(now,down,hit,motionEnabled && selected!=1);
    if(motionEnabled && (down&Deck::Motion)) {
      c.hitL=c.hitR=0;
      c.rollL=c.rollR=-10;
    }
    s->deck.step(now,c,down,hit,s->stage.beat,s->field,s->pose,motionEnabled,
                 s->profile.amount(Profile::Volume),touch);
    // L3 already passed the long-press threshold before entering motion.
    if((down&Deck::Motion) && !(pressed&Deck::Motion)) s->deck.tilted=true;
    c.deckActive=true;
    c.freezeBeat=s->deck.gating;
  } else if (play) s->jam.prepare(c,edges,true,selected!=0,s->stage.beat.bpm,frames/s->sampleRate);
  else s->jam={};
  auto v = s->tick(input, output, frames, level, c, !direct, true);
  float volume = play ? std::sqrt(s->profile.amount(Profile::Volume)) : 0;
  // While controlling the song, only the D-pad and explicit gestures play instruments.
  s->voice.render(output, frames, s->sampleRate, volume, mixing ? (edges & 0xf0u) | s->deck.voiceHits : edges,
                  c.drag, s->field.landing, s->stage.beat.bpm,
                  c.tilt < 0 ? -c.tilt : mixing ? 0 : c.rx, c.held);
  if (play && !mixing) s->jam.render(output,frames,s->sampleRate,volume);
  if (play) {
    float peak=0;
    for (int i=0;i<frames*2;i++) {
      float a=std::abs(output[i]);
      if(a>.76f) output[i]=std::copysign(.76f+.23f*std::tanh((a-.76f)/.23f),output[i]);
      peak=std::max(peak,std::abs(output[i]));
    }
    v.wave=std::max(v.wave,std::min(1.f,peak*2.5f));
  }
  for (int i = 0; mask > 0 && i < 3; i++)
    if (mask & (1 << i)) {
      auto frame = switchMotor(v, i, mask != 3);
      env->SetByteArrayRegion(motors, i * 42, 42,
                              reinterpret_cast<jbyte *>(frame.data()));
    }
  for (int i = 0; i < frames * 2; i++)
    samples[i] = std::clamp(output[i], -1.f, 1.f) * 32767;
  env->SetShortArrayRegion(data, 0, frames * 2, samples);
  auto actions = c.events();
  if(mixing && (s->deck.voiceHits & (Deck::RiseVoice | Deck::RewindVoice))) actions|=1u<<22;
  if (s->touching) actions &= ~(1u << 21);
  s->touching = std::abs(c.drag) > .1f;
  if (s->field.open || s->field.candidate >= 0) {
    if (c.rollHitL) actions &= ~(1u << 19);
    if (c.rollHitR) actions &= ~(1u << 20);
  }
  auto &d=s->deck;
  float values[] = {v.wave,       v.phase,
                    float(v.low), float(v.high),
                    v.wet,        v.left,
                    v.right,      float(actions | (pressed & ~s->previous)),
                    c.lx,         c.ly,
                    c.rx,         c.ry,
                    s->field.spread, s->field.closing() ? s->field.lastSpeed : -1.f,
                    float(pressed), c.lt, c.rt, c.tilt, float(s->stage.beat.bpm),
                    d.cuts[0],d.cuts[1],d.cuts[2],d.cuts[3],d.cuts[4],d.width,
                    float(d.flags),float(d.division),float(d.progress),d.depth,float(d.sweep)};
  s->previous = pressed;
  env->SetFloatArrayRegion(stats, 0, sizeof(values)/sizeof(float), values);
  auto packet = v.nintendo();
  env->SetByteArrayRegion(hd, 0, 10, reinterpret_cast<jbyte *>(packet.data()));
  auto bytes = v.effects(light, trigger);
  env->SetByteArrayRegion(usb, 1, 47, reinterpret_cast<jbyte *>(bytes.data()));
}
