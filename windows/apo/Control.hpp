#pragma once
#include <windows.h>
#include <algorithm>
#include <cmath>
#include <string>
#include <aclapi.h>
#include <sddl.h>
#include "../../portable/Player.hpp"

namespace deck {
inline constexpr GUID effectId={0xb4ec89b1,0xd03c,0x4519,{0xac,0x55,0x39,0xaf,0xaa,0xde,0x71,0x20}};
// Control state, ordered gestures and derived meters. No samples, pointers or
// commands. The endpoint owns the page. The panel never creates a global page.
struct Page {
  LONG magic,heartbeat,seq,held,lx,ly,rx,ry,lt,rt,drag,room,echo,amount,bpm;
  LONG pad,options,tone,toneL,toneR,rollL,rollR,pose;
  LONG strength,punch,weight,crisp,density,width,glide;
  struct Event { LONG at,taps,left,right,roll,drag; };
  static constexpr unsigned capacity=64;
  Event events[capacity];
  LONG head,tail,dropped,delivered;
  // Single producer (render) and single consumer (panel). Values are
  // quantized. Neither PCM nor arbitrary addresses cross this boundary.
  struct Meter { LONG peak[13], at; };
  Meter meters[32];
  LONG produced,consumed;
};
struct Channel {
  static constexpr LONG tag=0x48445033;
  HANDLE h=nullptr;
  Page* p=nullptr;
  LONG last=0;
  Channel()=default;
  Channel(const Channel&)=delete;
  ~Channel(){close();}
  void close(){
    if(p) UnmapViewOfFile(p);
    if(h)CloseHandle(h);
    h=nullptr;p=nullptr;last=0;
  }
  static std::wstring name(const std::wstring& endpoint) {
    return L"Global\\HaptiDeck.Stereo.3."+endpoint;
  }
  bool create(const std::wstring& path){
    close();
    PSECURITY_DESCRIPTOR sd=nullptr;
    if(!ConvertStringSecurityDescriptorToSecurityDescriptorW(
       L"D:P(A;;GA;;;SY)(A;;GA;;;LS)(A;;0x20006;;;IU)",SDDL_REVISION_1,&sd,nullptr))return false;
    SECURITY_ATTRIBUTES sa{sizeof(sa),sd,FALSE};
    h=CreateFileMappingW(INVALID_HANDLE_VALUE,&sa,PAGE_READWRITE,0,sizeof(Page),path.c_str());
    bool exists=GetLastError()==ERROR_ALREADY_EXISTS;
    LocalFree(sd);
    if(!h || exists){close();return false;}
    p=static_cast<Page*>(MapViewOfFile(h,FILE_MAP_WRITE,0,0,sizeof(Page)));
    if(!p){close();return false;}
    InterlockedExchange(&p->magic,tag);
    return true;
  }
  bool open(const std::wstring& path){
    close();
    h=OpenFileMappingW(READ_CONTROL|FILE_MAP_READ|FILE_MAP_WRITE,FALSE,path.c_str());
    if(!h)return false;
    if(path.rfind(L"Global\\",0)==0){
      PSID sid=nullptr;PSECURITY_DESCRIPTOR sd=nullptr;
      bool trusted=GetSecurityInfo(h,SE_KERNEL_OBJECT,OWNER_SECURITY_INFORMATION,
          &sid,nullptr,nullptr,nullptr,&sd)==ERROR_SUCCESS && sid &&
          (IsWellKnownSid(sid,WinLocalServiceSid)||IsWellKnownSid(sid,WinLocalSystemSid));
      if(sd)LocalFree(sd);
      if(!trusted){close();return false;}
    }
    p=static_cast<Page*>(MapViewOfFile(h,FILE_MAP_WRITE,0,0,sizeof(Page)));
    if(!p || read(p->magic)!=tag){close();return false;}
    last=read(p->heartbeat);
    return true;
  }
  static LONG read(LONG& x){return InterlockedCompareExchange(&x,0,0);}
  static float unit(LONG x){return std::clamp(x,-10000L,10000L)/10000.f;}
  static LONG encode(float x){return std::isfinite(x)?LONG(std::round(std::clamp(x,-1.f,1.f)*10000)):0;}
  // Single writer and reader. Busy/full queues never block the audio host.
  // The consumer rejects stale data, out-of-range values and counter jumps.
  void publish(const std::array<float,13>& data) {
    if(!p)return;
    unsigned h=read(p->produced),t=read(p->consumed);
    if(h-t>=32)return;
    auto& m=p->meters[h%32];
    for(int i=0;i<13;i++)InterlockedExchange(&m.peak[i],encode(data[i]));
    InterlockedExchange(&m.at,LONG(GetTickCount()));
    InterlockedExchange(&p->produced,LONG(h+1));
  }
  bool meters(std::array<float,13>& data) {
    if(!p)return false;
    unsigned h=read(p->produced),t=read(p->consumed);
    if(h-t>32)t=h;
    DWORD now=GetTickCount();
    bool any=false;
    data.fill(0);
    while(t!=h) {
      auto& m=p->meters[t++%32];
      if(DWORD(now-read(m.at))>90)continue;
      any=true;
      for(int i=0;i<13;i++){
        float x=unit(read(m.peak[i]));
        if(i==9 || i==11)data[i]=x;
        else if(i==10){if(std::abs(x)>std::abs(data[i]))data[i]=x;}
        else data[i]=std::max(data[i],x);
      }
    }
    InterlockedExchange(&p->consumed,LONG(t));
    return any;
  }
  void discard() {
    if (p) InterlockedExchange(&p->tail,read(p->head));
  }
  // Consume one consistent snapshot. An in-progress write is deferred, never
  // waited on. A tap and a wrist strike are one-shot across render callbacks.
  bool receive(undertone::Controls& c,undertone::Profile& profile,int& bpm) {
    if(!p)return false;
    LONG seq=read(p->seq);
    if(seq&1)return false;
    unsigned head=read(p->head),tail=read(p->tail);
    if (head-tail>Page::capacity) tail=head-Page::capacity;
    if (seq==last && tail==head) return false;
    using P=undertone::Profile;
    auto value=[](LONG& x){return unit(read(x));};
    auto positive=[&](LONG& x){return std::max(0.f,value(x));};
    undertone::Controls next;
    next.held=read(p->held)&0x73fff;
    next.lx=value(p->lx);next.ly=value(p->ly);next.rx=value(p->rx);next.ry=value(p->ry);
    next.lt=positive(p->lt);next.rt=positive(p->rt);next.drag=value(p->drag);
    next.room=positive(p->room);next.echo=positive(p->echo);
    next.rollL=4*value(p->rollL);next.rollR=4*value(p->rollR);
    auto flags=read(p->pose);
    next.unstable=flags&1;next.turning=flags&2;next.flippedL=flags&4;next.flippedR=flags&8;
    next.rollHitL=flags&16;next.rollHitR=flags&32;
    P settings;
    settings.pad=std::clamp(read(p->pad),0L,4L);
    auto options=read(p->options);
    settings.v[P::DJ]=options&1;settings.v[P::Keys]=(options>>1)&1;
    settings.v[P::Motion]=(options>>2)&1;settings.v[P::Drums]=(options>>3)&1;
    settings.v[P::Tone]=std::clamp(read(p->tone),0L,5L);
    settings.v[P::ToneL]=std::clamp(read(p->toneL),0L,8L);
    settings.v[P::ToneR]=std::clamp(read(p->toneR),0L,8L);
    settings.v[P::Volume]=std::clamp(read(p->amount),0L,100L);
    int tempo=std::clamp(read(p->bpm),75L,200L);
    auto percent=[&](LONG& x){return std::clamp(read(x),0L,100L);};
    settings.v[P::Strength]=percent(p->strength);settings.v[P::Punch]=percent(p->punch);
    settings.v[P::Weight]=percent(p->weight);settings.v[P::Crisp]=percent(p->crisp);
    settings.v[P::Density]=percent(p->density);settings.v[P::Width]=percent(p->width);
    settings.v[P::Glide]=percent(p->glide);
    bool event=false;
    float drag=next.drag;
    const DWORD now=GetTickCount();
    while(tail!=head) {
      auto& e=p->events[tail++ % Page::capacity];
      if (DWORD(now-read(e.at))>160) continue;
      next.taps=read(e.taps)&0x7ffff;
      next.hitL=positive(e.left); next.hitR=positive(e.right);
      next.rollHitL=read(e.roll)&1; next.rollHitR=read(e.roll)&2;
      float motion=value(e.drag);
      if(motion!=0)drag=motion;
      event=true;
      // Continuous touch motion may precede a button in the same block.
      // Consume it with the press, never delay a button behind a swipe.
      if(next.taps || next.hitL || next.hitR)break;
    }
    next.drag=drag;
    if(seq!=read(p->seq))return false;
    InterlockedExchange(&p->tail,LONG(tail));
    if(event)InterlockedIncrement(&p->delivered);
    if(!event && last==seq)return false;
    last=seq;
    profile=settings;c=next;bpm=tempo;
    return true;
  }
  void send(const undertone::Controls& c,const undertone::Profile& profile,int bpm) {
    using P=undertone::Profile;
    const auto& v=profile.v;
    if(!p)return;
    LONG seq=read(p->seq);
    InterlockedExchange(&p->seq,seq|1);
    const int options=(!!v[P::DJ])|(!!v[P::Keys]<<1)|(!!v[P::Motion]<<2)|(!!v[P::Drums]<<3);
    if (!v[P::Volume] || read(p->pad)!=profile.pad || read(p->options)!=options) discard();
    InterlockedExchange(&p->held,LONG(c.held&0x73fffu));
    InterlockedExchange(&p->lx,encode(c.lx));InterlockedExchange(&p->ly,encode(c.ly));
    InterlockedExchange(&p->rx,encode(c.rx));InterlockedExchange(&p->ry,encode(c.ry));
    InterlockedExchange(&p->lt,encode(c.lt));InterlockedExchange(&p->rt,encode(c.rt));
    InterlockedExchange(&p->drag,encode(c.drag));InterlockedExchange(&p->room,encode(c.room));
    InterlockedExchange(&p->echo,encode(c.echo));InterlockedExchange(&p->amount,v[P::Volume]);
    InterlockedExchange(&p->pad,profile.pad);
    InterlockedExchange(&p->options,options);
    InterlockedExchange(&p->strength,v[P::Strength]);InterlockedExchange(&p->punch,v[P::Punch]);
    InterlockedExchange(&p->weight,v[P::Weight]);InterlockedExchange(&p->crisp,v[P::Crisp]);
    InterlockedExchange(&p->density,v[P::Density]);InterlockedExchange(&p->width,v[P::Width]);
    InterlockedExchange(&p->glide,v[P::Glide]);
    InterlockedExchange(&p->tone,v[P::Tone]);
    InterlockedExchange(&p->toneL,v[P::ToneL]);InterlockedExchange(&p->toneR,v[P::ToneR]);

    InterlockedExchange(&p->rollL,encode(c.rollL/4));InterlockedExchange(&p->rollR,encode(c.rollR/4));
    InterlockedExchange(&p->pose,int(c.unstable)|(c.turning<<1)|(c.flippedL<<2)|(c.flippedR<<3)|
                                    (c.rollHitL<<4)|(c.rollHitR<<5));
    InterlockedExchange(&p->bpm,LONG(std::clamp(bpm,75,200)));
    // Keep the latest drag in the snapshot and latch at most one standalone
    // swipe. A busy touchpad must never evict discrete taps from the FIFO.
    if(v[P::Volume] && (c.taps || c.hitL>0 || c.hitR>0 ||
                       (c.drag!=0 && read(p->head)==read(p->tail)))) {
      unsigned head=read(p->head), tail=read(p->tail);
      if(head-tail>=Page::capacity) InterlockedIncrement(&p->dropped);
      auto &e=p->events[head % Page::capacity];
      InterlockedExchange(&e.at,LONG(GetTickCount()));
      InterlockedExchange(&e.taps,LONG(c.taps&0x7ffff));
      InterlockedExchange(&e.left,encode(c.hitL));InterlockedExchange(&e.right,encode(c.hitR));
      InterlockedExchange(&e.roll,int(c.rollHitL)|(c.rollHitR<<1));
      InterlockedExchange(&e.drag,encode(c.drag));
      InterlockedExchange(&p->head,LONG(head+1));
    }
    InterlockedIncrement(&p->seq);
  }
};
}
