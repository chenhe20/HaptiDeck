#pragma once
#include <WebView2.h>
#include <functional>
#include <shlobj.h>
#include <sstream>
#include <wincrypt.h>

// One embedded document. No HTTP server, user-supplied markup, or browser
// storage.
class PanelHost final
    : public ICoreWebView2CreateCoreWebView2EnvironmentCompletedHandler,
      public ICoreWebView2CreateCoreWebView2ControllerCompletedHandler,
      public ICoreWebView2WebMessageReceivedEventHandler {
  using Env = ICoreWebView2CreateCoreWebView2EnvironmentCompletedHandler;
  using Controller = ICoreWebView2CreateCoreWebView2ControllerCompletedHandler;
  using Message = ICoreWebView2WebMessageReceivedEventHandler;
  ULONG refs = 1;
  HWND parent = nullptr;
  ICoreWebView2Controller *controller = nullptr;
  ICoreWebView2 *view = nullptr;
  EventRegistrationToken token{};
  std::function<void(const std::wstring &)> handler;
  HRESULT fail() {
    if (parent)
      PostMessageW(parent, WM_APP + 2, 0, 0);
    return S_OK;
  }

public:
  ULONG STDMETHODCALLTYPE AddRef() override { return ++refs; }
  ULONG STDMETHODCALLTYPE Release() override {
    ULONG left = --refs;
    if (!left)
      delete this;
    return left;
  }
  HRESULT STDMETHODCALLTYPE QueryInterface(REFIID id, void **out) override {
    if (!out)
      return E_POINTER;
    static const GUID env = {0x4e8a3389,
                             0xc9d8,
                             0x4bd2,
                             {0xb6, 0xb5, 0x12, 0x4f, 0xee, 0x6c, 0xc1, 0x4d}};
    static const GUID ctl = {0x6c4819f3,
                             0xc9b7,
                             0x4260,
                             {0x81, 0x27, 0xc9, 0xf5, 0xbd, 0xe7, 0xf6, 0x8c}};
    static const GUID msg = {0x57213f19,
                             0x00e6,
                             0x49fa,
                             {0x8e, 0x07, 0x89, 0x8e, 0xa0, 0x1e, 0xcb, 0xd2}};
    if (id == IID_IUnknown || id == env)
      *out = static_cast<Env *>(this);
    else if (id == ctl)
      *out = static_cast<Controller *>(this);
    else if (id == msg)
      *out = static_cast<Message *>(this);
    else {
      *out = nullptr;
      return E_NOINTERFACE;
    }
    AddRef();
    return S_OK;
  }
  void start(HWND host, std::function<void(const std::wstring &)> fn) {
    parent = host;
    handler = fn;
    wchar_t path[MAX_PATH] = {};
    if (FAILED(
            SHGetFolderPathW(nullptr, CSIDL_LOCAL_APPDATA, nullptr, 0, path))) {
      fail();
      return;
    }
    std::wstring dir = std::wstring(path) + L"\\HaptiDeck\\Panel";
    if (FAILED(CreateCoreWebView2EnvironmentWithOptions(nullptr, dir.c_str(),
                                                        nullptr, this)))
      fail();
  }
  HRESULT STDMETHODCALLTYPE Invoke(HRESULT hr,
                                   ICoreWebView2Environment *env) override {
    if (parent && (FAILED(hr) || !env ||
                   FAILED(env->CreateCoreWebView2Controller(parent, this))))
      return fail();
    return S_OK;
  }
  HRESULT STDMETHODCALLTYPE Invoke(HRESULT hr,
                                   ICoreWebView2Controller *created) override {
    if (!parent)
      return S_OK;
    if (FAILED(hr) || !created)
      return fail();
    controller = created;
    controller->AddRef();
    if (FAILED(controller->get_CoreWebView2(&view)) || !view)
      return fail();
    ICoreWebView2Settings *opts = nullptr;
    if (SUCCEEDED(view->get_Settings(&opts))) {
      opts->put_AreDefaultContextMenusEnabled(FALSE);
      opts->put_IsZoomControlEnabled(FALSE);
      opts->put_AreDevToolsEnabled(FALSE);
      opts->put_IsStatusBarEnabled(FALSE);
      opts->put_IsWebMessageEnabled(TRUE);
      opts->Release();
    }
    if (FAILED(view->add_WebMessageReceived(this, &token)))
      return fail();
    resize();
    HRSRC res =
        FindResourceW(nullptr, MAKEINTRESOURCEW(2), MAKEINTRESOURCEW(10));
    if (!res)
      return fail();
    auto bytes =
        static_cast<const char *>(LockResource(LoadResource(nullptr, res)));
    int count = SizeofResource(nullptr, res);
    if (!bytes || !count)
      return fail();
    std::wstring html(count, 0);
    int n = MultiByteToWideChar(CP_UTF8, MB_ERR_INVALID_CHARS, bytes, count,
                                html.data(), count);
    if (n <= 0)
      return fail();
    html.resize(n);
    if (FAILED(view->NavigateToString(html.c_str())))
      return fail();
    return S_OK;
  }
  HRESULT STDMETHODCALLTYPE
  Invoke(ICoreWebView2 *,
         ICoreWebView2WebMessageReceivedEventArgs *args) override {
    if (!parent)
      return S_OK;
    LPWSTR source = nullptr, raw = nullptr;
    if (SUCCEEDED(args->get_Source(&source)) && source &&
        wcscmp(source, L"about:blank") == 0 &&
        SUCCEEDED(args->TryGetWebMessageAsString(&raw)) && raw &&
        wcslen(raw) < 1024)
      handler(raw);
    CoTaskMemFree(raw);
    CoTaskMemFree(source);
    return S_OK;
  }
#ifdef HAPTIDECK_QA
  // Exercise the actual embedded resource and native bridge in --ui-smoke.
  void check() {
    view->ExecuteScript(LR"JS(
        (() => {
          const send = message => window.chrome.webview.postMessage(message);
          try {
            const get = query => document.querySelector(query);
            const click = id => get('[data-do="'+id+'"]').click();
            const select = (id,value) => {
              const picker = get('[data-select="'+id+'"]');
              picker.value = value;
              picker.dispatchEvent(new Event('change',{bubbles:true}));
            };
            // A key may have the right textContent but be invisible when
            // desktop highlighting overrides the foreground on a filled cap.
            const checkCaps = (first, names) => names.forEach((name,i) => {
              receive('frame|1,0,1,100,0,0,0,0,'+(1<<(first+i))+',0,0,0,0|Controller');
              const key=get('#trace .key.last');
              if(key.textContent!==name || key.scrollWidth>key.clientWidth+1) throw Error();
              const style=getComputedStyle(key);
              if(style.backgroundColor==='rgba(0, 0, 0, 0)' || style.color===style.backgroundColor) throw Error();
            });
            if (!get('.scope') || get('[data-do="master"]')) throw Error();
            if(get('[data-do="solo"]')) throw Error();
            receive('frame|1,0,1,280,0,0,0,0,0,0,0,0,0|DualSense');
        )JS" LR"JS(
            receive('mix|25|Speakers <img id=unsafe>');
            if(!get('[data-do="enableMix"]')) throw Error();
            click('settings');
            if(get('#unsafe') || !get('[data-do="enableMix"]')) throw Error();
            click('back');
            receive('mix|-1|Speakers');
            if(get('[data-do="enableMix"]')) throw Error();
            receive('mix|24|Speakers');
            if(!get('[data-do="retryMix"]')) throw Error();
            receive('mix|0|Speakers');
            receive('mode|257');
            if(get('[data-do="enableMix"],[data-do="retryMix"]')) throw Error();
            receive('mode|0');
            receive('mix|');
            receive('frame|1,0,1,280,0,0,0,0,2,0,0,0,0,0,0,0,0,0,0,-1,140,0,2,2,2,2|DualSense');
            if(get('#trace').querySelectorAll('.key').length<5)throw Error();
            click('settings');
            if(!get('[data-do="solo"]') || !get('[data-do="file"]') || !get('[data-do="testJoy"]')) throw Error();
            click('back');
            receive('mode|65');
            receive('frame|1,1,1,180,0,0,0,0,2,0,0,0,0,2,0,0,0,0,0|DualSense');
            if(!get('[data-do="endJam"]') || !get('[data-do="connect"]').disabled)throw Error();
            if(!/底鼓|Kick/.test(get('#trace').textContent))throw Error();
            receive('mode|3');
            receive('frame|1,0,1,400,220,220,0,250,14,0,0,0,0|DualSense');
            const traceText=get('#trace').textContent;
            if (!['×','○','△'].every(key=>traceText.includes(key))) throw Error();
            for(const [bit,name] of [[17,'click'],[22,'contact'],[21,'right'],[25,'left'],[23,'up'],[24,'down']]){
              receive('frame|1,0,1,100,0,0,0,0,'+(1<<bit)+',0,0,0,0|DualSense');
              const svg=get('#trace .key.last.touch svg');
              if (!svg || svg.getAttribute("aria-label")!=="Touchpad "+name ||
                  svg.getBoundingClientRect().width<15) throw Error();
            }
            if (get('[data-do="file"]') || get('#trace').scrollWidth>get('#trace').clientWidth+1) throw Error();
            checkCaps(8,['L1','R1','L2','R2']);
            checkCaps(19,['L','R']);
            click('tab1');
            if (!get('[data-do="speaker"]')) throw Error();
            receive('mode|7');
            if (!get('[data-index="speaker"]')) throw Error();
            receive('mode|1');
            click('c2'); click('tab2'); select('c10',3);
            click('settings'); select('language',2); click('master'); click('back');
            for(const i of [1,2,3,4]){
              select('pad',i); click('fine'); click('back');
              checkCaps(0,['Y','B','A','X']);
              checkCaps(8,['L','R','ZL','ZR']);
              if(i===1){
        )JS" LR"JS(
                receive('mode|0');
                const proFrame='frame|1,0,1,280,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,';
                receive(proFrame+'1|Switch 2 Pro');
                if(!get('.issue').textContent.includes('Low controller battery'))throw Error();
                click('settings');
                if(get('#joyStats, .diagnostics'))throw Error();
                click('back');
                receive(proFrame+'0|Switch 2 Pro');
                if(get('.issue').textContent)throw Error();
              }
              if(i===2){
                checkCaps(19,['L','R']);
                checkCaps(26,['SL','SR','SL','SR']);
                receive('mode|0');
                receive('frame|1,0,1,280,0,0,0,0,0,0,0,0,0|Joy-Con 2');
                if(get('[data-do="solo"]') || get('[data-index="11"]')) throw Error();
                click('fine');
                if(!get('[data-index="11"]') || !get('[data-index="12"]')) throw Error();
                click('back');
                receive('link|1,2,0,0,1,0,0');
                click('connect');
                if(!get('.lanes').textContent.includes('R · Connecting') || !get('[data-do="doneLink"]') || get('#joyStats')) throw Error();
                receive('link|3,3,0,0,1,0,0');
                if(get('.lanes').querySelectorAll('.accent').length!==2) throw Error();
                click('doneLink');
                click('connect'); select('guide',1); click('back');
                if(+get('[data-select="pad"]').value!==2) throw Error();
                receive('frame|0,0,0,0,0,0,0,0,0,0,0,0,0|Joy-Con 2');
                receive('link|0,0,0,1,1,0,0');
                click('connect');
                if(!get('[data-do="unpair"]')) throw Error();
                receive('link|2,0,0,1,1,0,0');
                receive('frame|0,0,1,0,0,0,0,0,0,0,0,0,0|Joy-Con 2');
                if(!get('[data-do="start"]') || !get('[data-do="unpair"]')) throw Error();
                click('back'); click('settings');
                receive('link|3,3,0,0,1,0,0');
                receive('frame|1,0,1,280,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,-1,140,0|Joy-Con 2');
                click('back');
                receive('mode|65');
                receive('frame|1,1,1,280,0,0,0,0,4,0,0,0,0,0,0,0,0,0,0,-1,140,0,4,4,4,4|Joy-Con 2');
                if([...get('#trace').querySelectorAll('.key')].filter(el=>el.textContent==='A').length<5) throw Error();
                for (const [bit,name] of [[26,"SL"],[27,"SR"],[28,"SL"],[29,"SR"],[14,"L3"],[15,"R3"]]){
                  receive('frame|1,1,1,280,0,0,0,0,'+(1<<bit)+',0,0,0,0|Joy-Con 2');
                  if(!get('#trace .key.last').textContent.includes(name)) throw Error();
                }
                receive('mode|0');
              }
              if(i===2 || i===4){
                receive('frame|1,0,1,280,0,0,0,0,0,0,0,0,0,0,0,0,0,0,77,-1,140|Joy-Con');
                if(!get('#trace').textContent.includes("Width 77%") || get('[data-index="12"]')) throw Error();
                receive('frame|1,0,1,280,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,95,140|Joy-Con');
                if(!get('#trace').textContent.includes("Snap")) throw Error();
                select('c8',6); click('c7');
                if(get('[data-select="c8"]')) throw Error();
                click('c7');
              }
              click('connect');
              if(i===3){
                receive('link|0,0,0,0,0,0,0,1,1,1,0');
                if(!get('[data-do="pairClassic"]') || get('[data-do="openBluetooth"]')) throw Error();
                receive('link|0,0,0,0,0,0,0,1,1,3,768');
                if(!get('[data-do="repairPro"]') || get('[data-do="repairL"]')) throw Error();
                receive('link|0,0,0,0,0,0,0,1,1,1,256');
                if(!get('[data-do="cancelPair"]') || !get('.lanes').textContent.includes("Searching")) throw Error();
                receive('frame|1,0,1,280,0,0,0,0,0,0,0,0,0|Switch Pro');
                receive('link|4,0,0,0,0,0,0,1,1,4,0');
                if(!get('[data-do="doneLink"]') || get('[data-do="pairClassic"]')) throw Error();
              }
              if(i===4){
                receive('link|0,0,0,0,0,0,0,1,1,1,17');
                if(!get('[data-do="cancelPair"]') || get('.lanes').textContent.split("Searching").length!==3) throw Error();
                receive('link|1,0,0,0,0,0,0,4,1,0,0');
                if(!get('[data-do="pairClassic"]') || get('[data-do="openBluetooth"]') || !get('.lanes').textContent.includes("R · Not paired"))throw Error();
                receive('link|1,0,0,0,0,0,0,4,1,0,16');
                if(!get('[data-do="cancelPair"]'))throw Error();
                receive('link|1,0,0,0,0,0,0,4,2,0');
                if(!get('.lanes').textContent.includes("R · No input") || !get('[data-do="pairClassic"]'))throw Error();
                if(!get('[data-do="repairR"]') || get('[data-do="repairL"]')) throw Error();
                receive('link|1,0,0,0,0,0,0,4,3,0');
                if(!get('.lanes').textContent.includes("R · Asleep") || !get('[data-do="repairR"]'))throw Error();
                receive('link|1,0,0,0,0,0,0,4,3,1,144');
                if(!get('.lanes').textContent.includes("R · Pair again") || get('[data-do="repairL"]'))throw Error();
                receive('link|3,0,0,0,0,0,0,4,4,0');
                if(get('.lanes').querySelectorAll('.accent').length!==2 || !get('[data-do="doneLink"]'))throw Error();
              }
              click('back');
            }
        )JS" LR"JS(
            if(document.body.scrollWidth > innerWidth + 1) throw Error();
            send('passed');
          }catch(e){send('failed')}
        })()
        )JS",
                        nullptr);
  }
#endif
  void resize() {
    if (controller && parent) {
      RECT bounds;
      GetClientRect(parent, &bounds);
      controller->put_Bounds(bounds);
      controller->put_IsVisible(!IsIconic(parent));
    }
  }
  void sendArt(int id) {
    HRSRC res = FindResourceW(nullptr, MAKEINTRESOURCEW(10 + id), MAKEINTRESOURCEW(10));
    if (!res) return;
    auto src = static_cast<const BYTE *>(LockResource(LoadResource(nullptr,res)));
    DWORD n = SizeofResource(nullptr,res), length = 0;
    constexpr DWORD flags = CRYPT_STRING_BASE64 | CRYPT_STRING_NOCRLF;
    if (!src || !CryptBinaryToStringW(src,n,flags,nullptr,&length)) return;
    std::wstring image(length,0);
    if (CryptBinaryToStringW(src,n,flags,image.data(),&length)) {
      image.resize(length);
      send(L"art|" + std::to_wstring(id) + L"|" + image);
    }
  }
  void send(const std::wstring &text) {
    if (view)
      view->PostWebMessageAsString(text.c_str());
  }
  void close() {
    parent = nullptr;
    handler = {};
    if (view) {
      view->remove_WebMessageReceived(token);
      view->Release();
      view = nullptr;
    }
    if (controller) {
      controller->Close();
      controller->Release();
      controller = nullptr;
    }
    Release();
  }
};
