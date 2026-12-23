#define NOMINMAX
#include <windows.h>
#include <audioenginebaseapo.h>
#include <wrl/client.h>
#include <memory>
#include <ks.h>
#include <ksmedia.h>
#include "Control.hpp"
#include "../TestReport.hpp"
#include <cstdio>
#include <cassert>
using Microsoft::WRL::ComPtr;
#define CHECK(op) { HRESULT result=(op); if(FAILED(result)){printf("line %d: HRESULT %08lx\n",__LINE__,result); return 1;} }
namespace {
constexpr int group=80, cases=25, blocks=group*cases;
using namespace undertone;

std::wstring localPage(DWORD pid){
  return L"Local\\HaptiDeck.Lab."+std::to_wstring(pid);
}
bool reached(LONG& value,LONG target){
  auto start=GetTickCount64();
  while(deck::Channel::read(value)!=target){
    if(GetTickCount64()-start>4000)return false;
    SwitchToThread();
  }
  return true;
}
using hdtest::settings;
// This subprocess starts from the actual extended HID report layout. Use an
// immediate press/release pair to cover edges shorter than one audio tick.
int sender(DWORD pid){
  deck::Channel tx;
  if(!tx.open(localPage(pid)))return 3;
  LONG heartbeat=deck::Channel::read(tx.p->heartbeat);
  PadInput pad;
  for(int j=0;j<blocks;j++){
    if(!reached(tx.p->heartbeat,heartbeat+j))return 4;
    tx.send(hdtest::report(pad,j),settings(j/group),140);
  }
  return 0;
}
int verifyIPC(const wchar_t* path,IAudioProcessingObjectRT* rt,deck::Channel& channel,
              int hz,std::vector<float>& audio){
  auto initial=deck::Channel::read(channel.p->seq);
  auto args=L"\""+std::wstring(path)+L"\" --send "+std::to_wstring(GetCurrentProcessId());
  STARTUPINFOW si{};si.cb=sizeof(si);
  PROCESS_INFORMATION pi{};
  if(!CreateProcessW(path,args.data(),nullptr,nullptr,FALSE,CREATE_NO_WINDOW,nullptr,nullptr,&si,&pi))return 5;
  CloseHandle(pi.hThread);
  Player reference(hz);reference.renderBpm=140;
  std::vector<float> original(audio.size()),expected(audio.size());
  bool changed[cases]={};
  for(int j=0;j<blocks;j++){
    if(!reached(channel.p->seq,initial+2*(j+1)))return 6;
    int k=j/group,i=j%group;
    for(size_t r=0;r<audio.size();r++)audio[r]=.2f*std::sin(.031f*(j*audio.size()+r));
    original=audio;
    // Independent, decoded reference (no shared page or HID parser).
    Controls c;
    if(i==15){
      if(k==10)c.lt=1;
      else if(k==11)c.rt=1;
      else if(k<19)c.taps=1u<<k;
      else if(k==19)c.drag=1;
      else if(k==23)c.hitL=1;
    }
    if(i>=15 && i<40){
      if(k==20)c.ry=-1;
      if(k==21)c.room=.8f;
      if(k==22)c.echo=.9f;
    }
    if(k==24)c.rollL=c.rollR=i>=15 && i<45?.8f:0;
    reference.profile=settings(k);
    reference.tick(original.data(),expected.data(),hz/100,0,c);
    APO_CONNECTION_PROPERTY prop{UINT_PTR(audio.data()),UINT32(hz/100),BUFFER_VALID,APO_CONNECTION_PROPERTY_SIGNATURE};
    auto ptr=&prop;
    rt->APOProcess(1,&ptr,1,&ptr);
    if(audio!=expected){printf("IPC mismatch %d Hz case=%d block=%d\n",hz,k,i);return 7;}
    if(i>=15 && i<50 && audio!=original)changed[k]=true;
  }
  DWORD code=1;
  if(WaitForSingleObject(pi.hProcess,4000)==WAIT_OBJECT_0)GetExitCodeProcess(pi.hProcess,&code);
  CloseHandle(pi.hProcess);
  if(code)return 8;
  for(int k=0;k<cases;k++)if(!changed[k]){printf("No change in case %d\n",k);return 9;}
  printf("%d Hz two processes: 19 controls, swipe, filter, room, echo, wrist, Joy-Con field matched %d blocks\n",hz,blocks);
  return 0;
}
int checkLayouts(IClassFactory* factory){
  ComPtr<IAudioProcessingObject> apo;
  CHECK(factory->CreateInstance(nullptr,IID_PPV_ARGS(&apo)));
  CHECK(apo->Initialize(0,nullptr));
  deck::Channel tx;
  assert(tx.open(localPage(GetCurrentProcessId())));
  ComPtr<IAudioProcessingObjectConfiguration> config;
  ComPtr<IAudioProcessingObjectRT> rt;
  CHECK(apo.As(&config));
  CHECK(apo.As(&rt));
  for(auto fmt: {UNCOMPRESSEDAUDIOFORMAT{KSDATAFORMAT_SUBTYPE_PCM,2,2,16,48000.f,3},
                 UNCOMPRESSEDAUDIOFORMAT{KSDATAFORMAT_SUBTYPE_IEEE_FLOAT,1,4,32,8000.f,4}}){
    ComPtr<IAudioMediaType> type;
    CHECK(CreateAudioMediaTypeFromUncompressedAudioFormat(&fmt,&type));
    float data[128]{};
    APO_CONNECTION_DESCRIPTOR bad{APO_CONNECTION_BUFFER_TYPE_EXTERNAL,UINT_PTR(data),64,
                                  type.Get(),APO_CONNECTION_DESCRIPTOR_SIGNATURE};
    auto in=&bad;
    assert(config->LockForProcess(1,&in,1,&in)==APOERR_FORMAT_NOT_SUPPORTED);
  }
  int tests=0;
  struct Layout { DWORD channels,mask; };
  for(int hz:{16000,32000,44100,48000,88200,96000,192000}){
    for(Layout layout: {Layout{1,4},Layout{2,3},Layout{4,0x33},Layout{6,0x3f},Layout{8,0x63f}}){
      auto ch=layout.channels;
      UNCOMPRESSEDAUDIOFORMAT fmt{KSDATAFORMAT_SUBTYPE_IEEE_FLOAT,ch,4,32,float(hz),layout.mask};
      ComPtr<IAudioMediaType> type;
      CHECK(CreateAudioMediaTypeFromUncompressedAudioFormat(&fmt,&type));
      UINT32 n=hz/40+7;
      std::vector<float> src(n*ch+2),dst(src.size()),original(src.size());
      APO_CONNECTION_DESCRIPTOR a{APO_CONNECTION_BUFFER_TYPE_EXTERNAL,UINT_PTR(src.data()+1),n,
                                  type.Get(),APO_CONNECTION_DESCRIPTOR_SIGNATURE};
      auto b=a; b.pBuffer=UINT_PTR(dst.data()+1);
      auto in=&a,out=&b;
      for(bool inplace:{false,true}){
        CHECK(config->LockForProcess(1,&in,1,inplace?&in:&out));
        bool changed=false;
        for(int j=0;j<15;++j){
          for(size_t k=0;k<src.size();++k)src[k]=.2f*std::sin(.031f*(k+j*n));
          std::fill(dst.begin(),dst.end(),-2.f);
          original=src;
          Controls c;
          if(j>=2 && j<8)c.ry=-1;
          tx.send(c,settings(0),140);
          APO_CONNECTION_PROPERTY input{a.pBuffer,n,BUFFER_VALID,APO_CONNECTION_PROPERTY_SIGNATURE};
          auto output=input; output.pBuffer=b.pBuffer;
          auto ip=&input,op=&output;
          rt->APOProcess(1,&ip,1,inplace?&ip:&op);
          auto& result=inplace?src:dst;
          assert((inplace?ip:op)->u32ValidFrameCount==n);
          assert(result.front()==(inplace?original.front():-2.f));
          assert(result.back()==(inplace?original.back():-2.f));
          if(!inplace)assert(src==original);
          for(size_t k=1;k<=size_t(n)*ch;++k){
            assert(std::isfinite(result[k]));
            if(j<2 || (k-1)%ch>=2)assert(result[k]==original[k]);
            changed|=result[k]!=original[k];
          }
        }
        assert(changed);
        CHECK(config->UnlockForProcess());
        ++tests;
      }
    }
  }
  printf("%d format/buffer tests passed (1/2/4/6/8 channels, 16-192 kHz, relock, guard samples, unchanged surround)\n",tests);
  return 0;
}
}
int main(int argc,char** argv){
  if(argc==3 && !strcmp(argv[1],"--send"))return sender(strtoul(argv[2],nullptr,10));
  CHECK(CoInitializeEx(nullptr,COINIT_MULTITHREADED));
  wchar_t path[MAX_PATH]{};
  GetModuleFileNameW(nullptr,path,MAX_PATH);
  auto dll=std::wstring(path);
  dll=dll.substr(0,dll.find_last_of(L"\\/")+1)+L"HaptiDeckAPO.dll";
  HMODULE library=LoadLibraryExW(dll.c_str(),nullptr,LOAD_LIBRARY_SEARCH_DLL_LOAD_DIR|LOAD_LIBRARY_SEARCH_SYSTEM32);
  if(!library){printf("Load error %lu\n",GetLastError());return 2;}
  auto get=(HRESULT (WINAPI*)(REFCLSID,REFIID,void**))GetProcAddress(library,"DllGetClassObject");
  auto unload=(HRESULT (WINAPI*)())GetProcAddress(library,"DllCanUnloadNow");
  assert(get && unload);
  for(int hz:{44100,48000,96000}) {
    ComPtr<IClassFactory> factory;
    CHECK(get(deck::effectId,IID_PPV_ARGS(&factory)));
    if(hz==44100 && checkLayouts(factory.Get()))return 3;
    ComPtr<IAudioProcessingObject> effect;
    CHECK(factory->CreateInstance(nullptr,IID_PPV_ARGS(&effect)));
    ComPtr<IAudioProcessingObjectConfiguration> config;
    CHECK(effect.As(&config));
    {
      ComPtr<IAudioProcessingObject> discovery;
      CHECK(factory->CreateInstance(nullptr,IID_PPV_ARGS(&discovery)));
      APOInitSystemEffects2 data{};
      data.APOInit={sizeof(data),deck::effectId};data.InitializeForDiscoveryOnly=TRUE;
      CHECK(discovery->Initialize(sizeof(data),reinterpret_cast<BYTE*>(&data)));
      ComPtr<IAudioSystemEffects> system;
      CHECK(discovery.As(&system));
    }
    CHECK(effect->Initialize(0,nullptr));
    deck::Channel channel;
    assert(channel.open(L"Local\\HaptiDeck.Lab."+std::to_wstring(GetCurrentProcessId())));
    ComPtr<IAudioProcessingObjectRT> rt;
    CHECK(effect.As(&rt));
    UNCOMPRESSEDAUDIOFORMAT format{KSDATAFORMAT_SUBTYPE_IEEE_FLOAT,2,4,32,float(hz),3};
    ComPtr<IAudioMediaType> type;
    CHECK(CreateAudioMediaTypeFromUncompressedAudioFormat(&format,&type));
    UINT32 n=hz/100;
    std::vector<float> audio(n*2),original(n*2),expected(n*2);
    APO_CONNECTION_DESCRIPTOR buffer{APO_CONNECTION_BUFFER_TYPE_EXTERNAL,UINT_PTR(audio.data()),n,
                                     type.Get(),APO_CONNECTION_DESCRIPTOR_SIGNATURE};
    auto desc=&buffer;
    CHECK(config->LockForProcess(1,&desc,1,&desc));
    std::unique_ptr<UTRemix,decltype(&utRemixDestroy)> ref(utRemixCreate(hz),utRemixDestroy);
    int changed=0;
    for(int i=0;i<200;i++){
      for(UINT32 j=0;j<2*n;j++)audio[j]=.2f*std::sin(.047f*(i*n*2+j));
      original=audio;
      undertone::Controls c;
      if(i==40)c.taps=1;
      if(i==70)c.taps=256;
      if(i==100)c.taps=1<<17;
      if(i>=120 && i<140)c.ry=-.91f;
      if(i==150)c.drag=.8f;
      if(i<160){
        undertone::Profile profile;
        profile.pad=3;profile.v[undertone::Profile::Volume]=32;
        channel.send(c,profile,140);
        utDeck(ref.get(),c.drag,0,0);
        utRemixControl(ref.get(),c.taps,0,0,0,0,c.ry,0,0,.32f,140);
      }
      utRemixProcess(ref.get(),original.data(),expected.data(),n);
      APO_CONNECTION_PROPERTY prop{UINT_PTR(audio.data()),n,BUFFER_VALID,APO_CONNECTION_PROPERTY_SIGNATURE};
      auto p=&prop;
      rt->APOProcess(1,&p,1,&p);
      assert(prop.u32ValidFrameCount==n && prop.u32BufferFlags==BUFFER_VALID);
      assert(audio==expected);
      if(i<40 || i>=195)assert(audio==original);
      changed+=audio!=original;
    }
    assert(changed>50);
    assert(deck::Channel::read(channel.p->heartbeat)==200);
    APO_CONNECTION_PROPERTY silent{UINT_PTR(audio.data()),n,BUFFER_SILENT,APO_CONNECTION_PROPERTY_SIGNATURE};
    auto prop=&silent;
    rt->APOProcess(1,&prop,1,&prop);
    assert(silent.u32BufferFlags==BUFFER_SILENT && silent.u32ValidFrameCount==n);
    assert(std::all_of(audio.begin(),audio.end(),[](float x){return x==0;}));
    silent.u32ValidFrameCount=n+1;
    rt->APOProcess(1,&prop,1,&prop);
    assert(silent.u32BufferFlags==BUFFER_INVALID && !silent.u32ValidFrameCount);
    CHECK(config->UnlockForProcess());
    CHECK(config->LockForProcess(1,&desc,1,&desc));
    if(auto result=verifyIPC(path,rt.Get(),channel,hz,audio))return result;
    CHECK(config->UnlockForProcess());
    printf("%d Hz in-place APO: %d/200 modified blocks, reference identical, idle bypass passed\n",hz,changed);
  }
  assert(unload()==S_OK);
  FreeLibrary(library);
  CoUninitialize();
}
