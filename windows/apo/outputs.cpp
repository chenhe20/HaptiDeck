// Read-only inventory. Never open a playback stream or change device settings.
#define NOMINMAX
#include <windows.h>
#include <initguid.h>
#include <mmdeviceapi.h>
#include <audioclient.h>
#include <devicetopology.h>
#include <functiondiscoverykeys_devpkey.h>
#include <cfgmgr32.h>
#include <ks.h>
#include <ksmedia.h>
#include <devpkey.h>
#include <wrl/client.h>
#include <string>
#include <cstdio>
using Microsoft::WRL::ComPtr;
using std::wstring;
template<class T> struct Task { T* p=nullptr; ~Task(){CoTaskMemFree(p);} };
struct Key {
  HKEY key=nullptr;
  ~Key(){ if(key)RegCloseKey(key); }
};
wstring readValue(HKEY key,const wchar_t* value){
  wchar_t buf[1024]{}; DWORD size=sizeof(buf);
  auto rc=RegGetValueW(key,nullptr,value,RRF_RT_REG_SZ|RRF_RT_REG_MULTI_SZ,nullptr,buf,&size);
  if(rc==ERROR_FILE_NOT_FOUND)return L"-";
  if(rc!=ERROR_SUCCESS || !*buf || size>sizeof(buf) || size/2>wcslen(buf)+2)return L"unknown";
  return buf;
}
wstring layout(HKEY key){
  Key fx;
  auto rc=RegOpenKeyExW(key,L"FX",0,KEY_READ,&fx.key);
  if(rc==ERROR_FILE_NOT_FOUND){
    Key ms;
    rc=RegOpenKeyExW(key,L"MSFX",0,KEY_READ,&ms.key);
    return rc==ERROR_FILE_NOT_FOUND?L"empty":rc==ERROR_SUCCESS?L"inbox":L"unknown";
  }
  DWORD count=0;
  Key zero;
  if(rc!=ERROR_SUCCESS || RegQueryInfoKeyW(fx.key,nullptr,nullptr,nullptr,&count,nullptr,
     nullptr,nullptr,nullptr,nullptr,nullptr,nullptr)!=ERROR_SUCCESS || count!=1 ||
     RegOpenKeyExW(fx.key,L"0",0,KEY_READ,&zero.key)!=ERROR_SUCCESS)return L"review";
  auto read=[&](int id){return readValue(zero.key,(L"{D04E05A6-594B-4fb6-A80D-01AF5EED7D1D},"+std::to_wstring(id)).c_str());};
  if(read(15)!=L"-" || read(2)!=L"-")return L"occupied";
  auto association=read(0),efx=read(7);
  auto modes=readValue(zero.key,L"{D3993A3F-99C2-4402-B5EC-A92A0367664B},7");
  if(association!=L"{00000000-0000-0000-0000-000000000000}")return L"review";
  if(efx==L"-" && modes==L"-")return L"free-efx";
  if(modes==L"{C18E2F7E-933D-4965-B7D1-1EEF228D2AF3}" && efx.size()==38)return efx;
  return L"review";
}
bool inspect(IMMDevice* d){
  ComPtr<IPropertyStore> props;
  PROPVARIANT v{};
  if(FAILED(d->OpenPropertyStore(STGM_READ,&props)) ||
     FAILED(props->GetValue(PKEY_AudioEndpoint_Disable_SysFx,&v)))return false;
  bool disabled=v.vt!=VT_EMPTY && (v.vt!=VT_UI4 || v.ulVal!=0);
  PropVariantClear(&v);
  ComPtr<IAudioClient> client; Task<WAVEFORMATEX> mix;
  if(FAILED(d->Activate(__uuidof(IAudioClient),CLSCTX_ALL,nullptr,(void**)client.GetAddressOf())) ||
     FAILED(client->GetMixFormat(&mix.p)))return false;
  bool floating=mix.p->wFormatTag==WAVE_FORMAT_IEEE_FLOAT && mix.p->wBitsPerSample==32;
  if(mix.p->wFormatTag==WAVE_FORMAT_EXTENSIBLE &&
     mix.p->cbSize>=sizeof(WAVEFORMATEXTENSIBLE)-sizeof(WAVEFORMATEX)){
    auto fmt=reinterpret_cast<const WAVEFORMATEXTENSIBLE*>(mix.p);
    floating=fmt->SubFormat==KSDATAFORMAT_SUBTYPE_IEEE_FLOAT && mix.p->wBitsPerSample==32 &&
      fmt->Samples.wValidBitsPerSample==32 && (mix.p->nChannels<=2 || (fmt->dwChannelMask&3)==3);
  }
  ComPtr<IDeviceTopology> topology;
  if(FAILED(d->Activate(__uuidof(IDeviceTopology),CLSCTX_ALL,nullptr,(void**)topology.GetAddressOf())))return false;
  ComPtr<IConnector> pin,peer;
  ComPtr<IPart> part;
  Task<WCHAR> path;
  if(FAILED(topology->GetConnector(0,&pin)) || FAILED(pin->GetConnectedTo(&peer)) ||
     FAILED(peer.As(&part)) || FAILED(pin->GetDeviceIdConnectedTo(&path.p)))return false;
  if(!path.p)return false;
  GUID subtype{};WCHAR buf[64]{};
  if(SUCCEEDED(part->GetSubType(&subtype)))StringFromGUID2(subtype,buf,64);
  // Only accept a path validated by Configuration Manager. Do not log
  // endpoint GUIDs, friendly names, device instance IDs or serial numbers.
  wstring pathText=path.p;
  auto start=pathText.find(L"\\\\?\\");
  if(start==wstring::npos || !*buf)return false;
  auto link=pathText.substr(start);
  auto sep=link.rfind(L'\\');
  if(sep==wstring::npos || sep<=3 || sep+1>=link.size())return false;
  auto ref=link.substr(sep+1);
  DEVPROPTYPE type=0; wchar_t instance[MAX_DEVICE_ID_LEN]{};
  ULONG bytes=sizeof(instance);
  if(CM_Get_Device_Interface_PropertyW(link.c_str(),&DEVPKEY_Device_InstanceId,&type,
      (PBYTE)instance,&bytes,0)!=CR_SUCCESS || type!=DEVPROP_TYPE_STRING)return false;
  DEVINST node;
  if(CM_Locate_DevNodeW(&node,instance,CM_LOCATE_DEVNODE_NORMAL)!=CR_SUCCESS)return false;
  wchar_t hardware[2048]{},driver[128]{};
  bytes=sizeof(hardware);
  if(CM_Get_DevNode_PropertyW(node,&DEVPKEY_Device_HardwareIds,&type,(PBYTE)hardware,&bytes,0)!=CR_SUCCESS ||
     type!=DEVPROP_TYPE_STRING_LIST)return false;
  bytes=sizeof(driver);
  if(CM_Get_DevNode_PropertyW(node,&DEVPKEY_Device_DriverVersion,&type,(PBYTE)driver,&bytes,0)!=CR_SUCCESS ||
     type!=DEVPROP_TYPE_STRING)return false;
  Key k;
  wstring fx=L"unknown";
  if(CM_Open_Device_Interface_KeyW(link.c_str(),KEY_READ,RegDisposition_OpenExisting,&k.key,0)==CR_SUCCESS)
    fx=layout(k.key);
  wprintf(L"%s\t%s\t%s\t%s\t%u\t%u\t%s\t%s\t%s\n",hardware,driver,ref.c_str(),buf,
          mix.p->nChannels,mix.p->nSamplesPerSec,fx.c_str(),disabled?L"off":L"allowed",floating?L"float32":L"review");
  return true;
}
int main(){
  wprintf(L"HardwareId\tDriver\tInterface\tPin\tChannels\tRate\tEffects\tSystemFX\tFormat\n");
  if(FAILED(CoInitializeEx(nullptr,COINIT_MULTITHREADED)))return 1;
  {
    ComPtr<IMMDeviceEnumerator> enumerator;
    ComPtr<IMMDeviceCollection> list;
    UINT count=0;
    if(FAILED(CoCreateInstance(__uuidof(MMDeviceEnumerator),nullptr,CLSCTX_ALL,IID_PPV_ARGS(&enumerator))) ||
       FAILED(enumerator->EnumAudioEndpoints(eRender,DEVICE_STATE_ACTIVE,&list)) ||
       FAILED(list->GetCount(&count)))return 2;
    for(UINT i=0;i<count;i++){
      ComPtr<IMMDevice> d;
      if(FAILED(list->Item(i,&d)) || !inspect(d.Get()))fwprintf(stderr,L"Output %u needs manual review\n",i);
    }
  }
  CoUninitialize();
}
