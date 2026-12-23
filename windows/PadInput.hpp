#pragma once
#include "../portable/Player.hpp"
#include <cstdint>

// DualSense extended input report. Track every edge before sampling the final
// button state; a press and release may both arrive between two audio blocks.
struct PadInput {
  enum : uint32_t { Swipe=1u<<21, Contact=1u<<22, Up=1u<<23, Down=1u<<24, LeftSwipe=1u<<25 };
  // Distinct reports preserve distinct strikes. A chord in one report
  // remains simultaneous. Never block HID or replay a suspended device.
  struct Strikes {
    struct Strike { uint64_t at; uint32_t mask; };
    std::array<Strike,64> items{};
    unsigned head=0,tail=0;
    void push(uint32_t mask,uint64_t now){
      if(!mask)return;
      if(head-tail==items.size())++tail;
      items[head++%items.size()]={now,mask};
    }
    uint32_t take(uint64_t now){
      while(tail!=head){
        auto item=items[tail++%items.size()];
        if(now-item.at<=160)return item.mask;
      }
      return 0;
    }
    void discard(){tail=head;}
  } strikes;
  // Windows delivers the same physical button on the raw HID and SDL
  // handles. Pair only across handles, one occurrence at a time. Never
  // debounce a second press from the same stream, even at the same time.
  struct Copies {
    struct Edge { uint64_t at; uint32_t mask; bool sdl; };
    std::array<Edge,64> pending{};
    unsigned first=0,end=0;
    uint32_t unique(uint32_t mask,uint64_t now,bool sdl) {
      if(!mask)return 0;
      while(first!=end){
        auto& e=pending[first%pending.size()];
        if(e.mask && now<=e.at+40)break;
        ++first;
      }
      for(auto i=first;i!=end && mask;++i){
        auto& e=pending[i%pending.size()];
        if(e.sdl==sdl || now+40<e.at || now>e.at+40)continue;
        auto shared=e.mask&mask;
        e.mask&=~shared;
        mask&=~shared;
      }
      if(mask){
        if(end-first==pending.size())++first;
        pending[end++%pending.size()]={now,mask,sdl};
      }
      return mask;
    }
  } copies;
  void press(uint32_t mask,uint64_t now,bool sdl){
    strikes.push(copies.unique(mask,now,sdl),now);
  }
  uint32_t held=0, ui=0;
  float lx=0,ly=0,rx=0,ry=0;
  // A short flick and its return to centre can arrive in one HID batch.
  std::array<float,4> excursion{};
  float lt=0,rt=0,peakL=0,peakR=0,drag=0;
  uint64_t last=0, lastSwipe=0;
  float x=0,y=0;
  uint64_t moved=0;
  int finger=-1,dir=0;

  void touch(int id,float nx,float ny,uint64_t now) {
    if (id<0) { finger=-1; dir=0; return; }
    if (id!=finger) { finger=id; x=nx; y=ny; moved=now; ui|=Contact; dir=0; return; }
    float dx=nx-x,dy=ny-y;
    if (std::abs(dx)*1920<4 && std::abs(dy)*1080<4) return;
    auto dt=std::clamp<uint64_t>(now-moved,3,80);
    moved=now;
    x=nx; y=ny;
    if (held&(1u<<17)) return;
    int next=std::abs(dx)>=std::abs(dy) ? (dx>0?1:-1) : (dy>0?2:-2);
    if (next!=dir || now-lastSwipe>350) {
      ui|=next==1 ? Swipe : next==-1 ? LeftSwipe : next==-2 ? Up : Down;
      lastSwipe=now; dir=next;
    }
    float velocity=std::clamp((std::abs(next)==1?dx*1920:-dy*1080)/(dt*3.45f),-1.f,1.f);
    if (std::abs(velocity)>std::abs(drag) || velocity*drag<0) drag=velocity;
  }
  bool read(const uint8_t* data,int n,uint64_t now) {
    if (!data || n<42) return false;
    int offset=data[0]==0x31 && n>=78 ? 2 : data[0]==1 && n>=64 ? 1 : 0;
    if (!offset) return false;
    // Missing reports must not turn a held key into a new strike.
    if(last && now-last>=120){finger=-1;dir=0;drag=0;}
    const auto* p=data+offset;
    auto axis=[](int byte) {
      float a=(byte-127.5f)/127.5f;
      return std::copysign(std::max(0.f,std::abs(a)-.12f)/.88f,a);
    };
    lx=axis(p[0]); ly=-axis(p[1]); rx=axis(p[2]); ry=-axis(p[3]);
    std::array<float,4> stick{lx,ly,rx,ry};
    for(size_t i=0;i<4;++i)
      if(std::abs(stick[i])>std::abs(excursion[i]))excursion[i]=stick[i];
    static constexpr uint32_t hat[]={1,3,2,6,4,12,8,9};
    unsigned d=p[7]&15;
    uint32_t mask=(p[7]>>4) | ((d<8?hat[d]:0)<<4) |
                  ((p[8]&0xf3u)<<8) | ((p[9]&7u)<<16);
    press(mask&~held,now,false);
    held=mask;
    lt=p[4]/255.f;rt=p[5]/255.f;
    peakL=std::max(lt,peakL); peakR=std::max(rt,peakR);
    const uint8_t *t=p+32;
    if (t[0]&128) t+=4;
    if (t[0]&128) touch(-1,0,0,now);
    else touch(t[0]&127,(t[1]+(t[2]&15)*256)/1920.f,
               ((t[2]>>4)+16*t[3])/1080.f,now);
    last=now;
    return true;
  }
  void merge(undertone::Controls &c, uint64_t now,bool takePress=true) {
    if (last && now-last<120) {
      c.held=held;
      auto axis=[&](float final,int i){return final==0 && std::abs(excursion[i])>.42f?excursion[i]:final;};
      c.lx=axis(lx,0); c.ly=axis(ly,1); c.rx=axis(rx,2); c.ry=axis(ry,3);
      c.lt=std::max(lt,peakL); c.rt=std::max(rt,peakR);
    }
    if(takePress && !c.taps)c.taps=strikes.take(now);
    if (std::abs(drag)>std::abs(c.drag)) c.drag=drag;
    excursion={};peakL=peakR=drag=0;
  }
};
