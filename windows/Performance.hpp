#pragma once
#include <array>
#include <algorithm>
#include <cmath>
#include <cstdint>
#include <vector>

namespace undertone {
// DualSense performance layer, corresponding to BeatGuide, TriggerVoice and
// PlayEngine in Sources/Performance.swift. One 15 kHz voice bus feeds Remix.
struct Performance {
  enum Note { Kick, Clap, Scratch, Hat, Rim, Bell, Wood, Low, Minor, Fifth,
              Octave, Snare, Rewind, Rise, Glide, Brake, Crash, Muted, SubKick, Count };
  static constexpr double tau=6.283185307179586;
  using Bank=std::array<std::vector<float>,Count>;
  static Bank generate() {
    constexpr double durations[]={.18,.19,.31,.072,.10,.25,.12,.34,.34,.34,.34,.18,.38,.45,.30,.34,.40,.09,.24};
    Bank bank;
    for (int k=0;k<Count;k++) {
      uint32_t seed=280734;
      double lp=0,lo=0,d=durations[k];
      bank[k].resize(size_t(15000*d));
      for (size_t j=0;j<bank[k].size();j++) {
        double t=j/15000.,a=0,v=0;
        seed=seed*1664525u+1013904223u;
        double noise=seed/2147483648.-1;
        lp+=.73*(noise-lp);lo+=.34*(noise-lo);
        double air=lp-lo;
        auto tone=[&](double f){return std::sin(tau*f*t);};
        switch (k) {
          case SubKick:
            a=tau*(54*t+2.8*(1-exp(-78*t)));
            v=(.77*sin(a)+.24*sin(2*a))*exp(-15*t)+air*.5*exp(-190*t);break;
          case Kick:
            a=tau*(130*t+3.5*(1-exp(-85*t)));
            v=(.25*sin(a)+.55*sin(2*a)+.26*sin(3*a))*exp(-21*t)+.46*air*exp(-235*t); break;
          case Clap:
            for(double u:{t,t-.011,t-.024}) if(u>=0) a+=exp(-u*170);
            v=(1.1*air+.6*lo)*(a+.85*exp(-22*t));break;
          case Scratch:
            a=tau*(570*t-21*cos(tau*4*t));
            v=(.26*sin(a)+.16*sin(2*a)+.74*air)*pow(sin(.5*tau*t/d),1.4);break;
          case Hat:v=(1.5*air+.13*(tone(2639)+.66*tone(3521)+.46*tone(4343)))*exp(-t*66);break;
          case Rim:v=(.54*tone(870)+.29*tone(1763)+.17*tone(2410))*exp(-56*t)+air*exp(-135*t);break;
          case Bell:v=(.39*tone(548)+.29*tone(822)+.18*tone(1406)*exp(-24*t))*exp(-13*t);break;
          case Wood:v=(.52*tone(640)+.17*tone(1204)+.46*lo)*exp(-35*t);break;
          case Low: case Minor: case Fifth: case Octave: {
            constexpr double hz[]={220,261.6256,329.6276,440};
            a=tau*hz[k-Low]*t;
            v=(.32*sin(a)+.36*sin(2*a)+.15*sin(3*a)*exp(-18*t))*exp(-10*t);break;
          }
          case Snare:v=(.63*air+.55*lo)*exp(-21*t)+.48*tone(318)*exp(-38*t);break;
          case Rewind:
            a=tau*(1480*t-1400*t*t);
            v=(.3*sin(a)+.3*lo+.14*sin(2*a))*(.68+.32*tone(19))*exp(-2*t);break;
          case Rise:
            a=tau*(310*t+1230*t*t);
            v=(.2*sin(a)+.16*sin(a*1.5)+.52*air)*sin(.5*tau*t/d);break;
          case Glide:case Brake:
            a=tau*(k==Glide ? 150*t+480*t*t : 580*t-730*t*t);
            v=(.32*sin(a)+.28*sin(2*a)+.15*sin(3*a))*exp(-5*t);break;
          case Crash:v=(.81*air+.095*tone(2149)+.052*tone(3233))*exp(-10*t);break;
          case Muted:v=(.65*tone(391)+.2*tone(779)+.26*lo)*exp(-48*t);break;
        }
        bank[k][j]=float(v*std::min({1.,t*1100,(d-t)*140}));
      }
    }
    return bank;
  }
  static const Bank& bank(){ static const Bank b=generate(); return b; }
  const Bank& samples=bank();
  struct Trigger {
    double phase=0,depth=0,gain=0;
    double sample(double pressure,bool lead) {
      double target=std::clamp((pressure-.09)/.91,0.,1.);
      depth+=.003*(target-depth);
      double amp=target>0 ? .14+.86*sqrt(target) : 0;
      gain+=(amp-gain)*(amp>gain?.011:.005);
      if(gain<.0001 && !target){phase=gain=0;return 0;}
      phase+=tau*(lead ? 440. : 110*exp2(depth))/15000;
      if(phase>tau) phase-=tau;
      return gain*(lead ? .34*sin(phase)+depth*(.19*sin(phase*2)+.10*sin(phase*3)) :
                          .14*sin(phase)+.35*sin(phase*2)+.18*sin(phase*3));
    }
  } left,right;
  double quarter=60./140,last=-10,attackAt=-10,floor=0;
  bool high=false,locked=false;
  std::array<double,7> recent{};
  unsigned count=0;
  void observe(double now,double bass,double attack) {
    if(now-last>2.4) {count=0;quarter=60./140;locked=false;}
    if(attack>.18) attackAt=now;
    bool hit=bass>.25 && (now-attackAt<.075 || bass>floor+.27),edge=hit&&!high;
    floor+=.28*(bass-floor); high=hit;
    double delta=now-last;
    if(!edge || delta<=.21) return;
    last=now;
    if(delta>=1.3) return;
    while(delta>.52) delta*=.5;
    if(delta<.32) delta*=2;
    if(delta<.32 || delta>.52) return;
    recent[count++%7]=delta;
    auto sorted=recent;
    int n=std::min(count,7u);
    std::sort(sorted.begin(),sorted.begin()+n);
    double m=sorted[n/2];
    if(std::count_if(sorted.begin(),sorted.begin()+n,[&](double x){return std::abs(x-m)<.044;})>=3){
      quarter=m;locked=true;
    }
  }
  struct Event { Note note; int index; double gain; };
  std::array<Event,16> events{};
  int active=0;
  double hat=0,snare=0;
  bool armL=true,armR=true;
  void add(Note note,double level,double delay=0) {
    if(active==16){std::move(events.begin()+1,events.end(),events.begin());--active;}
    events[active++]={note,-int(delay*15000),level};
  }
  void roll(double level,double delay) {
    add(Hat,level,delay);add(Hat,.54*level,delay+quarter/6);add(Hat,.77*level,delay+quarter/3);
  }
  void start(uint32_t taps,uint32_t held,double now,int tone,double power) {
    double wait=quarter/4-fmod(now-last,quarter/4);
    if(!locked || now-last>=1.2 || wait>=.03)wait=0;
    constexpr Note keys[]={Scratch,Kick,Clap,Hat,Octave,Fifth,Low,Minor,Hat,Snare,
                           Low,Low,Rewind,Rise,Rim,Bell,Crash,Brake,Muted};
    for(int i=0;i<19;i++) if((taps & (1u<<i)) && i!=10 && i!=11) {
      if(i==3) roll(.93,wait);
      else add(keys[i],i==0||i==2?.72:i==1?.94:i==15?.65:.8,wait);
      if(i==8)hat=now+quarter/4;
      if(i==9)snare=now+quarter/2;
    }
    if((held&256) && now>=hat){add(Hat,.66,wait);hat=std::max(now+.04,hat+quarter/4);}
    if((held&512) && now>=snare){add(Snare,.66,wait);snare=std::max(now+.08,snare+quarter/2);}
    if(power>0){
      constexpr Note types[]={Hat,Hat,Rim,Clap,Bell,Wood};
      constexpr double gain[]={1,1,.76,.85,.62,.8};
      tone=std::clamp(tone,0,5);
      if(tone==1)roll(power,0);else add(types[tone],power*gain[tone]);
    }
  }
  void joyDrum(int tone,double power,bool together) {
    switch(tone) {
      case 0:add(SubKick,power);add(Kick,power*.35);break;
      case 1:add(Snare,power*.88);break;
      case 2:case 3:
        add(Rim,power);
        if(tone==3 && power>.79 && !together)roll(power*.73,0);
        break;
      case 4:add(Clap,power*.85);break;
      case 5:add(Hat,power);break;
      case 6:roll(power,0);break;
      case 7:add(Bell,power*.62);break;
      default:add(Wood,power*.8);break;
    }
  }
  float sample(float lt,float rt,float volume) {
    double v=left.sample(lt,false)+right.sample(rt,true);
    int keep=0;
    for(int i=0;i<active;i++){
      auto e=events[i];
      auto& data=samples[e.note];
      if(e.index>=0)v+=data[e.index]*e.gain;
      if(++e.index<int(data.size()))events[keep++]=e;
    }
    active=keep;
    return float(.52*tanh(v*1.55)*volume);
  }
};
} // namespace undertone
