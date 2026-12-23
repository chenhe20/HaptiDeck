#pragma once
#include "PadInput.hpp"
namespace hdtest {
using namespace undertone;
inline Profile settings(int k){
  Profile p;
  p.v[Profile::Volume]=32;
  p.v[Profile::Tone]=3;
  if(k==24)p.pad=2;
  return p;
}
inline Controls report(PadInput& pad,int j){
    uint8_t bytes[78]={0x31};
    auto p=bytes+2;
    p[0]=p[1]=p[2]=p[3]=128;p[7]=8;p[32]=p[36]=128;
    int k=j/80,i=j%80;
    unsigned time=10*j+1;
    if(i==15 && k<19){
      if(k<4)p[7]|=16<<k;
      else if(k<8)p[7]=(k-4)*2;
      else if(k==10 || k==11)p[k-6]=255;
      else if(k<16)p[8]=1<<(k-8);
      else p[9]=1<<(k-16);
      pad.read(bytes,sizeof(bytes),time);
      p[7]=8;p[8]=p[9]=p[4]=p[5]=0;
    }
    if(k==19 && (i==14 || i==15)){p[32]=0;p[33]=i==14?5:200;}
    if(k==20 && i>=15 && i<40)p[3]=255;
    pad.read(bytes,sizeof(bytes),time+1);
    Controls c;pad.merge(c,time+1);
    if(k==21 && i>=15 && i<40)c.room=.8f;
    if(k==22 && i>=15 && i<40)c.echo=.9f;
    if(k==23 && i==15)c.hitL=1;
    if(k==24)c.rollL=c.rollR=i>=15 && i<45?.8f:0;
    return c;
}
}
