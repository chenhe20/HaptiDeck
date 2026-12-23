// The first row is the active device, compatible with the original one-line
// marker. Keep attachment ownership separate from consent to follow a device.
struct Binding {
  wstring id;
  bool owned=false, generated=false, original=false;
};
using Bindings=vector<Binding>;
Bindings bindings(){
  wifstream f(marker);
  Bindings v;
  wstring line;
  unsigned origins=0;
  while(getline(f,line)){
    if(line.empty())continue;
    wistringstream in(line);
    wstring id,extra;int own=0,generated=0,original=0;
    if(!(in>>id>>own>>generated) || canonical(id)!=id || (own&~1) || (generated&~1))return {};
    if(in>>extra){
      if((extra!=L"0" && extra!=L"1") || in>>line)return {};
      original=extra==L"1";
    }else if(v.empty())original=1;
    for(auto& row:v)if(row.id==id)return {};
    origins+=original;
    v.push_back({id,!!own,!!generated,!!original});
  }
  if(origins!=1 || f.bad())return {};
  return v;
}
string rows(const Bindings& v){
  string data;
  for(auto& b:v)data+=utf8(b.id)+(b.owned?" 1":" 0")+(b.generated?" 1":" 0")+(b.original?" 1\n":" 0\n");
  return data;
}
string contents(const fs::path& path){
  ifstream in(path,ios::binary);
  if(!in)return {};
  return {istreambuf_iterator<char>(in),istreambuf_iterator<char>()};
}
bool replaceExact(const fs::path& dest,const string& expected,const string& data){
  if(expected.empty() || data.empty())return false;
  auto tmp=dest.native()+L".hd-"+to_wstring(GetCurrentProcessId())+L"-"+to_wstring(GetTickCount64());
  if(!createOnly(tmp,data))return false;
  if(contents(dest)==expected && ReplaceFileW(dest.c_str(),tmp.c_str(),nullptr,0,nullptr,nullptr))return true;
  DeleteFileW(tmp.c_str());return false;
}
// Only edit the two endpoint values in the dedicated rack. Keep snapshot,
// gains, UI geometry, language, etc. from the original JUCE serialization.
string retarget(string data,const Device& d){
  for(string key:{"endpointGuid","endpointName"}){
    auto field="<VALUE name=\""+key+"\" val=\"";
    auto at=data.find(field);
    if(at==string::npos || data.find(field,at+1)!=string::npos)return {};
    at+=field.size();
    auto end=data.find('"',at);
    if(end==string::npos)return {};
    data.replace(at,end-at,xml(key=="endpointGuid"?d.id:d.name));
  }
  return data;
}
constexpr int NeedsConsent=25;
int follow(const Device& d,const wstring& approved=L""){
  if(d.id.empty() || !key(render(d.id)) || d.disabled || (!approved.empty() && !same(d.id,approved)))return 12;
  if(!fs::exists(marker))return approved.empty()?NeedsConsent:enable(d,approved);
  auto v=bindings();
  if(v.empty())return 13;
  auto old=v.front();
  auto it=find_if(v.begin(),v.end(),[&](auto& b){return b.id==d.id;});
  bool fresh=it==v.end();
  if(fresh && approved.empty())return NeedsConsent;
  if(!matching(settings,old.id,plugin))return 13;
  if(!valid() || !protectedOff() || attached(d.id)!=backup(d.id))return 14;
  CheckedFile plug(plugin,PLUGIN_SHA256);
  if(!plug)return 15;
  bool bind=!attached(d.id);
  if(bind && approved.empty())return NeedsConsent;
  const bool active=running()!=0;
  if(active && !loaded())return 16;
  if(old.id==d.id && !bind){
    if(!active){int e=start();if(e)return e;}
    return callbacks(d.id)?0:24;
  }
  if(current().id!=d.id)return 12;
  const auto previous=contents(marker);
  if(active && !stop())return 16;
  if(!matching(settings,old.id,plugin) || contents(marker)!=previous){
    if(active)start();
    return 13;
  }
  const auto before=contents(settings);
  const auto after=retarget(before,d);
  if(after.empty()){if(active)start();return 13;}
  Binding next=fresh?Binding{d.id,bind,old.generated,false}:*it;
  if(!fresh)v.erase(it);
  if(bind)next.owned=true;
  v.insert(v.begin(),next);
  const auto updated=rows(v);
  // Record possible ownership before requesting an attachment, so an
  // interrupted operation can still be undone by the uninstaller.
  Bindings pending=bindings();
  if(fresh)pending.push_back(next);
  else for(auto& b:pending)if(b.id==d.id)b.owned=next.owned;
  auto staged=rows(pending);
  if(!replaceExact(marker,previous,staged)){if(active)start();return 18;}
  int error=0;
  bool switched=false,committed=false;
  if(current().id!=d.id)error=12;
  else if(bind && (!run(tool,toolHash,L"attach "+d.id,true) || !attached(d.id) || !backup(d.id)))error=19;
  if(!error && current().id!=d.id)error=12;
  if(!error && !(switched=replaceExact(settings,before,after)))error=18;
  if(!error && !matching(settings,d.id,plugin))error=13;
  if(!error && !(committed=replaceExact(marker,staged,updated)))error=18;
  if(!error)error=start();
  if(!error && !callbacks(d.id))error=24;
  if(!error)return 0;
  if(switched){
    if(running() && (!matching(settings,d.id,plugin) || !stop()))return 23;
    auto now=contents(settings);
    if(now!=after && !matching(settings,d.id,plugin))return 23;
    if(!replaceExact(settings,now,before))return 23;
  }
  bool restored=true;
  if(bind && backup(d.id))
    restored=run(tool,toolHash,L"detach "+d.id,true) && !backup(d.id);
  if(!replaceExact(marker,committed?updated:staged,restored?previous:staged))return 23;
  if(active && start())return 23;
  return restored?error:23;
}
