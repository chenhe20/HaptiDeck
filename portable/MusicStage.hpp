#pragma once
#include <algorithm>
#include <array>
#include <cmath>
#include <cstdint>

namespace undertone {
// Same onset window, seven-interval median and timeout as BeatGuide in Performance.swift.
struct BeatGuide {
  double last = -10, attackAt = -10, floor = 0;
  bool high = false;
  int count = 0, bpm = 140;
  std::array<double,7> intervals{};
  void observe(double t, float bass, float attack) {
    if (t-last > 2.4) { count=0; bpm=140; }
    if (attack>.18f) attackAt=t;
    bool rising=bass>.25f && (t-attackAt<.075 || bass>floor+.27);
    floor+=.28*(bass-floor);
    bool onset=rising && !high && t-last>.21;
    high=rising;
    if (!onset) return;
    double dt=t-last;
    last=t;
    if (dt>=1.3) return;
    while (dt>.52) dt*=.5;
    if (dt<.32) dt*=2;
    if (dt<.32 || dt>.52) return;
    intervals[count++%7]=dt;
    auto sorted=intervals;
    int n=std::min(7,count);
    std::sort(sorted.begin(),sorted.begin()+n);
    double median=sorted[n/2];
    if (std::count_if(sorted.begin(),sorted.begin()+n,
          [&](double v){return std::abs(v-median)<.044;})>=3)
      bpm=int(std::round(60/median));
  }
};

// A click is resolved on release. A long press uses the starting angle as zero.
struct StickHold {
  double began[2]={-1,-1};
  float origin[2]={}, angle=0;
  bool valid=false;
  float resolve(double now, float roll, uint32_t &held, uint32_t &taps) {
    if (roll < -4) valid=false;
    else {
      angle=valid ? angle+.28f*(roll-angle) : roll;
      valid=true;
    }
    float depth=0;
    for (int k=0;k<2;k++) {
      unsigned bit=1u<<(14+k);
      bool down=held&bit;
      if ((taps&bit) || (down && began[k]<0)) {
        began[k]=now;
        origin[k]=valid ? angle : -10;
      }
      held&=~bit;
      taps&=~bit;
      if (began[k]<0) continue;
      if (!down) {
        if (now-began[k]<.18) taps|=bit;
        began[k]=-1;
      } else if (!valid || origin[k]<-4) origin[k]=valid ? angle : -10;
      else if (now-began[k]>=.18 && depth==0)
        depth=(k ? -1 : 1)*std::clamp((std::abs(angle-origin[k])-.095f)/.56f,0.f,1.f);
    }
    return depth;
  }
};

// Stage.swift light phases, driven by the source meter even when PCM is unavailable.
struct MusicStage {
  BeatGuide beat;
  double hatAt=-10, snareAt=-10, kickAt=-10, rimAt=-10, rollAt=-10;
  double sixteenth=.107, triplet=.071;
  std::array<float,2> feedback(double now, uint32_t taps, uint32_t held) {
    if(taps&16) {hatAt=now; sixteenth=15./beat.bpm;}
    if(taps&32) snareAt=now;
    if(taps&64) kickAt=now;
    if(taps&128) rimAt=now;
    if(taps&8) {rollAt=now; triplet=10./beat.bpm;}
    float l=0,r=0;
    if(now-kickAt<.080) {l=now-kickAt<.045 ? 1.f:.45f; r=.28f;}
    if(now-snareAt<.045) {r=1; l=std::max(l,.34f);}
    if(now-rimAt<.018 || (now-rimAt>=.052 && now-rimAt<.075))
      l=std::max(l,now-rimAt<.018 ? .78f:.42f);
    double hat=now-hatAt;
    if((held&16) && hatAt>=0) hat=std::fmod(hat,sixteenth);
    if(hat<.019) r=std::max(r,.55f);
    double age=now-rollAt;
    if(rollAt>=0 && (age<3*triplet || (held&8)) && std::fmod(age,triplet)<.028) {
      auto &side=int(age/triplet)%2 ? l:r;
      side=std::max(side,.91f);
    }
    return {l,r};
  }
  float floor=0, fast=0, flash=0, build=0, old=0, recentAir=0, avgAir=0;
  double hit=-10, bassAt=-10, drop=-10, sound=-10, start=-1, window=-1;
  int hits=0, left=0, strike=0;
  float body=0;
  double fired=-1, changed=-1;
  bool hadBass=false;
  using Color=std::array<float,3>;
  Color lights(double now, float dt, float bass, float air, float attack,
               float input, float wet, float brightness) {
    if (input>.0003f || attack>.01f) {
      sound=now;
      if (start<0) { start=now; recentAir=avgAir=air; }
    }
    auto follow=[&](float &v,float x,float tau){v+=(x-v)*(1-std::exp(-dt/tau));};
    float level=std::min(1.f,.65f*bass+.32f*air+.27f*input);
    follow(fast,level,.21f);
    follow(floor,level,2.4f);
    flash*=std::exp(-dt/.115f);
    if (attack>.055f && old<.055f && now-hit>.21) {
      hit=now; ++hits; flash=std::min(1.f,.44f+1.6f*attack);
    }
    old=attack;
    if (hadBass && now-bassAt>.75 && now-bassAt<5) window=now+.18;
    if (now<window && bass>.3f && (attack>.14f || now-hit<.13) && now-drop>3.2) {
      drop=now; window=-1;
    }
    if (bass>.24f) {bassAt=now;hadBass=true;}
    follow(recentAir,air,.11f);
    follow(avgAir,air,1.1f);
    bool rising=recentAir>.065f && recentAir>avgAir*1.27f &&
                (fast>floor*1.2f || bass<.2f) && now-start>.8;
    build=std::clamp(build+dt*(rising ? .9f : -.62f),0.f,1.f);
    if (now-sound>.38) {
      start=-1; build=0;
      if(now-sound>5){hadBass=false;hits=0;}
      return {};
    }
    static constexpr Color palette[]={{80,0,175},{255,0,48},{0,204,170},{208,8,255}};
    static constexpr Color accents[]={{255,28,7},{0,255,150},{255,8,114},{255,148,0}};
    Color base;
    float gain=.76f, mix=0;
    if (now-drop<.74) {
      build=0; gain=1; base=now-drop<.105 ? Color{255,245,232}:Color{255,23,3};
    } else if (build>.53f) {
      base={255,40+120*build,80*(1-build)}; gain=std::min(1.f,build+.22f*flash);
    } else if (hadBass && now-bassAt>.68 && bass<.12f) base={5,1,10+14*air};
    else if (now-hit<1.25 || fast>.28f) {
      base=palette[(hits/4)%4]; gain=std::min(1.f,.12f+.35f*fast+.76f*flash); mix=.88f*flash;
    } else {
      float breath=.5f+.5f*float(std::sin(1.8*now));
      base={35+40*breath,4,95+55*breath};
    }
    constexpr Color tint={255,28,165};
    wet=std::clamp(wet,0.f,1.f);
    for(int i=0;i<3;i++){
      float v=base[i]*(1-mix)+accents[hits%4][i]*mix;
      base[i]=(v*(1-wet)+tint[i]*wet)*gain*brightness;
    }
    return base;
  }
  void triggers(double now,float bass,float attack,float input,float strength,
                int &l,int &r,int &pulse) {
    if(strength<=0 || input<=.0003f) {
      left=strike=l=r=pulse=0; body=0; fired=changed=-1; return;
    }
    r=std::max(1,int(std::round(strength*4.2f)));
    body=std::max(bass,body*.86f);
    int target=std::min(7,r+int(std::round(body*strength*4.6f)));
    if(now-changed>.085 || target>left){left=target;changed=now;}
    if(attack>.17f && now-fired>.14) {
      strike=std::min(7,r+std::max(1,int(std::round(attack*strength*5))));
      fired=now;
    }
    l=left; pulse=now-fired<.082 ? strike:0;
  }
};
}
