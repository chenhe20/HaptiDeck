#pragma once
#include <stdint.h>
#ifdef __cplusplus
extern "C" {
#endif
typedef struct UTRemix UTRemix;
UTRemix *utRemixCreate(double rate);
void utRemixDestroy(UTRemix *);
void utRemixControl(UTRemix *, uint32_t taps, uint32_t held, float lx, float ly, float rx, float ry,
                    float left, float right, float amount, float bpm);
void utDeck(UTRemix *,float scratch,float room,float echo);
// landing: -1 holds the current transition, 0...1 fires a soft-to-hard return.
void utJoyField(UTRemix *,float spread,float landing,int active);
float utRemixWet(UTRemix *);
float utRemixCutoff(UTRemix *);
void utRemixVoice(UTRemix *, const float *samples, int count);
void utRemixProcess(UTRemix *, const float *src, float *dst, int frames);
// For a player that already renders the dry signal, emit only the FX return.
void utRemixReturn(UTRemix *, const float *src, float *dst, int frames);
uint64_t utRemixFrames(UTRemix *);
uint64_t utRemixChanged(UTRemix *);
uint64_t utRemixSignal(UTRemix *);
typedef struct UTBus UTBus;
typedef struct {
    float bass, attack, treble, pan, pitch, glide;
    float room[5];
} UTFeatures;
typedef struct { float left, right, impact, weight, accent, input; UTFeatures music; } UTFrame;
typedef struct {float hi,lo,l,r,ll,rr,lr;} UTPoint;
void utTrace(UTBus *,const float *l,const float *r,int stride,int frames);
int utTraceRead(UTBus *,UTPoint *dst,int size);
void utSpace(UTBus *bus, float width, float glide, int speaker);
typedef struct UTCodec UTCodec;
UTCodec *utCodecCreate(void);
void utCodecDestroy(UTCodec *codec);
int utEncode(UTCodec *codec,const UTFrame *frames,float level,uint8_t *output);
int utDecodeTest(const uint8_t *encoded,float *decoded);
UTBus *utCreate(double sampleRate);
void utDestroy(UTBus *bus);
void utParams(UTBus *bus, float level, float hit, float bass);
void utArticulation(UTBus *bus, float crisp, float density);
void utAnalyze(UTBus *bus, const float *l, const float *r, int stride, int count);
int utReadLive(UTBus *bus, UTFrame *dst, int n, int wait);
int utRead(UTBus *bus, UTFrame *dst, int n, int wait);
void utFlush(UTBus *bus);
// Write a 10-byte Switch 1 rumble packet. Transport pads to HID report size.
void utNintendo(uint8_t *out,uint8_t counter,float left,float right,float pitch,float attack,float accent,int single);
// Digital ZL/ZR to grip pulses. Bit 0 = left and bit 1 = right for live, held and taps.
// One zero-initialized state per controller. Absence of fresh input cancels a lane.
typedef struct {
    double start, pulse, release;
    float gain, rebound;
} UTShoulderLane;
typedef struct {
    UTShoulderLane lane[2];
    double last, paired;
    uint8_t down, blocked;
} UTShoulders;
typedef struct { float left, right, impact, weight, accent; } UTShoulderCue;
UTShoulderCue utNintendoShoulders(UTShoulders *state,double now,uint8_t live,uint8_t held,
                                 uint8_t taps,float level,float bass,float attack,int bpm);
void utChecksum(uint8_t *report, int length);
#ifdef __cplusplus
}
#endif
