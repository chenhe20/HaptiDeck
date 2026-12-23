// Exercise the real Bluetooth writer and its clock without opening a device.
#define NOMINMAX
#include "Sony.hpp"
#include <cassert>
#include <cstdio>
#include <set>
#include <cstring>
#include <fstream>

struct Packet {
  Uint64 at;
  std::vector<Uint8> bytes;
};
static std::vector<Packet> packets;
static bool reject=false;
static int capture(SDL_hid_device*,const Uint8* data,size_t n){
  assert(n==78 || n==142 || n==206);
  Uint8 header=0xa2;
  Uint32 crc=SDL_crc32(0,&header,1),got=0;
  crc=SDL_crc32(crc,data,n-4);
  memcpy(&got,data+n-4,4);
  assert(got==crc);
  packets.push_back({SDL_GetTicksNS(),{data,data+n}});
  return reject && n>78 ? -1 : int(n);
}
static void continuity(){
  for(auto delay:{0u,150u,900u}){
    Sony::Queue q;
    Sony::Settings m{true,true,false,false,0,delay};
    unsigned generated=0,read=0;
    // Alternate block sizes seen when a 10 ms capture stream is read by
    // a 15.625 ms message timer. The HID clock runs independently.
    unsigned next=0;
    for(unsigned step=0;step<500;++step){
      while(next<=step*64){
        auto end=((next+47)/30)*30;
        std::vector<UTFrame> v(end-generated);
        for(auto& f:v){f.left=float(++generated);f.right=-f.left;}
        q.push(m,{},v);
        next+=47;
      }
      auto b=q.take();
      if(!b.ready){assert(!read);continue;}
      for(auto& f:b.frames){
        assert(f.left==float(++read) && f.right==-f.left);
      }
    }
    assert(read>30720 && generated-read>=delay && generated-read<=delay+150);
    m.basic=true;q.push(m,{},{});
    assert(q.pending.empty());
  }
  puts("PASS: continuous stereo frames at 0 / 50 / 300 ms delay");
}
static void transport(){
  Sony s;s.writeFn=capture;
  Sony::Batch b{};
  b.mode.lights=b.mode.triggers=true;
  b.p.r=205;b.p.g=78;b.p.b=125;b.p.low=80;b.p.high=36;
  b.p.force=4;b.p.hit=3;b.p.rest=2;
  b.ready=true;
  b.frames[0].left=1;b.frames[0].right=-1;
  assert(s.resetRGB());s.reclaim=4000;
  assert(s.output(b,101));
  assert(packets.size()==3 && packets[0].bytes[4]==8);
  auto& ctrl=packets[1].bytes;
  assert(ctrl[4]==4 && ctrl[3]==12 && !ctrl[5] && !ctrl[6]);
  assert(ctrl[47]==205 && ctrl[48]==78 && ctrl[49]==125 && ctrl[13]==0x26 && ctrl[24]==0x21);
  auto& first=packets[2].bytes;
  assert(first.size()==206 && first[0]==0x33 && first[10]==0 && first[13]==127 && first[14]==129);
  assert(s.output(b,122));
  assert(packets.back().bytes.size()==142 && packets.back().bytes[6]==2);
  auto before=packets.size();
  assert(s.output(b,4010));
  assert(packets[before].bytes[4]==8 && packets[before+1].bytes[4]==4 && packets[before+1].bytes[47]==205);
  assert(packets.back().bytes[0]==0x33);
  reject=true;assert(s.output(b,4032));reject=false;
  assert(s.fallback && packets.back().bytes[5]==36 && packets.back().bytes[6]==80);
  b.mode.lights=false;
  assert(s.output(b,4054));
  assert(packets.back().bytes[4]==4 && !packets.back().bytes[47] && !packets.back().bytes[48] && !packets.back().bytes[49]);
  assert(s.output(b,12040));
  assert(!s.fallback && packets.back().bytes[0]==0x33);
  b.frames={};
  assert(s.output(b,12500) && !s.started);
  s.neutral();
  auto& off=packets.back().bytes;
  assert(!off[5] && !off[6] && off[4]==8 && off[13]==5 && off[24]==5);
  for(size_t i=0;i<packets.size();i++)assert(packets[i].bytes[1]==Uint8(i<<4));
  puts("PASS: Bluetooth CRC, sequence, LED claim / retry / black, strikes, fallback, recovery, release");
  packets.clear();
}
static void kickStrength(){
  std::ifstream beat("media/Beat.wav",std::ios::binary);
  assert(beat.good());
  beat.seekg(44);
  undertone::Player player;
  player.waveform=true;
  float in[960];
  double oldEnergy=0,newEnergy=0;
  int strikes=0,unchanged=0;
  for(int j=0;j<400;++j){
    int16_t pcm[960];beat.read((char*)pcm,sizeof(pcm));assert(beat.good());
    for(int i=0;i<960;++i)in[i]=pcm[i]/32768.f;
    player.tick(in,nullptr,480,1.f);
    for(const auto& f:player.stream){
      auto standard=f;
      Sony::punch(standard,Sony::extra(.54f));
      assert(standard.left==f.left && standard.right==f.right);
      auto high=f;
      Sony::punch(high,Sony::extra(1.f));
      assert(std::abs(high.left)<=1 && std::abs(high.right)<=1);
      assert(std::abs(high.left*f.right-high.right*f.left)<1.e-6);
      if(f.impact==0){
        assert(high.left==f.left && high.right==f.right);
        ++unchanged;
      }else if(f.impact>.04f){
        ++strikes;
        oldEnergy+=f.left*f.left+f.right*f.right;
        newEnergy+=high.left*high.left+high.right*high.right;
      }
    }
    player.stream.clear();
  }
  assert(strikes>100 && unchanged>100 && newEnergy>1.2*oldEnergy);
  printf("Beat 4s at 100%%: %d strike samples, RMS %.4f -> %.4f (%+.2f dB), %d non-impact samples unchanged\n",
         strikes,sqrt(oldEnergy/(2*strikes)),sqrt(newEnergy/(2*strikes)),10*log10(newEnergy/oldEnergy),unchanged);
}
static void pacing(){
  Sony s;s.writeFn=capture;
  Sony::Settings mode{true,true,false,false,0,0};
  undertone::Player player;
  player.waveform=true;
  float in[960]{},out[960]{};
  std::vector<Uint8> expected;
  auto start=SDL_GetTicksNS();
  s.thread=std::thread([&]{s.pump();});
  for(int j=0;j<250;++j){
    for(int i=0;i<480;++i){
      float t=(j*480+i)/48000.f;
      in[2*i]=in[2*i+1]=.6f*std::sin(6.2831853f*t*70)*std::exp(-std::fmod(t,.5f)*14);
    }
    auto p=player.tick(in,out,480,.8f);
    {
      std::lock_guard guard(s.lock);
      s.queue.push(mode,p,player.stream);
    }
    for(const auto& f:player.stream)
      for(float x:{f.left,f.right})expected.push_back(Uint8(int(std::round(127*std::clamp(x,-1.f,1.f)))));
    player.stream.clear();
    s.wake.notify_one();
    auto due=start+Uint64(j+1)*10000000,now=SDL_GetTicksNS();
    if(due>now)SDL_DelayPrecise(due-now);
  }
  s.close();
  std::set<int> colors;std::vector<Uint64> times;
  int nonzero=0;
  bool heard[5]{}, quiet[5]{};
  size_t sample=0;
  for(auto& packet:packets){
    auto& b=packet.bytes;
    if(b.size()>78){
      times.push_back(packet.at);
      int at=b[0]==0x33?13:9;
      assert(sample+128<=expected.size());
      assert(std::equal(b.begin()+at,b.begin()+at+128,expected.begin()+sample));
      // Five half-second kick periods. Check both the attack and the
      // intentional quiet interval, not a minimum sustained motor duty.
      for(int i=0;i<128;++i,++sample){
        if(sample%3000<800 && b[at+i])heard[sample/3000]=true;
        if(sample%3000>2100 && !b[at+i])quiet[sample/3000]=true;
      }
      if(std::any_of(b.begin()+at,b.begin()+at+128,[](Uint8 v){return v!=0;}))++nonzero;
    }else if(b[4]&4)colors.insert(b[47]*65536+b[48]*256+b[49]);
  }
  double ms=times.size()<2?0:(times.back()-times.front())/1e6/(times.size()-1);
  printf("2.5s virtual Bluetooth: %zu packets, %.3f ms mean, %d non-zero, %zu RGB colors\n",times.size(),ms,nonzero,colors.size());
  fflush(stdout);
  for(int i=0;i<5;++i)assert(heard[i] && quiet[i]);
  assert(times.size()>=100 && times.size()<=118 && ms>19 && ms<25 && colors.size()>8);
  printf("PASS: %zu stereo samples match engine, five attacks and quiet gaps\n",sample/2);
}
int main(){
  if(!SDL_Init(0))return 1;
  continuity();transport();kickStrength();pacing();
  Sony::InputHealth health;
  assert(!health.update(100,1) && !health.update(110,2));
  assert(health.update(220,0) && health.update(610,8));
  for(int i=1;i<=50;i++)health.update(610+10*i,1);
  assert(!health.slow);
  Sony radio;radio.writeFn=capture;
  Sony::Batch b{};
  b.ready=true;b.frames[0].left=.4f;
  b.mode.triggers=true;b.p.force=4;b.p.rest=2;b.p.low=56;
  radio.congested=true;
  assert(radio.output(b,200) && radio.fallback);
  assert(packets.back().bytes[13]==0x21 && packets.back().bytes[24]==0x21);
  radio.congested=false;
  auto at=packets.size();
  assert(radio.output(b,4300) && !radio.fallback);
  for(;at<packets.size();++at)
    if(packets[at].bytes.size()==78)assert(packets[at].bytes[13]==0x21 && packets[at].bytes[24]==0x21);
  b.mode.triggers=false;
  assert(radio.output(b,4321));
  assert(packets[packets.size()-2].bytes[24]==5);
  puts("PASS: input congestion, trigger continuity and explicit release");
  SDL_Quit();
}
