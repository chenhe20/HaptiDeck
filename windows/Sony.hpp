#pragma once
#include <SDL3/SDL.h>
#include <SDL3/SDL_hidapi.h>
#include "../portable/Player.hpp"
#include <atomic>
#include <condition_variable>
#include <deque>
#include <mutex>
#include <thread>

// One owner for the Bluetooth sequence number, CRC, routing and waveform clock.
// Callers only submit frames. HID writes can block and must never pace the UI.
struct Sony {
  using Pulse=undertone::Pulse;
  using Writer=int (*)(SDL_hid_device*,const Uint8*,size_t);
  SDL_hid_device* hid=nullptr;
  std::atomic<bool> fallback{false};
  std::atomic<bool> failed{false};
  // Some Windows radios acknowledge writes while inbound reports stall.
  // Measure actual input progress as well as the duration of HID writes.
  struct InputHealth {
    Uint64 began=0,last=0;
    unsigned count=0;
    bool slow=false;
    bool update(Uint64 now,unsigned reports) {
      if(!began)began=last=now;
      if(now-last>=95)slow=true;
      if(reports){last=now;count+=reports;}
      if(now-began>=500){
        if(count<16)slow=true;
        else if(count>=42 && now-last<45)slow=false;
        count=0;began=now;
      }
      return slow;
    }
  } inputHealth;
  std::atomic<bool> congested{false};
  void observeInput(Uint64 now,unsigned reports){
    congested=inputHealth.update(now,reports);
  }
  struct Settings {
    bool lights=false,triggers=false,speaker=false,basic=false;
    float volume=0;
    unsigned delay=0;
    float brightness=.8f,force=.45f;
    float strength=.54f;
  };
  // The first 54% follows the Mac profile, including the default. Above
  // that, use the remaining actuator headroom on bass attacks. Work on
  // the two grip channels together so panning and exact zeros survive.
  static float extra(float strength){
    return std::clamp((strength-.54f)/.46f,0.f,1.f);
  }
  static void punch(UTFrame& frame,float amount){
    if(amount<=0 || frame.impact<=0)return;
    float peak=std::max(std::abs(frame.left),std::abs(frame.right));
    if(peak<1.e-7f || peak>=.98f)return;
    float attack=std::min(1.f,std::sqrt(frame.impact*2.5f));
    float gain=1+amount*attack*(1.15f+.45f*std::min(1.f,frame.music.bass*2));
    float target=peak*gain;
    if(target>.68f)target=.68f+.30f*std::tanh((target-.68f)/.30f);
    float scale=std::max(1.f,target/peak);
    frame.left*=scale;
    frame.right*=scale;
  }
  struct Batch {
    Settings mode;
    Pulse p;
    std::array<UTFrame,64> frames{};
    bool ready=false;
  };
  static constexpr Uint64 period=64000000000ull/3000;
  // Prime once with a full Windows timer quantum of jitter headroom.
  static constexpr size_t margin=48;
  struct Queue {
    Settings mode;
    Pulse pulse;
    std::deque<UTFrame> pending;
    bool primed=false,dirty=false;
    undertone::Stage stage;
    double audioTime=0;
    // Compute the light show and trigger envelopes on the same 64 frames
    // that go to the actuators, including when the user selects a delay.
    void sync(Batch& b){
      Pulse grip;
      float input=0,bass=0,air=0;
      for(const auto& f:b.frames){
        grip.left=std::max(grip.left,std::abs(f.left));
        grip.right=std::max(grip.right,std::abs(f.right));
        grip.impact=std::max(grip.impact,f.impact);
        grip.attack=std::max(grip.attack,f.music.attack);
        input=std::max(input,f.input);
        bass=std::max(bass,f.music.bass);
        air=std::max(air,f.music.treble);
      }
      grip.wet=b.p.wet;
      audioTime+=64./3000;
      stage.update(grip,audioTime,input,bass,air,mode.lights?mode.brightness:0,mode.triggers?mode.force:0);
      if(!b.p.cue){
        b.p.r=grip.r;b.p.g=grip.g;b.p.b=grip.b;
      }
      b.p.hit=grip.hit;b.p.rest=grip.rest;b.p.force=grip.force;
    }
    void push(const Settings& next, const Pulse& p, const std::vector<UTFrame>& frames) {
      if(next.speaker!=mode.speaker || next.basic!=mode.basic || next.delay!=mode.delay){
        pending.clear();primed=false;stage={};audioTime=0;
      }
      mode=next;
      auto cue=dirty && pulse.cue;
      pulse=p; pulse.cue|=cue;
      dirty=true;
      if(mode.basic && !mode.speaker)return;
      pending.insert(pending.end(),frames.begin(),frames.end());
      // Bound latency after sleep or a blocked driver without repeatedly
      // discarding partial 64-sample packets at normal WASAPI block sizes.
      auto target=mode.delay+64+margin;
      if(pending.size()>target+128)
        pending.erase(pending.begin(),pending.end()-target);
    }
    Batch take() {
      Batch b{mode,pulse}; dirty=false;
      auto count=pending.size();
      if(count>=mode.delay+64+(primed?0:margin)){
        std::copy_n(pending.begin(),64,b.frames.begin());
        pending.erase(pending.begin(),pending.begin()+64);
        primed=b.ready=true;
        if(!mode.speaker)sync(b);
      }
      return b;
    }
  };

  Writer writeFn=SDL_hid_write;
  Uint8 seq=0,index=0,clock=0;
  int debt=0,errors=0;
  Uint64 lastControl=0,lastSound=0,lastAudio=0,reclaim=0,retry=0;
  bool routed=false,started=false,initial=true,simple=false;
  bool previousLight=false,previousTrigger=false;
  Pulse previous;
  UTCodec* codec=nullptr;
  std::mutex lock;
  std::condition_variable wake;
  std::thread thread;
  Queue queue;
  bool stopping=false,reset=false;

  bool write(Uint8* data,int length) {
    data[1]=Uint8(seq++<<4);
    utChecksum(data,length);
    auto before=SDL_GetTicks();
    int sent=writeFn(hid,data,length);
    auto took=SDL_GetTicks()-before;
    debt=took>22 ? debt+2 : std::max(0,debt-1);
    return sent>=length;
  }
  bool resetRGB() {
    // Release the firmware connection animation without changing motors.
    Uint8 packet[78]={0x31,0,0x10,0,8};
    return write(packet,78);
  }
  bool control(const Pulse& p,const Settings& m,bool release=false){
    Uint8 packet[78]={0x31,0,0x10};
    auto effect=p.effects(m.lights,m.triggers,release);
    std::copy(effect.begin(),effect.end(),packet+3);
    if(!m.lights && !release){
      // An explicit black color keeps the stock blue animation out.
      packet[4]=4;packet[47]=packet[48]=packet[49]=0;
    }
    if(simple && !release){
      float gain=1+.75f*extra(m.strength)*std::min(1.f,std::sqrt(std::max(0.f,p.impact)*2.5f));
      packet[5]=Uint8(std::min(255.f,packet[5]*gain));
      packet[6]=Uint8(std::min(255.f,packet[6]*gain));
    }
    if(!simple && !release){
      packet[3]&=~3; packet[5]=packet[6]=0;
    }
    if(m.speaker!=routed){
      packet[3]|=0xa0; packet[4]|=0x80;
      packet[8]=m.speaker ? 0x68 : 0;
      packet[10]=m.speaker ? 0x30 : 0;
    }
    if(!write(packet,78))return false;
    routed=m.speaker;
    previous=p;previousLight=m.lights;previousTrigger=m.triggers;
    return true;
  }
  void stopStream(){
    started=false;index=clock=0;lastAudio=0;lastSound=0;
    if(codec)utCodecDestroy(codec);
    codec=nullptr;
  }
  void neutral(){
    if(!failed)control({},Settings{},true);
    stopStream();initial=true;previous={};
  }
  bool audio(const Batch& b){
    auto f=b.frames.data();
    if(b.mode.speaker){
      if(!codec)codec=utCodecCreate();
      Uint8 packet[78]={0x31,0,0x91,6,0x7e,48,48,48,48,0,0xd3,31};
      clock+=2;packet[9]=clock;
      return codec && utEncode(codec,f,b.mode.volume,packet+12) && write(packet,78);
    }
    int n=started?142:206;
    Uint8 packet[206]={Uint8(started?0x32:0x33),0,0x91,
                       Uint8(started?3:7),Uint8(started?98:254),48};
    int at=started?6:10;
    if(!started)std::fill(packet+6,packet+10,48);
    packet[at++]=Uint8(index++*2);packet[at++]=210;packet[at++]=64;
    auto sample=[](float v){return Uint8(int(std::round(std::clamp(v,-1.f,1.f)*127)));};
    for(int i=0;i<64;++i){
      auto frame=f[i];
      punch(frame,extra(b.mode.strength));
      packet[at++]=sample(frame.left);packet[at++]=sample(frame.right);
    }
    if(!write(packet,n))return false;
    started=true; return true;
  }
  void degrade(Uint64 now){
    stopStream();fallback=true;retry=now+8000;initial=true;debt=0;
  }
  bool output(const Batch& b,Uint64 now){
    auto& p=b.p;
    auto m=b.mode;
    const bool slow=congested.load();
    if(slow){
      if(!fallback)degrade(now);
      retry=now+4000;
    }else if(fallback && now>=retry){fallback=false;initial=true;debt=0;}
    if(fallback)m.speaker=false;
    bool useMotors=m.basic || m.speaker || fallback;
    if(simple && !useMotors && (previous.low || previous.high)){
      // Cancel the compatibility motors before changing the output mode.
      auto wall=p;
      wall.low=wall.high=0;
      if(!control(wall,m))return false;
    }
    if(simple!=useMotors || routed!=m.speaker){
      stopStream();simple=useMotors;initial=true;
    }
    if(reclaim && now>=reclaim){
      if(!resetRGB())return false;
      reclaim=0;initial=true;
    }
    // Give short accents, starts, stops and trigger releases priority.
    bool active=p.low||p.high,wasActive=previous.low||previous.high;
    bool edge=simple && active!=wasActive;
    bool trigger=m.triggers!=previousTrigger || (m.triggers &&
        (p.hit!=previous.hit || p.rest!=previous.rest || p.force!=previous.force));
    bool color=m.lights && (p.r!=previous.r || p.g!=previous.g || p.b!=previous.b);
    bool changed=color || (simple && (p.low!=previous.low || p.high!=previous.high));
    auto elapsed=now-lastControl;
    // Keep the trigger wall through waveform transitions. Under congestion
    // combine routine RGB and motor updates, never delay an explicit release.
    const bool releaseWall=(!m.triggers || !p.force) && previous.force;
    const bool urgent=trigger && (releaseWall || !previous.force || p.hit!=previous.hit);
    auto interval=slow?100u:m.speaker?85u:simple?19u:61u;
    if(initial || releaseWall || m.lights!=previousLight ||
       ((!slow || elapsed>=42) && (p.cue || edge || urgent)) ||
       ((changed || trigger) && elapsed>=interval) ||
       elapsed>=(simple && active?std::max(interval,80u):m.triggers && p.force?250u:1250u)){
      if(!control(p,m))return false;
      initial=false;lastControl=now;
    }
    if(!b.ready || (simple && !m.speaker))return true;
    bool sound=false;
    for(auto& frame:b.frames)
      if(m.speaker?frame.input>.00002f:std::max(std::abs(frame.left),std::abs(frame.right))>.001f){sound=true;break;}
    if(sound)lastSound=now;
    if(!lastSound || now-lastSound>(m.speaker?1000:420)){
      stopStream();return true;
    }
    if(lastAudio && now-lastAudio>70){started=false;index=0;}
    if(!audio(b) || debt>=4){
      // A rejected waveform must not disable lights or input until reconnect.
      degrade(now);simple=true;m.speaker=false;
      return control(p,m);
    }
    lastAudio=now;
    return true;
  }
  void pump(){
    reclaim=SDL_GetTicks()+4000;
    resetRGB();
    auto deadline=SDL_GetTicksNS();
    for(;;){
      Batch batch;
      bool flush=false,haveInput=false;
      {
        std::unique_lock guard(lock);
        if(!queue.dirty && queue.pending.size()<queue.mode.delay+64+(queue.primed?0:margin) && !stopping && !reset){
          if(!wake.wait_for(guard,std::chrono::milliseconds(90),[&]{return stopping||reset||queue.dirty;})){
            // A file dialog or a suspended window must not leave constant motors.
            if(!initial){queue={};guard.unlock();neutral();}
            continue;
          }
        }
        if(stopping)break;
        flush=reset;reset=false;
        haveInput=queue.dirty;
        batch=queue.take();
      }
      if(flush){neutral();if(!haveInput)continue;}
      // Do not show the future color while priming the delayed stream.
      if(!batch.ready && !batch.mode.basic && !batch.mode.speaker && !batch.p.cue){
        batch.p.r=previous.r;batch.p.g=previous.g;batch.p.b=previous.b;
        batch.p.force=previous.force;batch.p.rest=previous.rest;batch.p.hit=previous.hit;
      }
      if(!output(batch,SDL_GetTicks())){
        initial=true;
        if(++errors>=3){failed=true;break;}
      }else errors=0;
      auto now=SDL_GetTicksNS();
      deadline+=period;
      if(deadline<now+period/2)deadline=now+period;
      SDL_DelayPrecise(deadline-now);
    }
    neutral();
  }
  void release(){
    if(!hid)return;
    {std::lock_guard guard(lock);queue={};reset=true;}
    wake.notify_one();
  }
  void close(){
    if(thread.joinable()){
      {std::lock_guard guard(lock);stopping=true;}
      wake.notify_one();
      thread.join();
    }
    if(hid)SDL_hid_close(hid);
    hid=nullptr;stopping=reset=false;queue={};seq=0;
    debt=errors=0;routed=simple=false;initial=true;
    lastControl=lastSound=lastAudio=reclaim=retry=0;
    fallback=false;failed=false;congested=false;inputHealth={};
  }
  ~Sony(){close();}
  void open(SDL_Gamepad* pad){
    close();
    if(SDL_GetGamepadVendor(pad)!=0x054c || SDL_GetGamepadProduct(pad)!=0x0ce6)return;
    auto path=SDL_GetGamepadPath(pad);
    if(!path)return;
    auto list=SDL_hid_enumerate(0x054c,0x0ce6);
    for(auto d=list;d;d=d->next){
      if(d->bus_type==SDL_HID_API_BUS_BLUETOOTH && d->path && SDL_strcasecmp(d->path,path)==0){
        hid=SDL_hid_open_path(d->path);break;
      }
    }
    SDL_hid_free_enumeration(list);
    if(hid){
      try{thread=std::thread([this]{pump();});}
      catch(...){close();fallback=true;}
    }
  }
  bool send(const Pulse& p,bool lights,bool triggers,undertone::Player& engine,
            bool speaker,bool basic,float volume){
    if(!hid)return false;
    if(failed){close();fallback=true;return false;}
    unsigned delay=unsigned(std::clamp(engine.profile.v[undertone::Profile::Delay],0,300))*3;
    using P=undertone::Profile;
    Settings m{lights,triggers,speaker,basic,volume,delay,
               engine.profile.amount(P::Brightness),engine.profile.amount(P::Strength)>0?engine.profile.amount(P::Force):0,engine.profile.amount(P::Strength)};
    {
      std::lock_guard guard(lock);
      queue.push(m,p,engine.stream);
    }
    engine.stream.clear();
    wake.notify_one();
    return true;
  }
};
