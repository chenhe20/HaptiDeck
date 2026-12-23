// Test fixture. A separate host requests one synthetic HID packet per block.
#define NOMINMAX
#include "Bridge.hpp"
#include "../TestReport.hpp"
#include <cstdio>
#include <vector>
#include <io.h>
#include <fcntl.h>
int main(int argc,char** argv){
  if(argc!=2)return 2;
  auto hz=std::atoi(argv[1]);
  if(hz<16000 || hz>192000)return 2;
  _setmode(_fileno(stdout),_O_BINARY);
  _setmode(_fileno(stdin),_O_BINARY);
  deck::PluginOutput plugin;
  auto now=GetTickCount64();
  plugin.poll(now);
  if(!plugin.tx.p)return 3;
  putchar('!');fflush(stdout);
  undertone::Player reference(hz);
  reference.renderBpm=140;
  PadInput pad;
  std::vector<float> audio(2*(hz/100)),expected(audio.size());
  LONG before=0;
  constexpr unsigned burst[]={4,4,4,4,4,2,2,256,512,2048};
  for(int j=0;j<2000;++j){
    if(getchar()!='+')return 4;
    plugin.poll(GetTickCount64());
    if(!plugin.live(GetTickCount64()))return 5;
    auto c=hdtest::report(pad,j);
    auto profile=hdtest::settings(j/80);
    if(j>1920) {
      std::array<float,13> meters{};
      if(!plugin.tx.meters(meters))return 7;
      for(size_t i=0;i<meters.size();i++){
        if(std::abs(meters[i]-std::clamp(reference.meter[i],-1.f,1.f))>.00011f)return 8;
      }
    }
    if(j==1980) {
      before=deck::Channel::read(plugin.tx.p->delivered);
      for(auto mask:burst){
        c.taps=mask;
        plugin.tx.send(c,profile,140);
      }
    }
    if(j>=1980 && j<1990) {
      c.taps=burst[j-1980];
    } else {
      if(j==1990 && (deck::Channel::read(plugin.tx.p->delivered)!=before+10 ||
                      deck::Channel::read(plugin.tx.p->dropped)))return 9;
      plugin.tx.send(c,profile,140);
    }
    reference.profile=profile;
    for(size_t r=0;r<audio.size();r++)audio[r]=.2f*std::sin(.031f*(j*audio.size()+r));
    reference.tick(audio.data(),expected.data(),hz/100,0,c);
    fwrite(audio.data(),sizeof(float),audio.size(),stdout);
    fwrite(expected.data(),sizeof(float),expected.size(),stdout);
    fflush(stdout);
  }
  if(getchar()!='.')return 6;
  // Simulate the control panel exiting without sending a final reset.
  return 0;
}
