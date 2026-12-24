#pragma once
#include <algorithm>
#include <cmath>
#include <cstdint>

// Polyphonic voices for the ordinary player-session path. Only local
// oscillators and filtered noise are used. The player's audio stays in its EQ.
struct SessionVoice {
  static constexpr float tau=6.283185307f;
  float echo=1, position=0, velocity=0, envelope=0;
  float spacing=.21f, echoGain=1;
  int lastSend=0;
  float hat=1, snare=1, kick=1, rim=1, bell=1, dive=1, rewind=1, rise=1;
  float lastNoise=0, smooth=0, nextHat=0;
  uint32_t seed=37;
  static float fade(float t,float end) {
    return std::min({1.f,t*1200,(end-t)*400});
  }
  void render(float *out,int frames,float rate,float volume,unsigned taps,
              float drag,float landing,int bpm=140,float send=0,unsigned held=0) {
    if (volume<=0) { *this={}; return; }
    bpm=std::clamp(bpm,75,200);
    if(taps&16) {hat=0; nextHat=15.f/bpm;}
    if(taps&32) snare=0;
    if(taps&64) kick=0;
    if(taps&128) rim=0;
    if(taps&2) dive=0;
    if(taps&4096) rewind=0;
    if(taps&8192) rise=0;
    if(taps&32768) bell=0;
    int side=std::abs(send)>.15f ? (send>0 ? 1:-1):0;
    bool dub=(taps&4) || (landing>=0 && landing<.32f);
    if(dub || (side && (side!=lastSend || echo>=.72f))) {
      spacing=(side<0 ? 15.f : side>0 ? 45.f : 30.f)/bpm;
      echoGain=dub ? 1:std::abs(send);
      echo=0;
    }
    lastSend=side;
    bool dragging=std::abs(drag)>.04f;
    if(!dragging && envelope<.0001f && echo>=.72f && !(held&16) &&
       hat>=.06f && snare>=.18f && kick>=.31f && rim>=.09f &&
       bell>=.48f && dive>=.32f && rewind>=.32f && rise>=.44f) return;
    float dt=1/rate;
    for(int i=0;i<frames;i++) {
      float l=0,r=0;
      if(dragging || envelope>.00001f) {
        velocity+=((dragging?drag:0)-velocity)*dt*250;
        float energy=std::abs(velocity);
        envelope+=(energy-envelope)*dt*(energy>envelope?320:115);
        position+=velocity*dt*1800;
        if(std::abs(position)>tau) position-=std::copysign(tau,position);
        float phase=position+.85f*std::sin(3*position);
        l=r=.16f*envelope*(std::sin(phase)+.31f*std::sin(4*phase));
      }
      if(echo<.72f) {
        int beat=int(echo/spacing);
        float t=echo-beat*spacing;
        float hit=.19f*std::exp(-24*t)*(1-std::exp(-530*t))*
            std::sin(tau*(178*t+1.8f*(1-std::exp(-72*t))));
        hit*=(echoGain/(1<<beat))*std::min(1.f,(.72f-echo)*200);
        l+=(beat&1?.27f:1.f)*hit;
        r+=(beat&1?1.f:.27f)*hit;
      }
      if((held&16) && nextHat<=0) {hat=0; nextHat=15.f/bpm;}
      seed=1664525*seed+1013904223;
      float noise=float(int32_t(seed))/2147483648.f;
      float bright=noise-lastNoise;
      lastNoise=noise;
      smooth+=.27f*(noise-smooth);
      float mono=0;
      if(hat<.06f)
        r+=.16f*bright*std::exp(-65*hat)*fade(hat,.06f);
      if(snare<.18f)
        mono+=(.35f*(noise-smooth)+.21f*std::sin(tau*193*snare))*
              std::exp(-22*snare)*fade(snare,.18f);
      if(kick<.31f) {
        float phase=tau*(54*kick+2.6f*(1-std::exp(-55*kick)));
        mono+=(.48f*std::sin(phase)+.14f*std::sin(2*phase))*std::exp(-11*kick)*fade(kick,.31f);
      }
      if(rim<.09f)
        l+=.38f*(std::sin(tau*820*rim)+.45f*std::sin(tau*1690*rim))*
           std::exp(-53*rim)*fade(rim,.09f);
      if(bell<.48f) {
        float body=.24f*std::exp(-9*bell)*fade(bell,.48f);
        l+=body*std::sin(tau*494*bell+.8f*std::sin(tau*1481*bell));
        r+=body*std::sin(tau*498*bell+.6f*std::sin(tau*1183*bell));
      }
      if(dive<.32f)
        mono+=.32f*std::sin(tau*(235*dive-320*dive*dive))*std::exp(-5*dive)*fade(dive,.32f);
      if(rewind<.32f) {
        float x=.16f*std::sin(tau*(380*rewind+970*rewind*rewind)+2*std::sin(103*rewind))*
                std::sin(tau*rewind/.64f);
        l+=x*(1-rewind*3); r+=x*(rewind*3);
      }
      if(rise<.44f)
        mono+=rise*.7f*(noise-smooth)*fade(rise,.44f);
      out[2*i]+=volume*std::clamp(l+mono,-.8f,.8f);
      out[2*i+1]+=volume*std::clamp(r+mono,-.8f,.8f);
      echo+=dt; nextHat-=dt;
      hat+=dt; snare+=dt; kick+=dt; rim+=dt;
      bell+=dt; dive+=dt; rewind+=dt; rise+=dt;
    }
  }
};
