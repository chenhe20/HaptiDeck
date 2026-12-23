// Compile the same provisioning flow against in-memory Windows operations.
// All file operations use a unique subdirectory of the build scratch tree.
#define PRI_TEST
#include "Integration.cpp"
#include <cassert>
namespace simulated {
Device endpoint{L"{D86F2590-5A35-41B4-A7EE-CCF56EFC5154}",L"耳机 & 扬声器 \"USB\" <1>"};
bool bound=false,playing=false,accept=true,monitor=true,approved=true;
int installs=0,attaches=0,detaches=0;
Device current(){return endpoint;}
bool key(const wstring& name){return name==render(endpoint.id);}
bool attached(const wstring&){return bound;}
bool backup(const wstring&){return bound;}
bool valid(){return fs::exists(host);}
bool protectedOff(){return valid();}
DWORD running(){return playing?9:0;}
bool loaded(){return playing;}
bool stop(){playing=false;return true;}
int start(){playing=true;return 0;}
bool callbacks(const wstring&){return monitor;}
bool run(const fs::path& path,const char* digest,const wstring& args,bool elevate){
  assert(elevate);
  if(path==root/L"PRI"/setupName){
    assert(digest==setupHash);
    ++installs;
    return approved && createOnly(host,"simulated PRI");
  }
  assert(path==tool && digest==toolHash);
  if(args==L"attach "+endpoint.id){
    ++attaches;
    return bound=accept;
  }
  assert(args==L"detach "+endpoint.id);
  ++detaches;bound=false;return true;
}
#include "Provision.inc"
void test(){
  root=fs::absolute(L".build")/(L"PRI 中文 & test-"+to_wstring(GetCurrentProcessId())+L"-"+to_wstring(GetTickCount64()));
  assert(fs::create_directory(root));
  settings=root/L"Roaming"/L"PRISystemRack.settings";
  marker=root/L"PRI.enabled";
  host=root/L"host";tool=root/L"tool";
  plugin=root/pluginRel;
  fs::create_directories(plugin.parent_path());
  fs::copy_file(fs::path(L".build/vst")/L"HaptiDeck.vst3/Contents/x86_64-win/HaptiDeck.vst3",plugin);
  const auto id=endpoint.id;
  assert(canonical(id)==id && canonical(L"bad")==L"");
  assert(xml(endpoint.name).find("&amp;")!=string::npos);
  assert(enable({},id)==12 && enable(endpoint,L"{3EA2F1A0-48E1-43FC-923D-F8B79A45A5FC}")==12);
  endpoint.disabled=true;
  assert(enable(endpoint,id)==12 && installs==0);
  endpoint.disabled=false;
  assert(createOnly(settings,"<PROPERTIES/>"));
  assert(enable(endpoint,id)==13 && !createOnly(settings,"overwrite") && installs==0);
  fs::remove(settings);
  approved=false;
  assert(enable(endpoint,id)==17 && !fs::exists(settings) && !bound);
  approved=true;accept=false;
  assert(enable(endpoint,id)==19 && !fs::exists(marker) && !fs::exists(settings) && !bound);
  accept=true;monitor=false;
  assert(enable(endpoint,id)==24 && !bound && !playing && !fs::exists(marker) && detaches==1);
  monitor=true;
  assert(enable(endpoint,id)==0 && bound && playing && matching(settings,id,plugin));
  assert(!matching(settings,id,root/L"other") && !matching(settings,L"wrong",plugin));
  bool own=false,generated=false;
  assert(tracked(own,&generated)==id && own && generated);
  assert(enable(endpoint,id)==0 && installs==2 && attaches==3);
  assert(release()==0 && !playing && !bound && !fs::exists(marker) && detaches==2);
  // Existing user-owned attachment and settings must survive uninstall.
  bound=true;
  assert(createOnly(settings,preset(endpoint,plugin)));
  assert(enable(endpoint,id)==0);
  assert(release()==0 && bound && detaches==2 && matching(settings,id,plugin));
  fs::remove(settings);
  auto custom=preset(endpoint,plugin);
  custom.insert(custom.find("</PRISystemRack>"),"<Plugin enabled=\"1\" file=\"other\"/>");
  assert(createOnly(settings,custom) && enable(endpoint,id)==13);
  fs::remove(settings);
  ofstream(plugin,ios::binary|ios::app)<<"tampered";
  assert(enable(endpoint,id)==15);
  puts("PRI: fresh machine, device change, Unicode, consent denied, rollback, repeat, existing rack, tamper checks passed");
}
}
int main(){
  if(FAILED(CoInitializeEx(nullptr,COINIT_APARTMENTTHREADED)))return 1;
  simulated::test();
  CoUninitialize();
}
