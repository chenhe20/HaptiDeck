#pragma once
#include <mmdeviceapi.h>
#include <wrl/client.h>
#include <atomic>
#include <new>

namespace deck {
// MMDevice invokes these on a system callback thread. No COM, enumeration,
// locks, window handles or pointers to App state escape onto that thread.
class OutputEvents final : public IMMNotificationClient {
  std::atomic<ULONG> refs{1};
  std::atomic<bool> dirty{false};
public:
  HRESULT STDMETHODCALLTYPE QueryInterface(REFIID id,void** p) override {
    if(!p)return E_POINTER;
    *p=nullptr;
    if(id!=IID_IUnknown && id!=__uuidof(IMMNotificationClient))return E_NOINTERFACE;
    *p=static_cast<IMMNotificationClient*>(this);AddRef();return S_OK;
  }
  ULONG STDMETHODCALLTYPE AddRef() override {return ++refs;}
  ULONG STDMETHODCALLTYPE Release() override {
    auto n=--refs;
    if(!n)delete this;
    return n;
  }
  bool take(){return dirty.exchange(false);}
  HRESULT STDMETHODCALLTYPE OnDefaultDeviceChanged(EDataFlow flow,ERole role,LPCWSTR) override {
    if(flow==eRender && role==eConsole)dirty=true;
    return S_OK;
  }
  HRESULT STDMETHODCALLTYPE OnDeviceStateChanged(LPCWSTR,DWORD) override {dirty=true;return S_OK;}
  HRESULT STDMETHODCALLTYPE OnDeviceAdded(LPCWSTR) override {dirty=true;return S_OK;}
  HRESULT STDMETHODCALLTYPE OnDeviceRemoved(LPCWSTR) override {dirty=true;return S_OK;}
  HRESULT STDMETHODCALLTYPE OnPropertyValueChanged(LPCWSTR,const PROPERTYKEY key) override {
    // Only mix format changes. Volume and meter notifications must not
    // interrupt audio or cause continuous scans.
    static constexpr GUID engine={0xf19f064d,0x082c,0x4e27,{0xbc,0x73,0x68,0x82,0xa1,0xbb,0x8e,0x4c}};
    if(key.fmtid==engine && key.pid==0)dirty=true;
    return S_OK;
  }
};

class OutputWatch {
  Microsoft::WRL::ComPtr<IMMDeviceEnumerator> devices;
  Microsoft::WRL::ComPtr<OutputEvents> events;
public:
  OutputWatch()=default;
  OutputWatch(const OutputWatch&)=delete;
  ~OutputWatch(){
    if(events)devices->UnregisterEndpointNotificationCallback(events.Get());
  }
  bool start(){
    if(events)return true;
    if(!devices && FAILED(CoCreateInstance(__uuidof(MMDeviceEnumerator),nullptr,CLSCTX_ALL,
                                            IID_PPV_ARGS(&devices))))return false;
    events.Attach(new(std::nothrow) OutputEvents);
    if(events && FAILED(devices->RegisterEndpointNotificationCallback(events.Get())))events.Reset();
    return events!=nullptr;
  }
  bool changed(){return events && events->take();}
};
}
