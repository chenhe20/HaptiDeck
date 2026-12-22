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
            if (!get('.scope') || get('[data-do="master"]')) throw Error();
            click('tab1'); click('c2'); click('tab2'); select('c10',3);
            click('settings'); select('language',2); click('master'); click('back');
            for(const i of [1,2,3,4]){
              select('pad',i); click('fine'); click('back');
              if(i===2 || i===4){
                select('c8',6); click('c7');
                if(get('[data-select="c8"]')) throw Error();
                click('c7');
              }
              click('connect'); click('back');
            }
            if(document.body.scrollWidth > innerWidth + 1) throw Error();
            send('passed');
          }catch(e){send('failed')}
        })()
        )JS",
                        nullptr);
  }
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
