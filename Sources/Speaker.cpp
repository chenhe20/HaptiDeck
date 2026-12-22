#include "Engine.h"
#include <opus.h>
#include <algorithm>
#include <cmath>

// Two 10 ms constant-rate mono blocks per 64 haptic samples.
// The DualSense consumes a nominal 48 kHz stream on a 45 kHz clock.
struct UTCodec { OpusEncoder *encoder; float previous, gain; };
UTCodec *utCodecCreate(){
    int err;
    auto *enc=opus_encoder_create(48000,1,OPUS_APPLICATION_AUDIO,&err);
    if(!enc)return nullptr;
    if(opus_encoder_ctl(enc,OPUS_SET_BITRATE(24800))!=OPUS_OK ||
       opus_encoder_ctl(enc,OPUS_SET_VBR(0))!=OPUS_OK ||
       opus_encoder_ctl(enc,OPUS_SET_COMPLEXITY(5))!=OPUS_OK){
        opus_encoder_destroy(enc);return nullptr;
    }
    return new UTCodec{enc,0,0};
}
void utCodecDestroy(UTCodec *c){
    if(c){opus_encoder_destroy(c->encoder);delete c;}
}
int utEncode(UTCodec *c,const UTFrame *frames,float level,uint8_t *output){
    if(!c)return 0;
    float pcm[960];
    const float target=std::clamp(level,0.f,1.f);
    const float step=(target-c->gain)/320.f;
    int i=0;
    for(int n=0;n<64;n++)for(float input:frames[n].music.room){
        c->gain+=step;
        float x=input*c->gain;
        for(int j=1;j<=3;j++)pcm[i++]=c->previous+(x-c->previous)*j/3.f;
        c->previous=x;
    }
    c->gain=target;
    for(int block=0;block<2;block++)
        if(opus_encode_float(c->encoder,pcm+480*block,480,output+31*block,31)!=31)return 0;
    return 1;
}
#ifdef UT_TEST
int utDecodeTest(const uint8_t *data,float *decoded){
    int err;
    auto *decoder=opus_decoder_create(48000,1,&err);
    if(!decoder)return 0;
    int frames=0;
    for(int k=0;k<2;k++)frames+=opus_decode_float(decoder,data+k*31,31,decoded+k*480,480,0);
    opus_decoder_destroy(decoder);
    return frames;
}
#endif
