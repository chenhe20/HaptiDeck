// Install and recovery flow shared with the simulated machine tests.
int eligible(const Device& d,const wstring& expected){
  if(d.id.empty() || !same(d.id,expected) || !key(render(d.id)) || d.disabled)return 12;
  bool owned=false;
  if(fs::exists(marker) && tracked(owned)!=d.id)return 13;
  if(fs::exists(settings) && !matching(settings,d.id,plugin))return 13;
  if(attached(d.id)!=backup(d.id))return 14;
  if(!fs::exists(host)){
    if(fs::exists(tool) || attached(d.id) || key(LR"(SOFTWARE\Microsoft\Windows\CurrentVersion\Uninstall\{1CC3BBF8-C626-4862-B15A-4FE2A8CFC369}_is1)"))return 14;
  }else if(!valid() || !protectedOff())return 14;
  return 0;
}
int enable(const Device& d,const wstring& expected){
  if(auto error=eligible(d,expected))return error;
  CheckedFile plug(plugin,PLUGIN_SHA256);
  if(!plug)return 15;
  bool existing=fs::exists(settings);
  const bool active=running()!=0;
  if(active && (!existing || !loaded()))return 16;
  if(!fs::exists(host)){
    if(!run(root/L"PRI"/setupName,setupHash,L"/VERYSILENT /NORESTART /LANG=en /SUPPRESSMSGBOXES",true))return 17;
  }
  if(!valid() || !protectedOff())return 14;
  if(current().id!=d.id)return 12;
  if(!existing && !createOnly(settings,preset(d,plugin)))return 18;
  if(!matching(settings,d.id,plugin))return 13;
  const bool bind=!attached(d.id);
  bool hadMarker=fs::exists(marker);
  if(!hadMarker && !createOnly(marker,utf8(d.id)+(bind?" 1":" 0")+(existing?" 0\n":" 1\n"))){
    if(!existing && !running() && matching(settings,d.id,plugin))DeleteFileW(settings.c_str());
    return 18;
  }
  int result=0;
  if(bind && (!run(tool,toolHash,L"attach "+d.id,true) || !attached(d.id) || !backup(d.id)))result=19;
  if(!result)result=start();
  if(!result && (current().id!=d.id || !attached(d.id)))result=12;
  if(!result && !callbacks(d.id))result=24;
  if(!result)return 0;
  // Roll back only the binding created in this attempt. Keep a recovery
  // marker if Windows denies detach so a later uninstall can retry.
  if(!active && !existing && running() && matching(settings,d.id,plugin))stop();
  if(bind && backup(d.id) && (!run(tool,toolHash,L"detach "+d.id,true) || backup(d.id)))return 23;
  if(!hadMarker)DeleteFileW(marker.c_str());
  if(!existing && !running() && matching(settings,d.id,plugin))DeleteFileW(settings.c_str());
  return result;
}
#include "Follow.inc"
// The installer may update an existing rack while another output is selected.
// Validate the old rack before stopping it, and the new target before any change.
int prepare(const Device& d,const wstring& expected){
  auto active=d.id;
  if(fs::exists(marker)){
    if(d.id.empty() || !same(d.id,expected) || !key(render(d.id)) || d.disabled)return 12;
    auto v=bindings();
    if(v.empty() || !matching(settings,v.front().id,plugin))return 13;
    if(!valid() || !protectedOff() || attached(d.id)!=backup(d.id))return 14;
    active=v.front().id;
  }else if(auto error=eligible(d,expected))return error;
  if(running() && (!matching(settings,active,plugin) || !loaded() || !stop()))return 16;
  return 0;
}
int release(){
  bool own=false,generated=false;auto id=tracked(own,&generated);
  if(id.empty())return 0;
  auto devices=bindings();
  if(devices.empty())return 13;
  if(loaded() && (!matching(settings,id,plugin) || !stop()))return 16;
  if(!generated && !running() && matching(settings,id,plugin)){
    for(auto& row:devices)if(row.original && row.id!=id){
      auto original=endpointInfo(row.id);
      if(original.id.empty())original={row.id,row.id};
      auto before=contents(settings);
      if(!replaceExact(settings,before,retarget(before,original)))return 18;
    }
  }
  wstring detach;
  for(auto& device:devices){
    if(!device.owned || !backup(device.id))continue;
    if(!attached(device.id))return 23;
    detach+=L" "+device.id;
  }
  if(!detach.empty()){
    if(!valid() || !run(tool,toolHash,L"detach"+detach,true))return 23;
    for(auto& d:devices)if(d.owned && backup(d.id))return 23;
  }
  // Keep the previous generated settings recoverable. Never move a
  // rack that was already installed or was extended by its user.
  if(generated && !running() && matching(settings,id,plugin)){
    auto saved=settings.native()+L".HaptiDeck-"+to_wstring(GetTickCount64())+L".bak";
    if(!MoveFileW(settings.c_str(),saved.c_str()))return 18;
  }
  DeleteFileW(marker.c_str());
  return 0;
}
