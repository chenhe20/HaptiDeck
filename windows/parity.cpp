#include "../portable/Player.hpp"
#include <cassert>
#include "PadInput.hpp"
#include <cstdio>
#include <cmath>
using namespace undertone;

void checkReports() {
  for(bool first:{false,true}){
    PadInput fused;
    for(unsigned i=0;i<1000;++i){
      auto at=100+i*70;
      // Each reader independently misses presses. Duplicate deliveries
      // can arrive in either order, and the two taps must stay distinct.
      fused.press(2,at,first);
      if(i%3)fused.press(2,at+1,!first);
      fused.press(2,at+3,first);
      fused.press(2,at+8,!first);
      fused.press(4,at+10,!first);
      assert(fused.strikes.take(at+12)==2 && fused.strikes.take(at+12)==2);
      assert(fused.strikes.take(at+12)==4 && !fused.strikes.take(at+12));
    }
  }
  PadInput chord;
  chord.press(3,90,false);
  chord.press(1,91,true);
  chord.press(2,92,true);
  assert(chord.strikes.take(94)==3 && !chord.strikes.take(94));
  puts("PASS: 6,000 interleaved HID and SDL presses, missed copies and chords");
  for (bool bluetooth : {false,true}) {
    uint8_t bytes[78]={};
    bytes[0]=bluetooth?0x31:1;
    auto p=bytes+(bluetooth?2:1);
    int n=bluetooth?78:64;
    p[32]=p[36]=128;
    p[0]=p[1]=p[2]=p[3]=128;
    {
      PadInput axis;
      p[0]=0; p[1]=255; p[2]=255; p[3]=0;
      axis.read(bytes,n,10);
      Controls c;
      axis.merge(c,11);
      assert(c.lx<-.99 && c.ly<-.99 && c.rx>.99 && c.ry>.99);
      p[0]=p[1]=p[2]=p[3]=128;
      axis.read(bytes,n,12);
      axis.merge(c,13);
      assert(!c.lx && !c.ly && !c.rx && !c.ry);
      p[1]=0;p[3]=255;
      axis.read(bytes,n,13);
      p[1]=p[3]=128;
      axis.read(bytes,n,14);
      axis.merge(c,15);
      assert(c.ly>.99 && c.ry<-.99);
      axis.merge(c,16);
      assert(!c.ly && !c.ry);
    }
    for (int bit=0;bit<19;++bit) {
      PadInput pad;
      p[7]=8;
      assert(pad.read(bytes,n,1));
      if (bit<4) p[7]|=16<<bit;
      else if (bit<8) p[7]=(bit-4)*2;
      else if (bit==10 || bit==11) p[bit-6]=225;
      else if (bit<16) p[8]=1<<(bit-8);
      else p[9]=1<<(bit-16);
      assert(pad.read(bytes,n,2));
      p[7]=8;p[8]=p[9]=p[4]=p[5]=0;
      assert(pad.read(bytes,n,3));
      Controls input;
      pad.merge(input,4);
      if (bit==10 || bit==11) assert((bit==10?input.lt:input.rt)>.8f);
      else assert(input.taps==(1u<<bit));
      input={};pad.merge(input,5);
      assert(!input.taps && !input.held && !input.lt && !input.rt);
    }
    PadInput burst;
    for(int j=0;j<12;j++){
      p[7]=(j==6?0x38:0x28);
      assert(burst.read(bytes,n,10));
      p[7]=8;
      assert(burst.read(bytes,n,10));
    }
    for(int j=0;j<12;j++){
      Controls press;
      burst.merge(press,11+10*j);
      assert(press.taps==(j==6?3u:2u));
    }
    assert(!burst.strikes.take(132));
    p[7]=0x48;
    burst.read(bytes,n,200);
    assert(burst.strikes.take(200)==4);
    burst.read(bytes,n,500);
    assert(!burst.strikes.take(500));
    p[7]=8;
    burst.read(bytes,n,501);
    burst.strikes.push(8,510);
    assert(!burst.strikes.take(701));
    PadInput pad;
    p[32]=0; p[33]=60;
    assert(pad.read(bytes,n,1) && (pad.ui & PadInput::Contact));
    p[33]=240;pad.read(bytes,n,2);
    assert((pad.ui & PadInput::Swipe) && pad.drag>0);
    p[33]=10;pad.read(bytes,n,3);
    assert((pad.ui & PadInput::LeftSwipe) && pad.drag<0);
    p[35]=32;pad.read(bytes,n,4);
    assert((pad.ui & PadInput::Down) && pad.drag<0);
    p[35]=0;pad.read(bytes,n,5);
    assert((pad.ui & PadInput::Up) && pad.drag>0);
    p[32]=128;pad.read(bytes,n,6);
    assert(pad.finger==-1 && !pad.read(bytes,12,7));
  }
  puts("Bluetooth and USB: 19 short taps, contact, four swipes and release passed");
}
int main() {
  checkReports();
  Performance kit;
  for(int i=0;i<6;++i) {
    kit.observe(.5*i,1,1);
    kit.observe(.5*i+.08,0,0);
  }
  assert(kit.locked && std::round(60/kit.quarter)==120);
  kit.observe(5,0,0);
  assert(!kit.locked);
  for(int key=0;key<19;key++){
    Player player;
    player.waveform=true;
    player.solo=true;
    Controls c;
    if(key==10) c.lt=.85f;
    else if(key==11) c.rt=.85f;
    else c.taps=1u<<key;
    float dry[960]={},wet[960]={},peak=0;
    for(int j=0;j<4;++j){
      auto p=player.tick(dry,wet,480,.54f,j?Controls{}:c);
      if(!j) assert(p.cue);
      for(auto x:wet)peak=std::max(peak,std::abs(x));
    }
    assert(peak>.001f);
    assert(player.stream.size()>=64);
  }
  Player fast;
  Controls c;
  float dry[960]={},wet[960]={};
  c.taps=1;
  auto first=fast.tick(dry,wet,480,.54f,c);
  c.taps=2;
  auto second=fast.tick(dry,wet,480,.54f,c);
  assert(first.cue && second.cue && first.b!=second.b);
  puts("Beat lock/reset, 19 voices on silence and consecutive 10 ms presses passed");
  Stage stage;
  Pulse v;
  stage.update(v,0,0,0,0,.8,.45);
  assert(stage.phase==Stage::Silent && !v.r && !v.force);
  stage.update(v,.02,.2,0,0,.8,.45);
  assert(stage.phase==Stage::Warm && v.b>v.r && v.rest==2);
  v.attack=.8f;
  stage.update(v,.04,.2,.8,.1,.8,.45);
  assert(stage.phase==Stage::Groove && v.hit>v.rest && v.force>v.rest);
  auto effect=v.effects(true,true);
  assert(effect[1]==4 && effect[10]==0x26 && effect[21]==0x21 && effect[45]==v.g);
  v.attack=0;
  stage.update(v,.09,0,0,0,.8,.45);
  assert(v.force && v.rest && v.effects(true,true)[21]==0x21);
  stage.update(v,.16,0,0,0,.8,.45);
  assert(!v.force && !v.rest && !v.hit);
  stage.update(v,.84,.2,0,.01,.8,.45);
  assert(stage.phase==Stage::Gap && !v.hit);
  v.attack=.9f;
  stage.update(v,.88,.2,.9,.4,.8,.45);
  assert(stage.phase==Stage::Drop && v.r==204 && v.g==196 && v.b==185);
  stage.update(v,1,.3,.3,0,0,0);
  assert(!v.r && !v.g && !v.b && !v.hit && !v.force);
  v={};stage={};
  for(int i=0;i<115;i++) stage.update(v,i*.02,.1,0,i>=50 ? (i-50)*.015 : 0,.8,.45);
  assert(stage.phase==Stage::Build);
  puts("All six lighting phases, brightness, strike and release passed");
  for(int key=0; key<19; ++key) {
    Player player;
    player.waveform=true;
    Controls pad;
    float src[1920],dst[1920];
    bool changed=false, feedback=false;
    for(int j=0;j<65;++j) {
      for(int i=0;i<1920;i++) src[i]=.25f*std::sin((i/2+j*960)*.035f);
      pad={};
      if(j==45) {
        if(key==10) pad.lt=.8f;
        else if(key==11) pad.rt=.8f;
        else pad.taps=1u<<key;
      }
      auto p=player.tick(src,dst,960,.54f,pad);
      if(j==45) feedback=p.left>0 || p.right>0;
      for(int i=0;i<1920;i++){
        assert(std::isfinite(dst[i]));
        if(j<45) assert(dst[i]==src[i]);
        if(j>=45 && std::abs(src[i]-dst[i])>.001f) changed=true;
      }
    }
    if(!changed || !feedback) { printf("key %d failed, changed=%d feedback=%d\n",key,changed,feedback);return 4; }
  }
  puts("19 buttons and triggers, neutral bypass and mixed samples passed");
  // Check the audible fundamental and reaction, not just a changed buffer.
  for(int gesture=0;gesture<3;++gesture){
    Player fx;
    fx.renderBpm=140;
    fx.profile.v[Profile::Volume]=32;
    fx.profile.v[Profile::DJ]=1;
    float a[960],b[960];
    double input=0,output=0;
    int crossings=0,first=-1;
    float prev=0;
    for(int j=0;j<100;++j){
      Controls pad;
      if(j>=30){
        if(gesture==0)pad.held=16;
        if(gesture==1)pad.ly=1;
        if(gesture==2)pad.ry=1;
      }
      for(int i=0;i<480;++i)a[2*i]=a[2*i+1]=.20f*std::sin(6.283185307*392*(i+480*j)/48000);
      fx.tick(a,b,480,0,pad);
      for(int i=0;i<480;++i){
        float x=a[2*i],y=b[2*i];
        if(j>=30 && first<0 && std::abs(y-x)>.002f)first=(j-30)*480+i;
        if(j>=50){
          crossings+=prev<0 && y>=0;
          input+=x*x;output+=y*y;
        }
        prev=y;
      }
    }
    printf("Gesture %d: %d Hz, RMS %.3f, onset %.2f ms within DSP\n",gesture,crossings*2,sqrt(output/input),first/48.);
    assert(first>=0 && first<480);
    if(gesture==2)assert(output<.12*input);
    else assert(crossings*2>=760 && crossings*2<=810);
  }
  Player room;
  room.speaker=true;
  float src[1920],dst[1920];
  for(int i=0;i<1920;i++) src[i]=.4f*std::sin((i/2)*.1f);
  for(int i=0;i<3;i++) room.tick(src,dst,960,.54f);
  auto codec=utCodecCreate();
  uint8_t packet[62]={};
  assert(codec && room.stream.size()>=64 && utEncode(codec,room.stream.data(),.3f,packet));
  float pcm[960]={};
  assert(utDecodeTest(packet,pcm)==960);
  assert(std::any_of(pcm,pcm+960,[](float x){return std::abs(x)>.00001f;}));
  utCodecDestroy(codec);
  puts("DualSense speaker Opus round trip passed");
}
