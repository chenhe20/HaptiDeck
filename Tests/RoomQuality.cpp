// Synthetic signals only. Decode both Opus blocks through one continuous
// decoder, as a receiver would. No audio device or controller is opened.
#include "Engine.h"
#include <opus.h>
#include <cmath>
#include <cstdio>
#include <vector>
#include <algorithm>
#include <cassert>
static double trial(int rate,int freq,bool side,bool jitter=false){
    auto bus=utCreate(rate);
    utSpace(bus,.78f,.72f,1);
    auto enc=utCodecCreate();
    int err;
    auto dec=opus_decoder_create(48000,1,&err);
    assert(enc && dec && !err);
    double energy=0,peak=0;
    int samples=0,previous=0,shortReads=0;
    for(int tick=1;tick<=96;tick++){
        int end=int((tick*64.0+(jitter ? (tick%3==0 ? -12:2):0))*rate/3000+0.5);
        std::vector<float> left(end-previous),right(left.size());
        for(int i=previous;i<end;i++){
            float v=.16*std::sin(6.283185307179586*freq*i/rate);
            left[i-previous]=v;right[i-previous]=side ? -v:v;
        }
        previous=end;
        utAnalyze(bus,left.data(),right.data(),1,int(left.size()));
        UTFrame block[64]{};
#ifdef BASELINE
        int n=utRead(bus,block,64,0);
#else
        int n=utReadLive(bus,block,64,0);
#endif
        if(tick>5 && n<64) shortReads++;
        uint8_t bytes[62];
        assert(utEncode(enc,block,.30f,bytes));
        for(int k=0;k<2;k++){
            float pcm[480];
            int got=opus_decode_float(dec,bytes+31*k,31,pcm,480,0);
            assert(got==480);
            if(tick<16) continue;
            for(float x:pcm){energy+=x*x;peak=std::max(peak,std::abs(double(x)));samples++;}
        }
    }
    double rms=10*std::log10(std::max(1e-12,energy/samples));
    printf("%5d Hz   %s %5d Hz   rms %6.1f dBFS   peak %.4f   short blocks %d\n",rate,side?"side":"mid ",freq,rms,peak,shortReads);
    utCodecDestroy(enc);opus_decoder_destroy(dec);utDestroy(bus);
#ifndef BASELINE
    assert(peak<.25 && shortReads==0);
#endif
    return rms;
}
int main(){
    for(int rate:{44100,48000,96000}){
        double body=trial(rate,660,false,true);
        double hiss=trial(rate,5000,true);
        double bass=trial(rate,60,false);
        double side=trial(rate,660,true);
        double alias=trial(rate,13100,false);
#ifndef BASELINE
        assert(body>-42 && body< -22 && body-hiss>28 && body-bass>17 && body-side>7 && body-alias>40);
#endif
    }
}
