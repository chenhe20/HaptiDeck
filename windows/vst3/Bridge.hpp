#pragma once
#include "../apo/Control.hpp"

namespace deck {
// Separate user-session namespace. Only the plug-in creates a page, and
// only one instance may consume button edges. No audio or handles cross it.
// Build tests must never send synthetic controls to a running live rack.
#if defined(HAPTIDECK_RELEASE)
inline constexpr bool isolatedHost=false;
#else
inline const bool isolatedHost=GetEnvironmentVariableW(L"HAPTIDECK_TEST_HOST",nullptr,0)!=0;
#endif
inline const auto pluginPage=isolatedHost?L"Local\\HaptiDeck.VST3.Test2":L"Local\\HaptiDeck.VST3.2";
inline const auto pluginOwner=isolatedHost?L"Local\\HaptiDeck.VST3.Test2.Owner":L"Local\\HaptiDeck.VST3.2.Owner";

struct PluginInput {
  Channel rx;
  HANDLE owner=nullptr;
  ~PluginInput(){close();}
  void close(){
    if(owner){
      if(rx.p)InterlockedExchange(&rx.p->magic,0);
      rx.close();
      CloseHandle(owner);
      owner=nullptr;
    }
  }
  bool attach(){
    close();
    auto guard=CreateEventW(nullptr,TRUE,FALSE,pluginOwner);
    if(!guard)return false;
    if(GetLastError()==ERROR_ALREADY_EXISTS){CloseHandle(guard);return false;}
    owner=guard;
    rx.h=CreateFileMappingW(INVALID_HANDLE_VALUE,nullptr,PAGE_READWRITE,0,sizeof(Page),pluginPage);
    if(rx.h)rx.p=static_cast<Page*>(MapViewOfFile(rx.h,FILE_MAP_WRITE,0,0,sizeof(Page)));
    if(!rx.p){close();return false;}
    // The panel may still hold the previous instance's mapping on reload.
    InterlockedExchange(&rx.p->magic,0);
    rx.discard();
    InterlockedExchange(&rx.p->consumed,Channel::read(rx.p->produced));
    rx.last=Channel::read(rx.p->seq);
    InterlockedExchange(&rx.p->magic,Channel::tag);
    return true;
  }
};

struct PluginOutput {
  Channel tx;
  ULONGLONG until=0,probe=0;
  bool live(ULONGLONG now)const{return tx.p && now<until;}
  void close(){
    if(tx.p && Channel::read(tx.p->magic)==Channel::tag){
      undertone::Profile muted;
      muted.v[undertone::Profile::Volume]=0;
      tx.send({},muted,140);
    }
    tx.close();until=probe=0;
  }
  void poll(ULONGLONG now){
    if(tx.p && Channel::read(tx.p->magic)!=Channel::tag)close();
    if(!tx.p && now>=probe){
      probe=now+250;
      tx.open(pluginPage);
    }
    if(!tx.p)return;
    auto beat=Channel::read(tx.p->heartbeat);
    if(beat!=tx.last){tx.last=beat; until=now+180;}
  }
};
}
