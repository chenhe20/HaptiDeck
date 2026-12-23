#pragma once
#include "Monitor.hpp"
#include "OutputWatch.hpp"

namespace deck {
// Owned by the window thread. The audio worker only reads canSend().
// A default output notification never grants permission to attach effects.
class MixFollow {
  Monitor monitor;
  OutputWatch watch;
  std::wstring root,helper,endpoint,name;
  HANDLE child=nullptr;
  std::atomic<bool> routed{true};
  ULONGLONG due=0,scan=0;
  int status=-1,retries=0;
  bool scheduled=false,managed=false,initialized=false;
  bool enrolled() const {
    return GetFileAttributesW((root+L"PRI.enabled").c_str())!=INVALID_FILE_ATTRIBUTES;
  }
  void schedule(ULONGLONG when) {
    due=when;scheduled=true;status=-1;
    routed=!managed;
  }
  void launch(const wchar_t* option) {
    scheduled=false;
    status=-1;
    routed=!managed;
    auto cmd=L"\""+helper+L"\" "+option;
    STARTUPINFOW si{sizeof(si)};
    PROCESS_INFORMATION pi{};
    if(!CreateProcessW(helper.c_str(),cmd.data(),nullptr,nullptr,FALSE,CREATE_NO_WINDOW,
                       nullptr,root.c_str(),&si,&pi)){status=11;return;}
    CloseHandle(pi.hThread);
    child=pi.hProcess;
  }
public:
  ~MixFollow(){if(child)CloseHandle(child);}
  bool canSend() const {return routed.load();}
  std::wstring message() const {
    if(helper.empty())return {};
    return L"mix|"+std::to_wstring(status)+L"|"+name;
  }
  void start() {
    wchar_t path[32768];
    auto n=GetModuleFileNameW(nullptr,path,32768);
    if(!n || n>=32768)return;
    root.assign(path,n);
    root.resize(root.find_last_of(L'\\')+1);
    if(GetFileAttributesW((root+L"HaptiDeckPRI.exe").c_str())==INVALID_FILE_ATTRIBUTES)return;
    helper=root+L"HaptiDeckPRI.exe";
    managed=enrolled();
    watch.start();
    poll();
  }
  void poll() {
    if(helper.empty())return;
    auto now=GetTickCount64();
    bool done=child && WaitForSingleObject(child,0)==WAIT_OBJECT_0;
    if(watch.changed() || now>=scan || done){
      scan=now+5000;
      auto out=monitor.output();
      auto id=Monitor::id(out.Get());
      if(!initialized || id!=endpoint){
        endpoint=id;
        name=Monitor::friendlyName(out.Get());
        retries=0;
        schedule(now+(initialized?650:0));
        initialized=true;
      }
    }
    if(done){
      DWORD code=11;
      GetExitCodeProcess(child,&code);
      CloseHandle(child);child=nullptr;
      managed=enrolled();
      if(!scheduled){
        status=int(code);
        if((code==26 || code==12 || code==24) && retries++<2)schedule(now+1500);
      }
      routed=!managed || status==0;
    }
    if(child || !scheduled || now<due)return;
    scheduled=false;
    if(endpoint.empty())status=12;
    else if(!managed)status=25;
    else launch(L"--follow");
  }
  void request(bool english) {
    if(helper.empty() || child || scheduled || status!=25)return;
    retries=0;
    launch(english?L"--request en":L"--request zh");
  }
  void retry() {
    if(helper.empty() || child)return;
    retries=0;scan=0;managed=enrolled();schedule(0);
  }
};
}
