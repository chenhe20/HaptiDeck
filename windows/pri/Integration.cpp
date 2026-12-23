// Per-user PRI 1.0.1 integration. No registry writes, service controls,
// device routing, process volume changes or elevated script interpreter.
// Only the pinned upstream installer and device utility request elevation.
#define NOMINMAX
#define WIN32_LEAN_AND_MEAN
#include <windows.h>
#include <shlobj.h>
#include <audioclient.h>
#include "../apo/Control.hpp"
#include <initguid.h>
#include <mmdeviceapi.h>
#include <functiondiscoverykeys_devpkey.h>
#include <shlwapi.h>
#include <shellapi.h>
#include <xmllite.h>
#include <tlhelp32.h>
#include <wrl/client.h>
#include <bcrypt.h>
#include <filesystem>
#include <fstream>
#include <sstream>
#include <vector>
#include <string>
#include <algorithm>
#include <cstdio>
#include "plugin_hash.h"

namespace fs=std::filesystem;
using namespace std;
using Microsoft::WRL::ComPtr;
namespace {
constexpr auto pluginRel=LR"(VST3\HaptiDeck.vst3\Contents\x86_64-win\HaptiDeck.vst3)";
constexpr auto clsid=L"{C06E99BA-ABC5-4FB7-9943-0306C073ADA5}";
constexpr auto backups=LR"(SOFTWARE\PRISystemRack\EndpointBackup)";
constexpr auto setupHash="99a8bf90722ee206cfe5450e548331e561e767973d41e6ce87843e6f2ee44301";
constexpr auto setupName=L"PRISystemRack-Setup-1.0.1.exe";
struct Device { wstring id,name; bool disabled=false; };
fs::path root,rack,host,tool,settings,plugin,marker;
bool same(const wstring& a,const wstring& b){return !_wcsicmp(a.c_str(),b.c_str());}
fs::path known(REFKNOWNFOLDERID f){
  PWSTR p=nullptr;
  if(FAILED(SHGetKnownFolderPath(f,0,nullptr,&p)))throw 10;
  fs::path result(p);
  CoTaskMemFree(p);
  return result;
}
wstring canonical(const wstring& s){
  GUID g{}; wchar_t buf[40]{};
  if(s.size()!=38 || s.front()!=L'{' || FAILED(CLSIDFromString(s.c_str(),&g))
     || !StringFromGUID2(g,buf,40) || !same(buf,s))return {};
  return buf;
}
Device endpointInfo(const wstring& id={}){
  ComPtr<IMMDeviceEnumerator> enumerator;
  ComPtr<IMMDevice> endpoint;
  ComPtr<IPropertyStore> props;
  if(FAILED(CoCreateInstance(__uuidof(MMDeviceEnumerator),nullptr,CLSCTX_ALL,IID_PPV_ARGS(&enumerator))) ||
     FAILED(id.empty()?enumerator->GetDefaultAudioEndpoint(eRender,eConsole,&endpoint):
                       enumerator->GetDevice((L"{0.0.0.00000000}."+id).c_str(),&endpoint)) ||
     FAILED(endpoint->OpenPropertyStore(STGM_READ,&props)))return {};
  auto str=[&](const PROPERTYKEY& key){
    PROPVARIANT v{}; wstring r;
    if(SUCCEEDED(props->GetValue(key,&v)) && v.vt==VT_LPWSTR && v.pwszVal) r=v.pwszVal;
    PropVariantClear(&v);
    return r;
  };
  Device d{canonical(str(PKEY_AudioEndpoint_GUID)),str(PKEY_Device_FriendlyName)};
  if(d.name.empty())d.name=d.id;
  PROPVARIANT v{};
  if(SUCCEEDED(props->GetValue(PKEY_AudioEndpoint_Disable_SysFx,&v)))
    d.disabled=v.vt==VT_UI4 && v.ulVal!=0;
  PropVariantClear(&v);
  return d;
}
Device current(){return endpointInfo();}
bool key(const wstring& path){
  HKEY k{};
  if(RegOpenKeyExW(HKEY_LOCAL_MACHINE,path.c_str(),0,KEY_READ,&k)!=ERROR_SUCCESS)return false;
  RegCloseKey(k);return true;
}
wstring render(const wstring& id){
  return LR"(SOFTWARE\Microsoft\Windows\CurrentVersion\MMDevices\Audio\Render\)"+id;
}
bool attached(const wstring& id){
  wchar_t value[64]{}; DWORD size=sizeof(value);
  return RegGetValueW(HKEY_LOCAL_MACHINE,(render(id)+L"\\FxProperties").c_str(),
    L"{d04e05a6-594b-4fb6-a80d-01af5eed7d1d},2",RRF_RT_REG_SZ,nullptr,value,&size)==0 && same(value,clsid);
}
bool backup(const wstring& id){return key(wstring(backups)+L"\\"+id);}
bool protectedOff(){
  DWORD value=0,size=sizeof(value);
  return RegGetValueW(HKEY_LOCAL_MACHINE,LR"(SOFTWARE\Microsoft\Windows\CurrentVersion\Audio)",
    L"DisableProtectedAudioDG",RRF_RT_REG_DWORD,nullptr,&value,&size)==0 && value==1;
}
string utf8(const wstring& w){
  auto n=WideCharToMultiByte(CP_UTF8,WC_ERR_INVALID_CHARS,w.c_str(),-1,nullptr,0,nullptr,nullptr);
  if(n<=0)throw 11;
  string s(n,'\0');
  WideCharToMultiByte(CP_UTF8,WC_ERR_INVALID_CHARS,w.c_str(),-1,s.data(),n,nullptr,nullptr);
  s.pop_back(); return s;
}
string xml(const wstring& v){
  string r;
  for(char c:utf8(v))switch(c){
    case '&':r+="&amp;";break;
    case '"':r+="&quot;";break;
    case '<':r+="&lt;";break;
    case '>':r+="&gt;";break;
    default:r+=((unsigned char)c<32?' ':c);
  }
  return r;
}
// PRI's loader resolves single-class VST3 files using 'file' alone.
// Never copy a JUCE cache, binary state, local editor geometry or a device ID.
string preset(const Device& d,const fs::path& module){
  return "<?xml version=\"1.0\" encoding=\"UTF-8\"?>\n<PROPERTIES>\n"
    "<VALUE name=\"appRacks\" val=\"0\"/>\n"
    "<VALUE name=\"rack\"><PRISystemRack version=\"3\" inputGainDb=\"0\" outputGainDb=\"0\" bypassAll=\"0\">\n"
    "<Plugin enabled=\"1\" alwaysProcess=\"0\" view=\"2\" file=\""+xml(module.native())+
    "\"/>\n</PRISystemRack></VALUE>\n<VALUE name=\"endpointGuid\" val=\""+xml(d.id)+
    "\"/>\n<VALUE name=\"endpointName\" val=\""+xml(d.name)+"\"/>\n</PROPERTIES>\n";
}
bool createOnly(const fs::path& file,const string& data){
  fs::create_directories(file.parent_path());
  HANDLE h=CreateFileW(file.c_str(),GENERIC_WRITE,0,nullptr,CREATE_NEW,FILE_ATTRIBUTE_NORMAL,nullptr);
  if(h==INVALID_HANDLE_VALUE)return false;
  DWORD wrote=0;
  bool ok=WriteFile(h,data.data(),DWORD(data.size()),&wrote,nullptr) && wrote==data.size() && FlushFileBuffers(h);
  CloseHandle(h);
  if(!ok)DeleteFileW(file.c_str());
  return ok;
}
// Accept a previously generated rack after JUCE has re-serialized it.
// Anything ambiguous or containing other effects is left alone.
bool matching(const fs::path& file,const wstring& id,const fs::path& module){
  ComPtr<IStream> in;
  ComPtr<IXmlReader> r;
  if(FAILED(SHCreateStreamOnFileEx(file.c_str(),STGM_READ|STGM_SHARE_DENY_WRITE,0,FALSE,nullptr,&in)) ||
     FAILED(CreateXmlReader(__uuidof(IXmlReader),&r,nullptr)) ||
     FAILED(r->SetProperty(XmlReaderProperty_DtdProcessing,DtdProcessing_Prohibit)) ||
     FAILED(r->SetInput(in.Get())))return false;
  auto attr=[&](PCWSTR a){
    wstring s; const wchar_t* v=nullptr;
    if(r->MoveToAttributeByName(a,nullptr)==S_OK){
      if(r->GetValue(&v,nullptr)==S_OK && v)s=v;
      r->MoveToElement();
    }
    return s;
  };
  unsigned endpoints=0,racks=0,modules=0;
  XmlNodeType t; HRESULT hr;
  while((hr=r->Read(&t))==S_OK){
    if(t!=XmlNodeType_Element)continue;
    const wchar_t* name=nullptr;
    if(FAILED(r->GetLocalName(&name,nullptr)))return false;
    wstring tag=name;
    if(tag==L"AppRack")return false;
    if(tag==L"VALUE" && attr(L"name")==L"endpointGuid"){
      if(!same(attr(L"val"),id))return false;
      ++endpoints;
    }
    if(tag==L"PRISystemRack"){
      if(attr(L"bypassAll")!=L"0")return false;
      ++racks;
    }
    if(tag==L"Plugin"){
      if(!same(attr(L"file"),module.native()) || attr(L"enabled")!=L"1" || attr(L"deferLoad")==L"1")return false;
      ++modules;
    }
  }
  return hr==S_FALSE && endpoints==1 && modules==1 && racks==1;
}
// Deny writes/deletion to the checked file until ShellExecute has started it.
struct CheckedFile {
  HANDLE h=INVALID_HANDLE_VALUE;
  CheckedFile(const fs::path& path,const char* digest){
    h=CreateFileW(path.c_str(),GENERIC_READ,FILE_SHARE_READ,nullptr,OPEN_EXISTING,FILE_ATTRIBUTE_NORMAL,nullptr);
    if(h==INVALID_HANDLE_VALUE)return;
    LARGE_INTEGER size{};
    if(GetFileSizeEx(h,&size) && size.QuadPart>0 && size.QuadPart<128*1024*1024){
      vector<UCHAR> bytes(static_cast<size_t>(size.QuadPart));
      DWORD read=0; UCHAR sha[32]{};
      if(ReadFile(h,bytes.data(),DWORD(bytes.size()),&read,nullptr) && read==bytes.size() &&
         BCryptHash(BCRYPT_SHA256_ALG_HANDLE,nullptr,0,bytes.data(),read,sha,32)==0){
        char result[65]{};
        for(int i=0;i<32;++i)sprintf_s(result+2*i,65-2*i,"%02x",sha[i]);
        if(!_stricmp(result,digest))return;
      }
    }
    CloseHandle(h);h=INVALID_HANDLE_VALUE;
  }
  operator bool()const{return h!=INVALID_HANDLE_VALUE;}
  ~CheckedFile(){if(*this)CloseHandle(h);}
};
constexpr auto hostHash="67BFAFA35947A1069A88E97D527E6B8B2E4EA65870A2B03A965BFF6F2E226F49";
constexpr auto toolHash="7429C8739A66633EB6959EE0D13BB31CA8DBD8E62B0955A0468C862B8744D6CA";
bool valid(){
  return CheckedFile(host,hostHash) && CheckedFile(tool,toolHash) &&
    CheckedFile(rack/L"PRISystemRackScanner.exe","A1451F7C7C5F0053ACF46D90F509C3A666312E6FD488045018F9DDEFF715238D") &&
    CheckedFile(rack/L"PRISystemRackAPO.dll","EC01FE28094C9633DC367838814F572FBBC5C8283B672456C9EFF6ECF3CE5562");
}
bool run(const fs::path& exe,const char* digest,const wstring& args,bool elevate){
  CheckedFile check(exe,digest);
  if(!check)return false;
  auto dir=exe.parent_path();
  SHELLEXECUTEINFOW s{sizeof(s)};
  s.fMask=SEE_MASK_NOCLOSEPROCESS|SEE_MASK_NOASYNC|SEE_MASK_FLAG_NO_UI;
  s.lpFile=exe.c_str();s.lpParameters=args.c_str();s.lpDirectory=dir.c_str();
  s.lpVerb=elevate?L"runas":L"open";s.nShow=SW_HIDE;
  if(!ShellExecuteExW(&s) || !s.hProcess)return false;
  DWORD rc=0;
  if(elevate){
    WaitForSingleObject(s.hProcess,INFINITE);
    if(!GetExitCodeProcess(s.hProcess,&rc))rc=1;
  }
  CloseHandle(s.hProcess);
  return rc==0;
}
DWORD running(){
  DWORD session=0,found=0;ProcessIdToSessionId(GetCurrentProcessId(),&session);
  auto snap=CreateToolhelp32Snapshot(TH32CS_SNAPPROCESS,0);
  if(snap==INVALID_HANDLE_VALUE)return 0;
  PROCESSENTRY32W e{sizeof(e)};
  for(BOOL more=Process32FirstW(snap,&e);more;more=Process32NextW(snap,&e)){
    DWORD sid=0;
    if(!same(e.szExeFile,L"PRISystemRack.exe") || !ProcessIdToSessionId(e.th32ProcessID,&sid) || sid!=session)continue;
    HANDLE proc=OpenProcess(PROCESS_QUERY_LIMITED_INFORMATION,FALSE,e.th32ProcessID);
    if(!proc)continue;
    DWORD size=32768;wchar_t path[32768];
    if(QueryFullProcessImageNameW(proc,0,path,&size) && same(path,host.native()))found=e.th32ProcessID;
    CloseHandle(proc);
    if(found)break;
  }
  CloseHandle(snap);return found;
}
bool loaded(){
  auto pid=running();if(!pid)return false;
  auto snap=CreateToolhelp32Snapshot(TH32CS_SNAPMODULE,pid);
  if(snap==INVALID_HANDLE_VALUE)return false;
  MODULEENTRY32W m{sizeof(m)};bool ok=false;
  for(BOOL more=Module32FirstW(snap,&m);more;more=Module32NextW(snap,&m))
    if(same(m.szExePath,plugin.native())){ok=true;break;}
  CloseHandle(snap);return ok;
}
// Send only silence through WASAPI shared mode and watch the plugin's
// existing non-bypassed process counter. No loopback capture or test tone.
bool callbacks(const wstring& target){
  ComPtr<IMMDeviceEnumerator> e;
  ComPtr<IMMDevice> device;
  ComPtr<IAudioClient> client;
  ComPtr<IAudioRenderClient> renderClient;
  if(FAILED(CoCreateInstance(__uuidof(MMDeviceEnumerator),nullptr,CLSCTX_ALL,IID_PPV_ARGS(&e))) ||
     FAILED(e->GetDefaultAudioEndpoint(eRender,eConsole,&device)) ||
     FAILED(device->Activate(__uuidof(IAudioClient),CLSCTX_ALL,nullptr,&client)))return false;
  WAVEFORMATEX* fmt=nullptr;
  if(FAILED(client->GetMixFormat(&fmt)))return false;
  auto hr=client->Initialize(AUDCLNT_SHAREMODE_SHARED,AUDCLNT_STREAMFLAGS_NOPERSIST,
                             2000000,0,fmt,nullptr);
  CoTaskMemFree(fmt);
  UINT32 size=0;
  if(FAILED(hr) || FAILED(client->GetBufferSize(&size)) ||
     FAILED(client->GetService(IID_PPV_ARGS(&renderClient))))return false;
  auto feed=[&]{
    UINT32 pending=0;
    BYTE* data=nullptr;
    if(FAILED(client->GetCurrentPadding(&pending)) || pending>size)return false;
    if(pending==size)return true;
    return SUCCEEDED(renderClient->GetBuffer(size-pending,&data)) &&
           SUCCEEDED(renderClient->ReleaseBuffer(size-pending,AUDCLNT_BUFFERFLAGS_SILENT));
  };
  if(!feed() || FAILED(client->Start()))return false;
  unsigned changes=0;
  LONG previous=0;
  for(unsigned i=0;i<200 && changes<5;++i){
    Sleep(40);
    if(!feed())break;
    HANDLE h=OpenFileMappingW(FILE_MAP_READ,FALSE,L"Local\\HaptiDeck.VST3.2");
    if(!h)continue;
    auto page=static_cast<const deck::Page*>(MapViewOfFile(h,FILE_MAP_READ,0,0,sizeof(deck::Page)));
    if(page){
      const volatile deck::Page* p=page;
      LONG now=p->heartbeat;
      if(p->magic==deck::Channel::tag && now!=previous)++changes;
      previous=now;
      UnmapViewOfFile(page);
    }
    CloseHandle(h);
  }
  client->Stop();
  return changes>=5 && loaded() && current().id==target;
}
bool stop(){
  if(!running())return true;
  if(!run(host,hostHash,L"--quit",false))return false;
  for(int i=0;i<100 && running();++i)Sleep(100);
  return !running();
}
int start(){
  if(!running() && !run(host,hostHash,L"--tray",false))return 21;
  // Wait beyond the temporary module load during JUCE's initial scan.
  for(int n=0,count=0;n<100;++n){
    Sleep(200);
    if(!loaded()){count=0;continue;}
    if(++count>=5)return 0;
  }
  return 22;
}
wstring tracked(bool& own,bool* generated=nullptr){
  wifstream f(marker);wstring id;int value=0;
  if(!(f>>id>>value))return {};
  own=value==1;
  if(generated){int created=0;f>>created;*generated=created==1;}
  return canonical(id);
}
int plan(const Device& d){
  if(d.id.empty() || !key(render(d.id)) || d.disabled)return 12;
  auto name=d.name;
  for(auto& ch:name)if(ch<32)ch=L' ';
  wstring ini=L"\ufeff[device]\r\nid="+d.id+L"\r\nname="+name+L"\r\n";
  ofstream out(root/L"pri-plan.ini",ios::binary);
  out.write((const char*)ini.data(),ini.size()*sizeof(wchar_t));
  out.close();return out?0:11;
}
#ifndef PRI_TEST
#include "Provision.inc"
int command(int argc,wchar_t** argv){
  if(argc<2)return 2;
  wchar_t path[32768];
  auto n=GetModuleFileNameW(nullptr,path,32768);if(!n || n>=32768)return 10;
  root=fs::path(path).parent_path();
  rack=known(FOLDERID_ProgramFiles)/L"PRISystemRack";
  host=rack/L"PRISystemRack.exe";tool=rack/L"PRISystemRackSetup.exe";
  settings=known(FOLDERID_RoamingAppData)/L"PRISystemRack"/L"PRISystemRack.settings";
  plugin=root/pluginRel;marker=root/L"PRI.enabled";
  wstring op=argv[1];
  if(op==L"--plan")return plan(current());
  if(op==L"--follow")return follow(current());
  if(op==L"--request" && argc==3){
    const auto d=current();
    if(d.id.empty() || d.disabled)return 12;
    bool en=wstring(argv[2])==L"en";
    wstring message=(en?L"Enable system mixing for ":L"为以下设备启用系统混音？\n")+d.name+
      (en?L"?\n\nWindows will ask for administrator approval. PRI backs up and replaces the effects on this device, and audio may pause briefly. HaptiDeck will follow this output automatically next time.\n\n":
          L"\n\n首次启用可能需要管理员确认。PRI 将备份并替换此设备的音效，声音可能短暂停顿。下次切回这台设备时，HaptiDeck 会自动跟随。\n\n");
    if(!fs::exists(host) || !protectedOff())
      message+=en?L"Installing unsigned PRI lowers Windows audio protection for the entire computer. This persists after uninstall and can affect protected content.\n":
                  L"安装未签名的 PRI 会降低整台电脑的 Windows 音频保护，可能影响受保护内容。卸载后该设置仍会保留。\n";
    message+=en?L"Continue?":L"是否继续？";
    if(MessageBoxW(nullptr,message.c_str(),L"HaptiDeck",MB_YESNO|MB_ICONWARNING|MB_DEFBUTTON2|MB_SETFOREGROUND)!=IDYES)return NeedsConsent;
    return follow(current(),d.id);
  }
  if(op==L"--check"){
    auto d=current();
    if(auto e=eligible(d,d.id))return e;
    if(!CheckedFile(plugin,PLUGIN_SHA256))return 15;
    if(!attached(d.id) || !matching(settings,d.id,plugin))return 19;
    return !loaded()?22:callbacks(d.id)?0:24;
  }
  if(op==L"--inspect" && argc==3){
    plugin=fs::path(argv[2])/pluginRel;
    marker=fs::path(argv[2])/L"PRI.enabled";
    auto d=current();
    if(auto e=eligible(d,d.id))return e;
    if(!loaded() || !matching(settings,d.id,plugin) || !attached(d.id))return 22;
    return callbacks(d.id)?0:24;
  }
  if(op==L"--prepare" && argc==4){
    plugin=fs::path(argv[3])/pluginRel;
    marker=fs::path(argv[3])/L"PRI.enabled";
    auto d=current();
    if(auto e=prepare(d,argv[2]))return e;
    return 0;
  }
  if(op==L"--enable" && argc==3){
    if(!canonical(argv[2]).empty() && fs::exists(marker))return follow(current(),canonical(argv[2]));
    return enable(current(),argv[2]);
  }
  if(op==L"--start"){
    bool own=false;auto id=tracked(own);
    if(id.empty() || !attached(id) || !valid() || !protectedOff() ||
       !matching(settings,id,plugin) || !CheckedFile(plugin,PLUGIN_SHA256))return 20;
    return start();
  }
  if(op==L"--release")return release();
  return 2;
}
#endif
}
#ifndef PRI_TEST
int wmain(int argc,wchar_t** argv){
  if(FAILED(CoInitializeEx(nullptr,COINIT_APARTMENTTHREADED)))return 10;
  HANDLE gate=CreateMutexW(nullptr,FALSE,L"Local\\HaptiDeck.PRI.Configure");
  if(!gate)return 11;
  auto wait=WaitForSingleObject(gate,0);
  if(wait!=WAIT_OBJECT_0 && wait!=WAIT_ABANDONED){CloseHandle(gate);CoUninitialize();return 26;}
  int result=10;
  try{result=command(argc,argv);}catch(int n){result=n;}catch(...){result=11;}
  ReleaseMutex(gate);CloseHandle(gate);
  CoUninitialize();
  printf("HaptiDeck PRI: %d\n",result);return result;
}
#endif
