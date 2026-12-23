#pragma once
#include <audioclient.h>
#include <mmdeviceapi.h>
#include <propsys.h>
#include <wrl/client.h>
#include <string>
#include <vector>

// Optional full replacement: monitor an independent playback bus on the
// default speakers. Pin both endpoints so a default device change cannot
// turn this into a feedback loop. Never change system or per-app routes.
struct Monitor {
  template<class T> using Ptr=Microsoft::WRL::ComPtr<T>;
  Ptr<IMMDeviceEnumerator> devices;
  Ptr<IAudioClient> client;
  Ptr<IAudioRenderClient> render;
  std::vector<std::wstring> sources;
  std::wstring source, sink;
  UINT32 capacity=0;
  bool started=false;

  static std::wstring id(IMMDevice* device) {
    LPWSTR raw=nullptr;
    if (!device || FAILED(device->GetId(&raw))) return {};
    std::wstring result(raw);
    CoTaskMemFree(raw);
    return result;
  }
  Ptr<IMMDevice> output() {
    Ptr<IMMDevice> device;
    if (!devices && FAILED(CoCreateInstance(__uuidof(MMDeviceEnumerator),nullptr,
                                            CLSCTX_ALL,IID_PPV_ARGS(&devices)))) return {};
    devices->GetDefaultAudioEndpoint(eRender,eConsole,&device);
    return device;
  }
  static std::wstring friendlyName(IMMDevice* device) {
    Ptr<IPropertyStore> props;
    if(!device || FAILED(device->OpenPropertyStore(STGM_READ,&props)))return {};
    std::wstring name;
    static const PROPERTYKEY friendly={{0xa45c254e,0xdf1c,0x4efd,{0x80,0x20,0x67,0xd1,0x46,0xa8,0x50,0xe0}},14};
    PROPVARIANT v{};
    if (SUCCEEDED(props->GetValue(friendly,&v)) && v.vt==VT_LPWSTR && v.pwszVal) {
      name=v.pwszVal;
      for (auto &c:name) if (c==L'|' || c<32) c=' ';
    }
    PropVariantClear(&v);
    return name;
  }
  std::wstring list() {
    std::wstring names;
    auto target=output();
    Ptr<IMMDeviceCollection> endpoints;
    sources.clear();
    if (!target || FAILED(devices->EnumAudioEndpoints(eRender,DEVICE_STATE_ACTIVE,&endpoints))) return {};
    UINT count=0;
    endpoints->GetCount(&count);
    for(UINT i=0;i<count;i++) {
      Ptr<IMMDevice> device;
      if (FAILED(endpoints->Item(i,&device))) continue;
      auto key=id(device.Get());
      if (key.empty() || key==id(target.Get())) continue;
      auto name=friendlyName(device.Get());
      if(!name.empty()){
        names+=(sources.empty() ? L"" : L"\n")+name;
        sources.push_back(key);
      }
    }
    return names;
  }
  void close() {
    if (client) client->Stop();
    render.Reset(); client.Reset(); sink.clear(); started=false;
  }
  ~Monitor(){ close(); }
  bool open(int rate) {
    auto device=output();
    auto next=id(device.Get());
    if (next.empty() || source==next || rate<16000 || rate>192000) return false;
    if (render && sink==next) return true;
    close();
    sink=next;
    WAVEFORMATEX fmt{WAVE_FORMAT_IEEE_FLOAT,2,DWORD(rate),DWORD(rate*8),8,32,0};
    return SUCCEEDED(device->Activate(__uuidof(IAudioClient),CLSCTX_ALL,nullptr,(void**)client.GetAddressOf())) &&
           SUCCEEDED(client->Initialize(AUDCLNT_SHAREMODE_SHARED,AUDCLNT_STREAMFLAGS_AUTOCONVERTPCM |
                     AUDCLNT_STREAMFLAGS_SRC_DEFAULT_QUALITY,1000000,0,&fmt,nullptr)) &&
           SUCCEEDED(client->GetBufferSize(&capacity)) &&
           SUCCEEDED(client->GetService(IID_PPV_ARGS(&render)));
  }
  bool play(const std::vector<float>& audio) {
    UINT32 used=0;
    if (!render || FAILED(client->GetCurrentPadding(&used))) return false;
    UINT32 n=std::min<UINT32>(capacity-used,UINT32(audio.size()/2));
    if (!n || used>capacity/2) return true;
    BYTE* dst=nullptr;
    if (FAILED(render->GetBuffer(n,&dst))) return false;
    memcpy(dst,audio.data(),n*8);
    if (FAILED(render->ReleaseBuffer(n,0))) return false;
    return started || (started=SUCCEEDED(client->Start()));
  }
};
