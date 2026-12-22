#define _WIN32_WINNT 0x0A00
#define WINVER 0x0A00
#define NTDDI_VERSION 0x0A000003
#define NOMINMAX
#define WIN32_LEAN_AND_MEAN
#include "../portable/Player.hpp"
#include "Loopback.hpp"
#include "Panel.hpp"
#include "Switch2.hpp"
#include <SDL3/SDL.h>
#include <commdlg.h>
#include <memory>
#include <shellapi.h>
#include <string>
#include <windowsx.h>
using namespace undertone;

struct Controller {
  SDL_Gamepad *pad = nullptr;
  SDL_Gamepad *peer = nullptr;
  static int kind(SDL_Gamepad *p) {
    if (!p || SDL_GetGamepadVendor(p) != 0x057e)
      return 0;
    int product = SDL_GetGamepadProduct(p);
    return product == 0x2006 || product == 0x2007 || product == 0x2009 ? product
                                                                       : 0;
  }
  bool single() const { return kind(pad) == 0x2006 || kind(pad) == 0x2007; }
  std::wstring label() const {
    if (peer)
      return L"Joy-Con L + R";
    if (kind(pad) == 0x2006)
      return L"Joy-Con L";
    if (kind(pad) == 0x2007)
      return L"Joy-Con R";
    if (kind(pad) == 0x2009)
      return L"Switch Pro";
    return name;
  }
  bool hd(SDL_Gamepad *p, Pulse pulse) {
    bool mono = single() && !peer;
    auto bytes = pulse.nintendo(mono);
    // SDL HIDAPI pads the common packet and owns each device's sequence
    // counter.
    if (SDL_SendGamepadEffect(p, bytes.data(), int(bytes.size())))
      return true;
    int l = pulse.low, r = pulse.high;
    if (single())
      l = r = mono ? std::max(l, r) : kind(p) == 0x2006 ? l : r;
    return SDL_RumbleGamepad(p, l * 257, r * 257, 75);
  }
  Controls c;
  Wrist wrists[3];
  bool finger = false, failed = false;
  float lastX = 0;
  ULONGLONG retry = 0;
  std::wstring name;
  void send(Pulse p, bool light, bool triggers, bool release = false) {
    if (!pad)
      return;
    if (kind(pad)) {
      Pulse next = release ? Pulse{} : p;
      failed = !hd(pad, next);
      if (peer && !hd(peer, next))
        failed = true;
      return;
    }
    if (SDL_GetGamepadType(pad) == SDL_GAMEPAD_TYPE_PS5 &&
        SDL_GetGamepadVendor(pad) == 0x054c) {
      auto bytes = p.effects(light, triggers, release);
      if (SDL_SendGamepadEffect(pad, bytes.data(), int(bytes.size()))) {
        failed = false;
        return;
      }
    }
    failed = !SDL_RumbleGamepad(pad, release ? 0 : p.low * 257,
                                release ? 0 : p.high * 257, 70);
    if (SDL_GetBooleanProperty(SDL_GetGamepadProperties(pad),
                               SDL_PROP_GAMEPAD_CAP_RGB_LED_BOOLEAN, false))
      SDL_SetGamepadLED(pad, light && !release ? p.r : 0,
                        light && !release ? p.g : 0,
                        light && !release ? p.b : 0);
  }
  void close() {
    if (pad) {
      send({}, false, false, true);
      SDL_CloseGamepad(pad);
    }
    if (peer) {
      SDL_CloseGamepad(peer);
      peer = nullptr;
    }
    pad = nullptr;
    retry = 0;
    finger = failed = false;
    c = {};
    for (auto &w : wrists)
      w = {};
  }
  ~Controller() { close(); }
  int selected = 0;
  float sensitivity = 1;
  void poll() {
    SDL_Event e;
    const int mapping[] = {1, 2, 0, 3, 12, 16, 13, 14, 15, 8, 9,
                           4, 6, 7, 5, 18, -1, -1, -1, -1, 17};
    while (SDL_PollEvent(&e)) {
      if (e.type == SDL_EVENT_GAMEPAD_ADDED)
        retry = 0;
      if (pad && e.type == SDL_EVENT_GAMEPAD_BUTTON_DOWN &&
          (e.gbutton.which == SDL_GetGamepadID(pad) ||
           (peer && e.gbutton.which == SDL_GetGamepadID(peer))) &&
          e.gbutton.button < std::size(mapping) &&
          mapping[e.gbutton.button] >= 0)
        c.taps |= 1u << mapping[e.gbutton.button];
    }
    if (peer && !SDL_GamepadConnected(peer)) {
      SDL_CloseGamepad(peer);
      peer = nullptr;
      retry = 0;
    }
    if (pad && !SDL_GamepadConnected(pad))
      close();
    if (!pad && GetTickCount64() >= retry) {
      retry = GetTickCount64() + 900;
      int n = 0;
      auto ids = SDL_GetGamepads(&n);
      for (int i = 0; i < n && !pad; i++) {
        const int pid = SDL_GetGamepadVendorForID(ids[i]) == 0x057e
                            ? SDL_GetGamepadProductForID(ids[i])
                            : 0;
        bool matches = selected == 4   ? pid == 0x2006 || pid == 0x2007
                       : selected == 3 ? pid == 0x2009
                                       : !pid;
        if (matches)
          pad = SDL_OpenGamepad(ids[i]);
      }
      SDL_free(ids);
      if (pad)
        retry = 0;
      if (pad) {
        wchar_t title[256] = {};
        auto text = SDL_GetGamepadName(pad);
        if (text)
          MultiByteToWideChar(CP_UTF8, 0, text, -1, title, 256);
        name = *title ? title : L"游戏手柄";
      }
    }
    if (!pad)
      return;
    if (single() && !peer && GetTickCount64() >= retry) {
      retry = GetTickCount64() + 800;
      int count = 0;
      auto ids = SDL_GetGamepads(&count);
      for (int i = 0; i < count && !peer; i++) {
        if (SDL_GetGamepadVendorForID(ids[i]) == 0x057e &&
            SDL_GetGamepadProductForID(ids[i]) ==
                (kind(pad) == 0x2006 ? 0x2007 : 0x2006))
          peer = SDL_OpenGamepad(ids[i]);
      }
      SDL_free(ids);
    }
    auto motion = [&](SDL_Gamepad *device) {
      if (!device || !SDL_GamepadHasSensor(device, SDL_SENSOR_GYRO))
        return;
      if (!SDL_GamepadSensorEnabled(device, SDL_SENSOR_GYRO)) {
        SDL_SetGamepadSensorEnabled(device, SDL_SENSOR_GYRO, true);
        SDL_SetGamepadSensorEnabled(device, SDL_SENSOR_ACCEL, true);
      }
      float v[3], a[3];
      if (!SDL_GetGamepadSensorData(device, SDL_SENSOR_GYRO, v, 3))
        return;
      auto norm = [](float *x) {
        return std::sqrt(x[0] * x[0] + x[1] * x[1] + x[2] * x[2]);
      };
      const bool accel = SDL_GetGamepadSensorData(device, SDL_SENSOR_ACCEL, a, 3);
      float g = accel ? norm(a) / 9.80665f : 1;
      int lane = kind(device) == 0x2006   ? Left
                 : kind(device) == 0x2007 ? Right
                                          : Pro;
      if (accel && lane != Pro && g > .67f && g < 1.36f) {
        float &angle = lane == Left ? c.rollL : c.rollR;
        angle = std::atan2(lane == Left ? a[0] : -a[0], a[1]);
      }
      float power = wrists[lane].read(norm(v) * 57.29578f * sensitivity, g,
                                      GetTickCount64() * .001);
      if (lane != Right)
        c.hitL = std::max(c.hitL, power);
      if (lane != Left && kind(device))
        c.hitR = std::max(c.hitR, power);
    };
    c.rollL = c.rollR = -10;
    motion(pad);
    motion(peer);
    c.held = 0;
    for (unsigned i = 0; i < std::size(mapping); i++)
      if (mapping[i] >= 0 &&
          (SDL_GetGamepadButton(pad, SDL_GamepadButton(i)) ||
           (peer && SDL_GetGamepadButton(peer, SDL_GamepadButton(i)))))
        c.held |= 1u << mapping[i];
    auto axis = [&](int i) {
      auto source = pad;
      if (peer) {
        const bool left = i < 2 || i == 4;
        if (left != (kind(pad) == 0x2006))
          source = peer;
      }
      float x = SDL_GetGamepadAxis(source, SDL_GamepadAxis(i)) / 32768.f;
      return std::copysign(std::max(0.f, (std::abs(x) - .11f) / .89f), x);
    };
    c.lx = axis(0);
    c.ly = -axis(1);
    c.rx = axis(2);
    c.ry = -axis(3);
    c.lt = axis(4);
    c.rt = axis(5);
    bool down = false;
    float x = 0, y = 0, p = 0;
    if (SDL_GetNumGamepadTouchpads(pad) > 0)
      SDL_GetGamepadTouchpadFinger(pad, 0, 0, &down, &x, &y, &p);
    c.drag = down && finger ? std::clamp((x - lastX) * 17, -1.f, 1.f) : 0;
    finger = down;
    lastX = x;
  }
};
struct Track {
  SDL_AudioStream *stream = nullptr;
  Uint8 *pcm = nullptr;
  int size = 0, cursor = 0;
  void close() {
    if (stream)
      SDL_DestroyAudioStream(stream);
    SDL_free(pcm);
    stream = nullptr;
    pcm = nullptr;
    cursor = 0;
  }
  ~Track() { close(); }
  bool open(const wchar_t *path) {
    close();
    char file[4096];
    if (!WideCharToMultiByte(CP_UTF8, 0, path, -1, file, sizeof(file), nullptr,
                             nullptr))
      return false;
    auto handle = SDL_IOFromFile(file, "rb");
    if (!handle)
      return false;
    if (SDL_GetIOSize(handle) > 96 * 1024 * 1024) {
      SDL_CloseIO(handle);
      return false;
    }
    SDL_AudioSpec in{}, out{SDL_AUDIO_F32, 2, 48000};
    Uint8 *src = nullptr;
    Uint32 n = 0;
    if (!SDL_LoadWAV_IO(handle, true, &in, &src, &n))
      return false;
    bool ok = in.freq >= 8000 && in.channels &&
              SDL_ConvertAudioSamples(&in, src, n, &out, &pcm, &size);
    SDL_free(src);
    if (!ok || size < 8 ||
        !(stream = SDL_OpenAudioDeviceStream(SDL_AUDIO_DEVICE_DEFAULT_PLAYBACK,
                                             &out, nullptr, nullptr)) ||
        !SDL_ResumeAudioStreamDevice(stream)) {
      close();
      return false;
    }
    return true;
  }
  bool next(std::vector<float> &out) {
    int queued = SDL_GetAudioStreamQueued(stream);
    if (queued < 0)
      return false;
    int n = std::min(1920, 1440 - queued / 8);
    out.clear();
    if (n <= 0)
      return true;
    out.resize(2 * n);
    for (auto &f : out) {
      f = reinterpret_cast<float *>(pcm)[cursor];
      cursor = (cursor + 1) % (size / 4);
    }
    return true;
  }
};
struct App {
  HWND window = nullptr;
  NOTIFYICONDATAW tray{};
  UINT restore = RegisterWindowMessageW(L"TaskbarCreated");
  Loopback capture;
  Track track;
  Controller game;
  SwitchRadio ble;
  void send(Pulse p = {}, bool release = true) {
    if (ble.radio)
      ble.send(p);
    else
      game.send(p, lights, triggers, release);
  }
  PanelHost *panel = nullptr;
  Profile profile;
  std::wstring config;
  bool uiSmoke = false, checking = false;
  bool ready = false, english = false;
  int language = 0, height = 348;
  uint32_t keys = 0, held = 0;
  void setLanguage(int i) {
    language = i;
    english = i == 2 ||
              (!i && PRIMARYLANGID(GetUserDefaultUILanguage()) != LANG_CHINESE);
  }
  void select(int pad) {
    send();
    game.close();
    ble.stop();
    profile.pad = game.selected = pad;
    if (!uiSmoke && (pad == 1 || pad == 2))
      ble.start(pad == 1);
    keys = held = 0;
  }
  void configure(const std::wstring &text, bool persist) {
    std::wistringstream stream(text);
    std::array<int, 3 + 5 * Profile::Count> values{};
    for (size_t i = 0; i < values.size(); i++) {
      if (i && stream.get() != L',')
        return;
      if (!(stream >> values[i]) || values[i] < 0 || values[i] > 300)
        return;
    }
    if (values[0] > 4 || values[1] > 2 || values[2] > 1 ||
        stream.peek() != WEOF)
      return;
    if (values[0] != profile.pad)
      select(values[0]);
    profile.read(values[0], values.data() + 3 + values[0] * Profile::Count);
    level = profile.amount(Profile::Strength);
    lights = profile.v[Profile::Lights];
    triggers = profile.v[Profile::Triggers];
    game.sensitivity = profile.sensitivity();
    setLanguage(values[1]);
    if (persist && text != config)
      RegSetKeyValueW(HKEY_CURRENT_USER, L"Software\\HaptiDeck", L"Panel",
                      REG_SZ, text.c_str(),
                      DWORD((text.size() + 1) * sizeof(wchar_t)));
    config = text;
  }
  void fit() {
    UINT dpi = GetDpiForWindow(window);
    RECT r{0, 0, MulDiv(348, dpi, 96), MulDiv(height, dpi, 96)};
    AdjustWindowRectExForDpi(&r, GetWindowLongW(window, GWL_STYLE), false, 0,
                             dpi);
    MONITORINFO m{};
    m.cbSize = sizeof(m);
    GetMonitorInfoW(MonitorFromWindow(window, MONITOR_DEFAULTTONEAREST), &m);
    RECT old;
    GetWindowRect(window, &old);
    int w = r.right - r.left,
        h = std::min(r.bottom - r.top, m.rcWork.bottom - m.rcWork.top);
    SetWindowPos(
        window, nullptr,
        std::max(m.rcWork.left, std::min(old.left, m.rcWork.right - w)),
        std::max(m.rcWork.top, std::min(old.top, m.rcWork.bottom - h)), w, h,
        SWP_NOZORDER | SWP_NOACTIVATE);
    panel->resize();
  }
  void command(const std::wstring &s) {
    if (s.size()==5 && s.rfind(L"art ",0)==0 && s[4]>=L'0' && s[4]<=L'4') {
      panel->sendArt(s[4]-L'0');
    } else if (s == L"ready") {
      ready = true;
      panel->send(L"init|" + config + (on ? L"|1" : L"|0"));
    } else if (s.rfind(L"cfg ", 0) == 0) {
      configure(s.substr(4), !uiSmoke);
      if (uiSmoke && !checking) {
        checking = true;
        panel->check();
      }
    } else if (uiSmoke && (s == L"passed" || s == L"failed")) {
      bool pass = s == L"passed" && !on && english && profile.pad == 4 &&
                  profile.v[8] == 6 && profile.v[7];
      PostQuitMessage(pass ? 0 : 21);
    } else if (s.rfind(L"height ", 0) == 0) {
      height = std::clamp(_wtoi(s.c_str() + 7), 165, 650);
      fit();
    } else if (s == L"quit")
      PostMessageW(window, WM_APP + 3, 0, 0);
    else if (s == L"hide")
      PostMessageW(window, WM_CLOSE, 0, 0);
    else if (s == L"stop") {
      if (on)
        toggle();
    } else if (s == L"start") {
      if (!on)
        toggle();
      if ((profile.pad == 1 || profile.pad == 2) &&
          (!ble.radio || hd_mask(ble.radio) <= 0))
        select(profile.pad);
    } else if (s == L"system") {
      track.close();
      reset();
      if (!on)
        toggle();
    } else if (s == L"file")
      PostMessageW(window, WM_APP + 4, 0, 0);
    else if (s == L"beat") {
      reset();
      wchar_t exe[MAX_PATH]{};
      GetModuleFileNameW(nullptr, exe, MAX_PATH);
      std::wstring path = exe;
      path.resize(path.find_last_of(L"/\\") + 1);
      on = true;
      if (!track.open((path + L"Beat.wav").c_str()))
        panel->send(L"notice|Beat.wav unavailable");
    } else if (s == L"bluetooth")
      ShellExecuteW(window, L"open", L"ms-settings:bluetooth", nullptr, nullptr,
                    SW_SHOWNORMAL);
  }
  void updatePanel() {
    if (!ready)
      return;
    bool connected = ble.radio ? hd_mask(ble.radio) > 0 : game.pad != nullptr;
    std::wstring label = ble.radio   ? ble.label()
                         : connected ? game.failed
                                           ? (english ? L"Rumble unavailable"
                                                      : L"手柄震动不可用")
                                           : game.label()
                         : english   ? L"Waiting for controller"
                                     : L"等待手柄连接";
    if ((profile.pad == 1 || profile.pad == 2) && !ble.radio)
      label = english ? L"Bluetooth unavailable" : L"蓝牙不可用";
    if (!rate && on)
      label = english ? L"Waiting for audio" : L"等待音频设备";
    if (english && ble.radio && !connected)
      label = hd_mask(ble.radio) < 0 ? L"Bluetooth unavailable"
                                     : L"Hold SYNC to pair";
    auto &c = game.c;
    std::wostringstream msg;
    msg << L"frame|" << on << L"," << (track.stream != nullptr) << L","
        << connected;
    for (float v :
         {pulse.wave, pulse.left, pulse.right, pulse.phase, pulse.wet})
      msg << L"," << int(v * 1000);
    msg << L"," << keys;
    for (float v : {c.lx, c.ly, c.rx, c.ry})
      msg << L"," << int(v * 1000);
    panel->send(msg.str() + L"|" + (on ? label : L""));
    keys = 0;
  }
  std::unique_ptr<Player> engine;
  std::vector<float> in, out;
  Pulse pulse;
  int rate = 0;
  float level = .54f;
  bool on = true, lights = true, triggers = true;
  ULONGLONG last = 0, probe = 0, redraw = 0;
  std::array<float, 104> history{};
  void reset() {
    capture.stop();
    engine.reset();
    rate = 0;
    probe = 0;
    pulse = {};
    history.fill(0);
    send();
  }
  void toggle() {
    on = !on;
    if (track.stream)
      SDL_PauseAudioStreamDevice(track.stream);
    reset();
    if (on && track.stream)
      SDL_ResumeAudioStreamDevice(track.stream);
    InvalidateRect(window, nullptr, FALSE);
  }
  void file() {
    if (track.stream) {
      track.close();
      reset();
      return;
    }
    wchar_t path[1024] = {};
    OPENFILENAMEW dlg{};
    dlg.lStructSize = sizeof(dlg);
    dlg.hwndOwner = window;
    dlg.lpstrFile = path;
    dlg.nMaxFile = 1024;
    dlg.lpstrFilter = L"WAV\0*.wav\0";
    dlg.Flags = OFN_FILEMUSTEXIST | OFN_NOCHANGEDIR;
    if (GetOpenFileNameW(&dlg)) {
      reset();
      on = true;
      if (!track.open(path))
        MessageBoxW(window, english ? L"Choose a PCM WAV up to 96 MB." : L"请使用 96 MB 内的 PCM WAV 文件。", english ? L"Playback failed" : L"无法播放",
                    MB_OK);
    }
  }
  void tick() {
    auto now = GetTickCount64();
    if (ble.radio) {
      SDL_PumpEvents();
      SDL_FlushEvents(SDL_EVENT_FIRST, SDL_EVENT_LAST);
    } else
      game.poll();
    if (!on) {
      game.c.taps = 0;
      game.c.hitL = game.c.hitR = 0;
      return;
    }
    in.clear();
    if (track.stream) {
      if (!track.next(in)) {
        track.close();
        reset();
        return;
      }
    } else {
      if (now >= probe) {
        probe = now + 1000;
        if (!capture.ensure()) {
          reset();
          probe = now + 1300;
        }
      }
      if (capture.rate && !capture.read(in)) {
        reset();
        return;
      }
    }
    int hz = track.stream ? 48000 : capture.rate;
    // A delayed WM_TIMER may drain several packets. Keep the newest 20 ms for
    // live output.
    if (!track.stream && hz && in.size() > size_t(hz / 25))
      in.erase(in.begin(), in.end() - (hz / 50) * 2);
    if (hz && rate != hz) {
      engine = std::make_unique<Player>(hz);
      rate = hz;
    }
    if (!engine)
      return;
    if (in.empty()) {
      if (now - last < 45)
        return;
      if (track.stream) {
        send();
        return;
      }
      in.resize((rate / 50) * 2, 0.f);
    }
    last = now;
    if (ble.radio)
      game.c = ble.poll(now * .001);
    engine->profile = profile;
    uint32_t pressed = game.c.held | (game.c.lt > .25f ? 1024u : 0u) |
                       (game.c.rt > .25f ? 2048u : 0u);
    keys |= game.c.events() | (pressed & ~held);
    held = pressed;
    out.resize(in.size());
    for (int i = 0, n = int(in.size()) / 2; i < n;) {
      int len = std::min(n - i, rate / 50);
      pulse = engine->tick(in.data() + i * 2,
                           track.stream ? out.data() + i * 2 : nullptr, len,
                           level, game.c);
      game.c.taps = 0;
      game.c.hitL = game.c.hitR = 0;
      i += len;
    }
    if (track.stream && !SDL_PutAudioStreamData(track.stream, out.data(),
                                                int(out.size() * 4))) {
      track.close();
      reset();
      return;
    }
    send(pulse, false);
    std::rotate(history.begin(), history.begin() + 1, history.end());
    history.back() = pulse.wave;
  }
  void show() {
    ShowWindow(window, SW_RESTORE);
    SetForegroundWindow(window);
  }
  LRESULT event(UINT msg, WPARAM w, LPARAM l) {
    if (msg == restore) {
      Shell_NotifyIconW(NIM_ADD, &tray);
      return 0;
    }
    switch (msg) {
    case WM_TIMER:
      if (uiSmoke) {
        PostQuitMessage(22);
        return 0;
      }
      tick();
      if (IsWindowVisible(window) && GetTickCount64() - redraw >= 32) {
        updatePanel();
        redraw = GetTickCount64();
      }
      return 0;
    case WM_SIZE:
      if (panel)
        panel->resize();
      return 0;
    case WM_DPICHANGED:
      if (panel)
        fit();
      return 0;
    case WM_APP + 2:
      if (uiSmoke) {
        PostQuitMessage(23);
        return 0;
      }
      MessageBoxW(
          window,
          english
              ? L"Install Microsoft Edge WebView2 Runtime and reopen HaptiDeck."
              : L"请安装 Microsoft Edge WebView2 Runtime 后重新打开 "
                L"HaptiDeck。",
          L"HaptiDeck", MB_ICONERROR);
      ShellExecuteW(window, L"open",
                    L"https://developer.microsoft.com/microsoft-edge/webview2/",
                    nullptr, nullptr, SW_SHOWNORMAL);
      DestroyWindow(window);
      return 0;
    case WM_APP + 3:
      DestroyWindow(window);
      return 0;
    case WM_APP + 4:
      if (track.stream) {
        track.close();
        reset();
      }
      file();
      return 0;
    case WM_APP + 1:
      if (l == WM_LBUTTONUP)
        show();
      if (l == WM_RBUTTONUP) {
        HMENU menu = CreatePopupMenu(), langs = CreatePopupMenu();
        AppendMenuW(menu, 0, 1,
                    english
                        ? (on ? L"Pause All Effects" : L"Enable All Effects")
                        : (on ? L"暂停所有效果" : L"开启所有效果"));
        AppendMenuW(menu, MF_SEPARATOR, 0, nullptr);
        AppendMenuW(menu, 0, 3, english ? L"Connect Controller" : L"连接手柄");
        AppendMenuW(menu, 0, 4, english ? L"Settings" : L"设置");
        for (int i = 0; i < 3; i++)
          AppendMenuW(langs, language == i ? MF_CHECKED : 0, 10 + i,
                      i == 0   ? (english ? L"System Default" : L"跟随系统")
                      : i == 1 ? L"简体中文"
                               : L"English");
        AppendMenuW(menu, MF_POPUP, reinterpret_cast<UINT_PTR>(langs),
                    english ? L"Language" : L"语言");
        AppendMenuW(menu, MF_SEPARATOR, 0, nullptr);
        AppendMenuW(menu, 0, 2,
                    english ? L"Quit HaptiDeck" : L"退出 HaptiDeck");
        POINT p;
        GetCursorPos(&p);
        SetForegroundWindow(window);
        int cmd =
            TrackPopupMenu(menu, TPM_RETURNCMD, p.x, p.y, 0, window, nullptr);
        DestroyMenu(menu);
        if (cmd == 1)
          toggle();
        if (cmd == 2)
          DestroyWindow(window);
        if ((cmd == 3 || cmd == 4) && panel) {
          show();
          panel->send(cmd == 3 ? L"page|connect" : L"page|settings");
        }
        if (cmd >= 10 && cmd <= 12 && panel)
          panel->send(L"lang|" + std::to_wstring(cmd - 10));
      }
      return 0;
    case WM_CLOSE:
      if (tray.hWnd)
        ShowWindow(window, SW_HIDE);
      else
        DestroyWindow(window);
      return 0;
    case WM_DESTROY:
      if (panel) {
        panel->close();
        panel = nullptr;
      }
      Shell_NotifyIconW(NIM_DELETE, &tray);
      PostQuitMessage(0);
      return 0;
    default:
      return DefWindowProcW(window, msg, w, l);
    }
  }
  int run(HINSTANCE instance, bool smoke, bool checkUI) {
    uiSmoke = checkUI;
    WNDCLASSW cls{};
    cls.hInstance = instance;
    cls.lpszClassName = L"HaptiDeck";
    cls.hCursor = LoadCursor(nullptr, IDC_ARROW);
    cls.hIcon = LoadIconW(instance, MAKEINTRESOURCEW(1));
    cls.lpfnWndProc = [](HWND window, UINT msg, WPARAM w, LPARAM l) -> LRESULT {
      if (msg == WM_NCCREATE) {
        auto self = (App *)reinterpret_cast<CREATESTRUCTW *>(l)->lpCreateParams;
        self->window = window;
        SetWindowLongPtrW(window, GWLP_USERDATA, (LONG_PTR)self);
      }
      auto self = (App *)GetWindowLongPtrW(window, GWLP_USERDATA);
      return self ? self->event(msg, w, l) : DefWindowProcW(window, msg, w, l);
    };
    if (!RegisterClassW(&cls))
      return 2;
    DWORD style = WS_CAPTION | WS_SYSMENU | WS_MINIMIZEBOX;
    RECT rc{0, 0, 348, 348};
    AdjustWindowRect(&rc, style, FALSE);
    if (!CreateWindowW(cls.lpszClassName, L"HaptiDeck", style, CW_USEDEFAULT,
                       CW_USEDEFAULT, rc.right - rc.left, rc.bottom - rc.top,
                       nullptr, nullptr, instance, this))
      return 3;
    if (smoke) {
      struct Feedback {
        int motors = 0, colors = 0;
        bool silent = false;
      } feedback;
      SDL_VirtualJoystickDesc pad;
      SDL_INIT_INTERFACE(&pad);
      pad.type = SDL_JOYSTICK_TYPE_GAMEPAD;
      pad.nbuttons = 15;
      pad.naxes = 6;
      pad.name = "HaptiDeck Virtual Gamepad";
      pad.userdata = &feedback;
      pad.Rumble = [](void *user, Uint16 l, Uint16 r) {
        auto &f = *static_cast<Feedback *>(user);
        f.silent = !(l || r);
        if (!f.silent)
          f.motors++;
        return true;
      };
      pad.SetLED = [](void *user, Uint8 r, Uint8 g, Uint8 b) {
        if (r || g || b)
          static_cast<Feedback *>(user)->colors++;
        return true;
      };
      SDL_JoystickID id = SDL_AttachVirtualJoystick(&pad);
      auto stick = SDL_OpenJoystick(id);
      if (!stick)
        return 6;
      if (!track.open(L"Beat.wav"))
        return 4;
      bool input = false;
      for (int i = 0; i < 85; i++) {
        if (i == 25 || i == 48)
          SDL_SetJoystickVirtualButton(stick, SDL_GAMEPAD_BUTTON_WEST, i == 25);
        tick();
        if (i > 25 && i < 48 && pulse.wet > .1f)
          input = true;
        Sleep(15);
      }
      bool ok = engine && track.stream &&
                *std::max_element(history.begin(), history.end()) > .001f;
      toggle();
      game.close();
      SDL_CloseJoystick(stick);
      SDL_DetachVirtualJoystick(id);
      DestroyWindow(window);
      if (!ok)
        return 5;
      if (!input)
        return 7;
      if (!feedback.motors || !feedback.silent)
        return 8;
      if (!feedback.colors)
        return 9;
      struct Record {
        std::array<Uint8, 10> bytes{};
      } l, r;
      pad.vendor_id = 0x057e;
      pad.product_id = 0x2006;
      pad.name = "Virtual Joy-Con L";
      pad.Rumble = nullptr;
      pad.SetLED = nullptr;
      pad.SendEffect = [](void *u, const void *bytes, int n) {
        if (n != 10)
          return false;
        memcpy(static_cast<Record *>(u)->bytes.data(), bytes, 10);
        return true;
      };
      pad.userdata = &l;
      auto lid = SDL_AttachVirtualJoystick(&pad);
      game.selected = 4;
      game.poll();
      Pulse test;
      test.left = .45f;
      test.right = .08f;
      game.send(test, false, false);
      if (!lid || !game.single() || l.bytes != test.nintendo(true))
        return 10;
      pad.name = "Virtual Joy-Con R";
      pad.product_id = 0x2007;
      pad.userdata = &r;
      auto rid = SDL_AttachVirtualJoystick(&pad);
      game.retry = 0;
      game.poll();
      game.send(test, false, false);
      if (!rid || !game.peer || r.bytes != test.nintendo() ||
          l.bytes != r.bytes)
        return 11;
      SDL_DetachVirtualJoystick(lid);
      game.poll();
      game.send(test, false, false);
      if (!game.pad || game.peer || r.bytes != test.nintendo(true))
        return 12;
      game.close();
      SDL_DetachVirtualJoystick(rid);
      pad.name = "Virtual Switch Pro";
      pad.product_id = 0x2009;
      game.selected = 3;
      auto pro = SDL_AttachVirtualJoystick(&pad);
      game.poll();
      game.send(test, false, false);
      if (!pro || Controller::kind(game.pad) != 0x2009 ||
          r.bytes != test.nintendo())
        return 13;
      game.close();
      SDL_DetachVirtualJoystick(pro);
      if (r.bytes != Pulse{}.nintendo())
        return 14;
      return 0;
    }
    wchar_t stored[1024] = {};
    DWORD bytes = sizeof(stored);
    setLanguage(0);
    if (!uiSmoke &&
        RegGetValueW(HKEY_CURRENT_USER, L"Software\\HaptiDeck", L"Panel",
                     RRF_RT_REG_SZ, nullptr, stored, &bytes) == ERROR_SUCCESS)
      configure(stored, false);
    panel = new PanelHost();
    fit();
    panel->start(window, [this](const std::wstring &s) { command(s); });
    tray.cbSize = sizeof(tray);
    tray.hWnd = window;
    tray.uID = 1;
    tray.uFlags = NIF_ICON | NIF_MESSAGE | NIF_TIP;
    tray.uCallbackMessage = WM_APP + 1;
    tray.hIcon = cls.hIcon;
    wcscpy(tray.szTip, L"HaptiDeck");
    if (!Shell_NotifyIconW(NIM_ADD, &tray))
      tray.hWnd = nullptr;
    show();
    SetTimer(window, 1, uiSmoke ? 30000 : 12, nullptr);
    MSG m{};
    while (GetMessageW(&m, nullptr, 0, 0) > 0) {
      TranslateMessage(&m);
      DispatchMessageW(&m);
    }
    if (uiSmoke) {
      DestroyWindow(window);
      return int(m.wParam);
    }
    return 0;
  }
};
int WINAPI wWinMain(HINSTANCE instance, HINSTANCE, PWSTR args, int) {
  SetProcessDpiAwarenessContext(DPI_AWARENESS_CONTEXT_PER_MONITOR_AWARE_V2);
  if (FAILED(CoInitializeEx(nullptr, COINIT_APARTMENTTHREADED)))
    return 1;
  SDL_SetHint(SDL_HINT_JOYSTICK_ALLOW_BACKGROUND_EVENTS, "1");
  SDL_SetHint(SDL_HINT_JOYSTICK_ENHANCED_REPORTS, "1");
  SDL_SetHint(SDL_HINT_JOYSTICK_HIDAPI_SWITCH, "1");
  SDL_SetHint(SDL_HINT_JOYSTICK_HIDAPI_JOY_CONS, "1");
  SDL_SetHint(SDL_HINT_JOYSTICK_HIDAPI_COMBINE_JOY_CONS, "0");
  SDL_SetHint(SDL_HINT_JOYSTICK_HIDAPI_VERTICAL_JOY_CONS, "1");
  SDL_SetHint(SDL_HINT_JOYSTICK_HIDAPI_PS5, "1");
  int result = 1;
  if (SDL_Init(SDL_INIT_GAMEPAD | SDL_INIT_AUDIO)) {
    App app;
    result = app.run(instance, wcscmp(args, L"--smoke") == 0,
                     wcscmp(args, L"--ui-smoke") == 0);
  }
  SDL_Quit();
  CoUninitialize();
  return result;
}
