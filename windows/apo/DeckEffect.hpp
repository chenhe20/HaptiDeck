#pragma once
#define NOMINMAX
#include <windows.h>
#include <audioenginebaseapo.h>
#include <baseaudioprocessingobject.h>
#include <wrl/client.h>
#include <algorithm>
#include <atomic>
#include <cmath>
#include <memory>
#include "../../Sources/Engine.h"

#include "Control.hpp"
namespace deck {
inline std::atomic<long> objects{0};
inline const CRegAPOProperties<1> registration(effectId,L"HaptiDeck Stereo",
  L"HaptiDeck contributors",1,0,__uuidof(IAudioProcessingObject),APO_FLAG(APO_FLAG_DEFAULT|APO_FLAG_INPLACE));

class Effect final : public CBaseAudioProcessingObject, public IAudioSystemEffects {
  std::atomic<ULONG> refs{1};
  UINT32 capacity=0,channels=0;
  // Two channels of scratch space for at most 20 ms at 192 kHz.
  float stereo[2*3840]{};
  Channel channel;
  std::unique_ptr<undertone::Player> dsp;
  undertone::Controls controls;
  unsigned age=0,timeout=0,chunk=0;
  void render(const float* src,float* dst,UINT32 n) {
    if(channel.receive(controls,dsp->profile,dsp->renderBpm))age=0;
    if(age>=timeout) {
      controls={};
      dsp->profile.v[undertone::Profile::Volume]=0;
    }
    age=std::min(timeout,age+n);
    // The controller and the endpoint can have different block sizes. A
    // single attack is consumed once, continuous axes survive until timeout.
    while(n) {
      unsigned frames=std::min(n,chunk);
      if(channels==2){
        dsp->tick(src,dst,int(frames),0,controls);
      }else{
        // The shared engine is stereo. Preserve the channel order and leave
        // the center, LFE and surround tracks bit-identical.
        for(unsigned i=0;i<frames;++i){
          stereo[2*i]=src[channels*i];
          stereo[2*i+1]=src[channels*i+(channels>1)];
        }
        dsp->tick(stereo,stereo,int(frames),0,controls);
        if(channels==1){
          for(unsigned i=0;i<frames;++i)
            dst[i]=stereo[2*i]==stereo[2*i+1]?stereo[2*i]:.5f*stereo[2*i]+.5f*stereo[2*i+1];
        }else{
          if(src!=dst)std::copy_n(src,channels*frames,dst);
          for(unsigned i=0;i<frames;++i){
            dst[channels*i]=stereo[2*i];
            dst[channels*i+1]=stereo[2*i+1];
          }
        }
      }
      if(dsp->profile.pad==2 && age<timeout)channel.publish(dsp->meter);
      controls.taps=0;
      controls.drag=controls.hitL=controls.hitR=0;
      src+=channels*frames;dst+=channels*frames;n-=frames;
    }
  }
  static bool valid(const UNCOMPRESSEDAUDIOFORMAT& f){
    if(!f.dwSamplesPerFrame || f.dwSamplesPerFrame>8 ||
       (f.dwSamplesPerFrame>2 && (f.dwChannelMask&3)!=3) ||
       f.guidFormatType!=KSDATAFORMAT_SUBTYPE_IEEE_FLOAT ||
       f.dwBytesPerSampleContainer!=4 || f.dwValidBitsPerSample!=32 ||
       !(f.fFramesPerSecond>=16000 && f.fFramesPerSecond<=192000))
      return false;
    return true;
  }
  HRESULT __fastcall ValidateDefaultAPOFormat(UNCOMPRESSEDAUDIOFORMAT& f,bool input) override {
    if(!valid(f))return APOERR_FORMAT_NOT_SUPPORTED;
    return CBaseAudioProcessingObject::ValidateDefaultAPOFormat(f,input);
  }
public:
  Effect(): CBaseAudioProcessingObject(registration){++objects;}
  ~Effect() override {--objects;}
  ULONG STDMETHODCALLTYPE AddRef() override {return ++refs;}
  ULONG STDMETHODCALLTYPE Release() override {
    auto n=--refs;
    if(!n) delete this;
    return n;
  }
  HRESULT STDMETHODCALLTYPE QueryInterface(REFIID id,void** p) override {
    if(!p) return E_POINTER;
    if(id==IID_IUnknown || id==__uuidof(IAudioProcessingObject))
      *p=static_cast<IAudioProcessingObject*>(this);
    else if(id==__uuidof(IAudioProcessingObjectRT)) *p=static_cast<IAudioProcessingObjectRT*>(this);
    else if(id==__uuidof(IAudioProcessingObjectConfiguration)) *p=static_cast<IAudioProcessingObjectConfiguration*>(this);
    else if(id==__uuidof(IAudioSystemEffects)) *p=static_cast<IAudioSystemEffects*>(this);
    else {*p=nullptr;return E_NOINTERFACE;}
    AddRef();return S_OK;
  }
  HRESULT STDMETHODCALLTYPE Initialize(UINT32 size,BYTE* data) override {
    if(m_bIsInitialized) return APOERR_ALREADY_INITIALIZED;
    if(size==0 && !data) {
      // Private test host only. This namespace cannot address a system APO.
      if(!channel.create(L"Local\\HaptiDeck.Lab."+std::to_wstring(GetCurrentProcessId())))return E_FAIL;
    } else {
      if(!data || (size!=sizeof(APOInitSystemEffects) && size!=sizeof(APOInitSystemEffects2)))return E_INVALIDARG;
      auto base=reinterpret_cast<const APOInitBaseStruct*>(data);
      if(base->cbSize!=size || base->clsid!=effectId)return E_INVALIDARG;
      auto collection=size==sizeof(APOInitSystemEffects2) ?
        reinterpret_cast<const APOInitSystemEffects2*>(data)->pDeviceCollection :
        reinterpret_cast<const APOInitSystemEffects*>(data)->pDeviceCollection;
      bool discovery=size==sizeof(APOInitSystemEffects2) &&
        reinterpret_cast<const APOInitSystemEffects2*>(data)->InitializeForDiscoveryOnly;
      if(!discovery && collection) {
        UINT n=0;
        Microsoft::WRL::ComPtr<IMMDevice> endpoint;
        Microsoft::WRL::ComPtr<IMMEndpoint> direction;
        EDataFlow flow=eAll;
        LPWSTR id=nullptr;
        if(SUCCEEDED(collection->GetCount(&n)) && n &&
           SUCCEEDED(collection->Item(n-1,&endpoint)) &&
           SUCCEEDED(endpoint.As(&direction)) &&
           SUCCEEDED(direction->GetDataFlow(&flow)) && flow==eRender &&
           SUCCEEDED(endpoint->GetId(&id)) && id) {
          try {channel.create(Channel::name(id));} catch(...) {}
          CoTaskMemFree(id);
        }
      }
    }
    m_bIsInitialized=true;
    return S_OK;
  }
  HRESULT STDMETHODCALLTYPE LockForProcess(UINT32 ni,APO_CONNECTION_DESCRIPTOR** in,
                                           UINT32 no,APO_CONNECTION_DESCRIPTOR** out) override {
    if(ni!=1 || no!=1 || !in || !out || !*in || !*out) return E_INVALIDARG;
    UNCOMPRESSEDAUDIOFORMAT a{},b{};
    if(!(*in)->pFormat || !(*out)->pFormat ||
       FAILED((*in)->pFormat->GetUncompressedAudioFormat(&a)) ||
       FAILED((*out)->pFormat->GetUncompressedAudioFormat(&b)) ||
       !valid(a) || !valid(b) || a.dwSamplesPerFrame!=b.dwSamplesPerFrame ||
       a.fFramesPerSecond!=b.fFramesPerSecond || a.dwChannelMask!=b.dwChannelMask)
      return APOERR_FORMAT_NOT_SUPPORTED;
    auto hr=CBaseAudioProcessingObject::LockForProcess(ni,in,no,out);
    if(FAILED(hr)) return hr;
    channels=a.dwSamplesPerFrame;
    try {
      auto rate=a.fFramesPerSecond;
      dsp=std::make_unique<undertone::Player>(rate);
      dsp->renderBpm=140;
      age=timeout=unsigned(.16f*rate);
      chunk=unsigned(rate/50);
      controls={};
    }
    catch(...) {CBaseAudioProcessingObject::UnlockForProcess();return E_OUTOFMEMORY;}
    capacity=std::min((*in)->u32MaxFrameCount,(*out)->u32MaxFrameCount);
    return S_OK;
  }
  HRESULT STDMETHODCALLTYPE UnlockForProcess() override {
    HRESULT hr=CBaseAudioProcessingObject::UnlockForProcess();
    if(SUCCEEDED(hr)){capacity=0;dsp.reset();}
    return hr;
  }
  void STDMETHODCALLTYPE APOProcess(UINT32 ni,APO_CONNECTION_PROPERTY** in,
                                     UINT32 no,APO_CONNECTION_PROPERTY** out) override {
    if(ni!=1 || no!=1 || !in || !out || !*in || !*out)return;
    auto a=**in;
    auto& b=**out;
    auto n=a.u32ValidFrameCount;
    b.u32ValidFrameCount=0; b.u32BufferFlags=BUFFER_INVALID;
    if(!dsp || n>capacity || !b.pBuffer || a.u32BufferFlags==BUFFER_INVALID)return;
    auto src=reinterpret_cast<const float*>(a.pBuffer);
    auto dst=reinterpret_cast<float*>(b.pBuffer);
    if(a.u32BufferFlags==BUFFER_SILENT){
      std::fill_n(dst,size_t(channels)*n,0.f);
      src=dst;
    }
    if(!src)return;
    if(!channel.p){
      if(src!=dst)std::copy_n(src,size_t(channels)*n,dst);
    }else render(src,dst,n);
    if(channel.p) InterlockedIncrement(&channel.p->heartbeat);
    b.u32ValidFrameCount=n;
    b.u32BufferFlags=BUFFER_VALID;
    if(a.u32BufferFlags==BUFFER_SILENT &&
       std::all_of(dst,dst+size_t(channels)*n,[](float x){return x==0;}))b.u32BufferFlags=BUFFER_SILENT;
  }
};
}
