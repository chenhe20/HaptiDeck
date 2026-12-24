#define _WIN32_WINNT 0x0A00
#define WINVER 0x0A00
#define NTDDI_VERSION 0x0A000003
#define NOMINMAX
#define WIN32_LEAN_AND_MEAN
#include "../portable/Player.hpp"
#include "Loopback.hpp"
#include "AudioFile.hpp"
#include "Monitor.hpp"
#include "vst3/Bridge.hpp"
#include "MixFollow.hpp"
#include "Sony.hpp"
#include "DualSenseReader.hpp"
#include "Panel.hpp"
#include "Switch2.hpp"
#include <SDL3/SDL.h>
#include <commdlg.h>
#include <memory>
#include <mutex>
#include <thread>
#include <chrono>
#include <shellapi.h>
#include <string>
#include <windowsx.h>
using namespace undertone;
extern "C" unsigned hd_classic_state(bool refresh, unsigned opened);
extern "C" void hd_classic_pair(unsigned mask, HWND owner);
extern "C" void hd_classic_repair(unsigned side, HWND owner, bool english);

struct Controller {
  Sony sony;
  PadInput raw;
  DualSenseReader input;
  float pendingL=0,pendingR=0;
  void consume() {
    c.clearJoyEdges(); c.taps=0; c.drag=c.hitL=c.hitR=0;
    pendingL=pendingR=0;
    c.rollHitL=c.rollHitR=false;
  }
  // Windows can retain a disconnected Bluetooth HID path. Opening it
  // through SDL immediately requests calibration and can stall for seconds.
  SDL_hid_device* waiting=nullptr;
  SDL_JoystickID waitingId=0;
  void cancelWait() {
    if (waiting) SDL_hid_close(waiting);
    waiting=nullptr;
    waitingId=0;
  }
  bool awake(SDL_JoystickID id) {
    if (SDL_GetGamepadVendorForID(id)!=0x054c ||
        SDL_GetGamepadProductForID(id)!=0x0ce6) return true;
    const char* path=SDL_GetGamepadPathForID(id);
    if (!path) return true;
    if (waiting && waitingId!=id) cancelWait();
    if (!waiting) {
      waitingId=id;
      waiting=SDL_hid_open_path(path);
      if (!waiting) return true;
    }
    Uint8 packet[128];
    int size=SDL_hid_read_timeout(waiting,packet,sizeof packet,0);
    if(size>0)raw.read(packet,size,SDL_GetTicks());
    if (size!=0) cancelWait();
    return size>0;
  }
  bool virtualOnly=false;
  float tilt=0,origin=0;
  Uint64 armed=0,pressedAt[2]{};
  SDL_Gamepad *pad = nullptr;
  SDL_Gamepad *peer = nullptr;
  static int kind(SDL_Gamepad *p) {
    if (!p || SDL_GetGamepadVendor(p) != 0x057e)
      return 0;
    int product = SDL_GetGamepadProduct(p);
    return product == 0x2006 || product == 0x2007 || product == 0x2009 ? product
                                                                       : 0;
  }
  unsigned classicMask() const {
    unsigned mask=0;
    for(auto p:{pad,peer}) {
      const int product=kind(p);
      if(product==0x2006) mask|=1;
      if(product==0x2007) mask|=2;
      if(product==0x2009) mask|=4;
    }
    return mask;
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
  ULONGLONG retry = 0;
  std::wstring name;
  void send(Pulse p, bool light, bool triggers, bool release = false) {
    if (!pad)
      return;
    if (release && sony.hid) {sony.release();return;}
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
    cancelWait();
    input.close();raw={};consume();
    if (pad) {
      send({}, false, false, true);
      sony.close();
      SDL_CloseGamepad(pad);
    }
    if (peer) {
      SDL_CloseGamepad(peer);
      peer = nullptr;
    }
    pad = nullptr;
    retry = 0;
    finger = failed = false;
    tilt=origin=0; armed=pressedAt[0]=pressedAt[1]=0;
    c = {};
    for (auto &w : wrists)
      w = {};
  }
  ~Controller() { close(); }
  int selected = 0;
  float sensitivity = 1;
  void poll() {
    SDL_Event e;
    uint32_t sdlTaps=0;
    PadInput::Strikes sdlPresses;
    const int mapping[] = {1, 2, 0, 3, 12, 16, 13, 14, 15, 8, 9,
                           4, 6, 7, 5, 18, -1, -1, -1, -1, 17};
    while (SDL_PollEvent(&e)) {
      if (e.type == SDL_EVENT_GAMEPAD_REMOVED && e.gdevice.which==waitingId) cancelWait();
      if (e.type == SDL_EVENT_GAMEPAD_ADDED)
        retry = 0;
      if (pad && e.type == SDL_EVENT_GAMEPAD_BUTTON_DOWN &&
          (e.gbutton.which == SDL_GetGamepadID(pad) ||
           (peer && e.gbutton.which == SDL_GetGamepadID(peer))) &&
          e.gbutton.button < std::size(mapping) &&
          mapping[e.gbutton.button] >= 0){
        auto bit=1u<<mapping[e.gbutton.button];
        sdlTaps|=bit;
        if(input)sdlPresses.push(bit,e.gbutton.timestamp?e.gbutton.timestamp/1000000:SDL_GetTicks());
      }
      if (pad && e.type==SDL_EVENT_GAMEPAD_AXIS_MOTION && e.gaxis.which==SDL_GetGamepadID(pad)) {
        if (e.gaxis.axis==SDL_GAMEPAD_AXIS_LEFT_TRIGGER)
          pendingL=std::max(pendingL,e.gaxis.value/32767.f);
        if (e.gaxis.axis==SDL_GAMEPAD_AXIS_RIGHT_TRIGGER)
          pendingR=std::max(pendingR,e.gaxis.value/32767.f);
      }
      if (pad && (e.type==SDL_EVENT_GAMEPAD_TOUCHPAD_DOWN ||
                  e.type==SDL_EVENT_GAMEPAD_TOUCHPAD_MOTION ||
                  e.type==SDL_EVENT_GAMEPAD_TOUCHPAD_UP) &&
          e.gtouchpad.which==SDL_GetGamepadID(pad) && !input)
        raw.touch(e.type==SDL_EVENT_GAMEPAD_TOUCHPAD_UP?-1:e.gtouchpad.finger,
                  e.gtouchpad.x,e.gtouchpad.y,SDL_GetTicks());
    }
    if (peer && !SDL_GamepadConnected(peer)) {
      SDL_CloseGamepad(peer);
      peer = nullptr;
      retry = 0;
    }
    if (pad && !SDL_GamepadConnected(pad)) {
      if (peer) {
        // Keep the surviving Joy-Con open, regardless of connection order.
        SDL_CloseGamepad(pad);
        pad=peer;
        peer=nullptr;
        retry=0;
        consume();
        failed=false;
      } else close();
    }
    if (!pad && GetTickCount64() >= retry) {
      retry = GetTickCount64() + 900;
      int n = 0;
      auto ids = SDL_GetGamepads(&n);
      // A virtual Xbox controller should not take priority over a real PS5.
      for (int i=0; !selected && i<n; ++i)
        if (SDL_GetGamepadVendorForID(ids[i])==0x054c) {std::swap(ids[0],ids[i]); break;}
      for (int i = 0; i < n && !pad; i++) {
        if (virtualOnly && !SDL_IsJoystickVirtual(ids[i])) continue;
        const int pid = SDL_GetGamepadVendorForID(ids[i]) == 0x057e
                            ? SDL_GetGamepadProductForID(ids[i])
                            : 0;
        bool matches = selected == 4   ? pid == 0x2006 || pid == 0x2007
                       : selected == 3 ? pid == 0x2009
                                       : !pid;
        if (matches && awake(ids[i]))
          pad = SDL_OpenGamepad(ids[i]);
      }
      SDL_free(ids);
      if (waiting) retry=GetTickCount64()+48;
      if (pad) { cancelWait(); retry=0; }
      if (pad) {
        sony.open(pad);
        // Keep the input handle independent of waveform output and its
        // congestion fallback. A write failure must not drop touch reports.
        if (SDL_GetGamepadVendor(pad)==0x054c &&
            SDL_GetGamepadProduct(pad)==0x0ce6 && SDL_GetGamepadPath(pad))
          input.open(SDL_GetGamepadPath(pad));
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
        if ((!virtualOnly || SDL_IsJoystickVirtual(ids[i])) &&
            SDL_GetGamepadVendorForID(ids[i]) == 0x057e &&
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
      if (accel && lane != Pro && g > 0) {
        c.unstable|=g<.67f || g>1.36f || std::hypot(a[0],a[1])<.54f*9.80665f;
        if (lane==Left) c.flippedL=a[1]<-.25f*9.80665f;
        else c.flippedR=a[1]<-.25f*9.80665f;
        c.turning|=std::abs(v[1])*57.29578f>310 && std::abs(v[1])>std::hypot(v[0],v[2])*1.1f;
        float &angle = lane == Left ? c.rollL : c.rollR;
        angle = std::atan2(lane == Left ? a[0] : -a[0], a[1]);
      }
      if (accel && lane==Pro && g>.74f && g<1.26f)
        tilt+=.2f*(std::asin(std::clamp(a[0]/norm(a),-1.f,1.f))-tilt);
      float power = wrists[lane].read(norm(v) * 57.29578f * sensitivity, g,
                                      GetTickCount64() * .001);
      if(power>0 && lane!=Pro){
        bool roll=std::abs(v[2])>norm(v)*.73f;
        if(lane==Left)c.rollHitL=roll;
        else c.rollHitR=roll;
      }
      if (lane != Right)
        c.hitL = std::max(c.hitL, power);
      if (lane != Left && kind(device))
        c.hitR = std::max(c.hitR, power);
    };
    c.rollL = c.rollR = -10;
    c.unstable=c.turning=c.flippedL=c.flippedR=false;
    motion(pad);
    motion(peer);
    auto previous=c.held;
    c.held = 0;
    for (unsigned i = 0; i < std::size(mapping); i++)
      if (mapping[i] >= 0 &&
          (SDL_GetGamepadButton(pad, SDL_GamepadButton(i)) ||
           (peer && SDL_GetGamepadButton(peer, SDL_GamepadButton(i)))))
        c.held |= 1u << mapping[i];
    int valid=input?input.drain(raw):0;
    if(valid<0){raw={};sony.congested=false;}
    auto stamp=SDL_GetTicks();
    if(input && sony.hid)sony.observeInput(stamp,unsigned(valid));
    bool native=input && raw.last && stamp-raw.last<120;
    if(native)c.held=raw.held;
    if(input){
      // Reconcile after draining HID so equal-time native chords stay intact.
      while(sdlPresses.tail!=sdlPresses.head){
        auto e=sdlPresses.items[sdlPresses.tail++%sdlPresses.items.size()];
        if(e.at+160>=stamp)raw.press(e.mask,std::min(stamp,e.at),true);
      }
      if(!c.taps)c.taps=raw.strikes.take(stamp);
    }else c.taps|=sdlTaps | (c.held & ~previous);
    if (!kind(pad)) {
      auto now=GetTickCount64();
      auto sticks=c.held & 0xc000;
      c.room=c.echo=0;
      if (!sticks) armed=0;
      else if (!armed) {armed=now; origin=tilt;}
      else if (now-armed>=180) {
        float depth=std::clamp((std::abs(tilt-origin)-.095f)/.56f,0.f,1.f);
        if (sticks&0x4000) c.room=depth;
        if (sticks&0x8000) c.echo=depth;
      }
      for(int i=0;i<2;++i) {
        unsigned bit=1u<<(14+i);
        if (c.taps&bit) {pressedAt[i]=now; c.taps&=~bit;}
        if (!(c.held&bit) && pressedAt[i]) {
          if (now-pressedAt[i]<180) c.taps|=bit;
          pressedAt[i]=0;
        }
      }
    }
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
    raw.merge(c,stamp,false);
    pendingL=std::max(pendingL,c.lt);
    pendingR=std::max(pendingR,c.rt);
    c.lt=pendingL; c.rt=pendingR;
    bool down = false;
    float x = 0, y = 0, p = 0;
    if (SDL_GetNumGamepadTouchpads(pad) > 0)
      SDL_GetGamepadTouchpadFinger(pad, 0, 0, &down, &x, &y, &p);
    if (!native && (down || finger)) {
      raw.touch(down?0:-1,x,y,stamp);
      raw.merge(c,stamp,false);
    }
    finger = down;
  }
};
struct Track {
  SDL_AudioStream *stream = nullptr;
  AudioFile compressed;
  Uint8 *pcm = nullptr;
  int size = 0, cursor = 0;
  bool solo=false;
  void close() {
    if (stream)
      SDL_DestroyAudioStream(stream);
    solo=false;
    compressed.close();
    SDL_free(pcm);
    stream = nullptr;
    pcm = nullptr;
    cursor = 0;
  }
  ~Track() { close(); }
  bool instrument() {
    close();
    SDL_AudioSpec spec{SDL_AUDIO_F32,2,48000};
    stream=SDL_OpenAudioDeviceStream(SDL_AUDIO_DEVICE_DEFAULT_PLAYBACK,&spec,nullptr,nullptr);
    if (!stream || !SDL_ResumeAudioStreamDevice(stream)) {close();return false;}
    solo=true;
    return true;
  }
  bool open(const wchar_t *path) {
    close();
    const wchar_t* ext=wcsrchr(path,L'.');
    if (ext && (!_wcsicmp(ext,L".mp3") || !_wcsicmp(ext,L".flac"))) {
      SDL_AudioSpec spec{SDL_AUDIO_F32,2,48000};
      if (compressed.open(path) &&
          (stream=SDL_OpenAudioDeviceStream(SDL_AUDIO_DEVICE_DEFAULT_PLAYBACK,&spec,nullptr,nullptr)) &&
          SDL_ResumeAudioStreamDevice(stream)) return true;
      close();
      return false;
    }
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
    if (solo) return true; // resize after clear initializes the instrument input to zero
    if (compressed.converter) return compressed.read(out.data(),n);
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
  Monitor monitor;
  deck::OutputWatch outputWatch;
  deck::Channel endpointFX;
  deck::PluginOutput vst;
  std::wstring endpointId;
  Uint64 liveUntil=0;
  void probeEffect(Monitor& monitor) {
    const auto next=Monitor::id(monitor.output().Get());
    if(next!=endpointId || (endpointFX.p && GetTickCount64()>=liveUntil)){
      if(next!=endpointId && liveEffect()){
        Profile muted;
        muted.v[Profile::Volume]=0;
        endpointFX.send({},muted,140);
      }
      endpointFX.close();
      endpointId=next;
      liveUntil=0;
    }
    if(!endpointFX.p && !next.empty()) endpointFX.open(deck::Channel::name(next));
  }
  bool liveEffect() const {
    return endpointFX.p && GetTickCount64()<liveUntil;
  }
  bool speaker=false, basic=false;
  int speakerLevel=30;
  Uint64 testLights=0,waitForLights=0,testJoy=0,waitForGrip=0;
  bool resumeAfterJam=true;
  int lastMode=-1;
  bool linkOnly=false;
  deck::MixFollow rack;
  std::wstring lastLink,lastMix;
  bool classicGuide=false;
  Uint64 classicRefresh=0;
  Uint64 congestionSince=0,mixSeen=0;
  bool direct()const{return profile.pad==1 || profile.pad==2;}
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
  uint32_t keys = 0, held = 0, contact = 0;
  std::array<uint32_t,6> recentJoy{};
  size_t joyCount=0;
  PadInput::Strikes localStrikes;
  // Keep a same-batch flick or a trigger pulse until at least one normal
  // 10 ms render callback can sample it. Never delay a direction reversal.
  struct AxisPulse {
    Uint64 until=0;
    float last=0;
    void sample(float& x,Uint64 now){
      if(x!=0){
        if(last==0 || last*x<0)until=now+12;
        last=x;
      }else if(now<until)x=last;
      else last=0;
    }
  };
  std::array<AxisPulse,6> axes{};
  void remember(uint32_t event){
    if(!event)return;
    if(joyCount==recentJoy.size()) {
      std::move(recentJoy.begin()+1,recentJoy.end(),recentJoy.begin());
      --joyCount;
    }
    recentJoy[joyCount++]=event;
    keys=recentJoy[0];
  }
  void setLanguage(int i) {
    language = i;
    english = i == 2 ||
              (!i && PRIMARYLANGID(GetUserDefaultUILanguage()) != LANG_CHINESE);
  }
  // Keep Core Audio interfaces on the apartment that opened them. BLE
  // processing has its own clock; WebView, SDL events and tray stay on the UI.
  std::recursive_mutex state;
  std::thread pump;
  HANDLE finish=nullptr;
  bool resetAudio=false,workerCapture=false;
  Uint64 lastMeter=0;
  void stopPump(){
    if(!finish)return;
    SetEvent(finish);
    if(pump.joinable())pump.join();
    CloseHandle(finish);finish=nullptr;
    workerCapture=false;
  }
  ~App(){stopPump();}
  void startPump(){
    auto done=CreateEventW(nullptr,TRUE,FALSE,nullptr);
    if(!done)return;
    finish=done;
    try {
      pump=std::thread([this,done]{
        auto hr=CoInitializeEx(nullptr,COINIT_MULTITHREADED);
        if(FAILED(hr)){PostMessageW(window,WM_APP+6,0,0);return;}
        {
          Loopback input;
          Monitor sink;
          deck::OutputWatch watch;
          HANDLE clock=CreateWaitableTimerExW(nullptr,nullptr,2,TIMER_ALL_ACCESS);
          if(!clock)clock=CreateWaitableTimerW(nullptr,FALSE,nullptr);
          LARGE_INTEGER start{}; start.QuadPart=-10000;
          HANDLE handles[]={done,clock};
          bool timed=clock && SetWaitableTimer(clock,&start,15,nullptr,nullptr,FALSE);
          while(timed ? WaitForMultipleObjects(2,handles,FALSE,INFINITE)==WAIT_OBJECT_0+1 :
                        WaitForSingleObject(done,15)==WAIT_TIMEOUT) {
            std::unique_lock<std::recursive_mutex> lock(state,std::try_to_lock);
            if(!lock || WaitForSingleObject(done,0)!=WAIT_TIMEOUT)continue;
            if(resetAudio){sink.close();input.stop();resetAudio=false;}
            sink.source=monitor.source;
            tick(input,sink,watch);
            workerCapture=input.rate!=0;
          }
          if(clock){CancelWaitableTimer(clock);CloseHandle(clock);}
        }
        CoUninitialize();
      });
    }catch(...){CloseHandle(finish);finish=nullptr;}
  }
  void select(int pad) {
    stopPump();
    reset();
    game.close();
    speaker=false;
    testJoy=0;
    ble.stop();
    profile.pad = game.selected = pad;
    linkOnly=false;congestionSince=mixSeen=0;
    lastLink.clear();
    if (!uiSmoke && on && direct()) {
      ble.start(pad == 1);
      if(ble.radio)startPump();
    }
    keys = held = 0;
    joyCount=0;localStrikes.discard();
  }
  void search() {
    if(uiSmoke || !direct())return;
    if(ble.radio && hd_mask(ble.radio)>0)return;
    stopPump();
    reset();
    ble.start(profile.pad==1);
    if(ble.radio)startPump();
    linkOnly=!on;
  }
  void disconnect(){
    stopPump();
    ble.stop();
    linkOnly=false;
    waitForGrip=testJoy=0;
    game.c={};keys=held=0;
    joyCount=0;localStrikes.discard();
    congestionSince=0;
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
    std::lock_guard<std::recursive_mutex> guard(state);
    if (s.size()==5 && s.rfind(L"art ",0)==0 && s[4]>=L'0' && s[4]<=L'4') {
      panel->sendArt(s[4]-L'0');
    } else if (s == L"ready") {
      ready = true;
      lastLink.clear();lastMix.clear();
      panel->send(L"init|" + config + (on ? L"|1" : L"|0"));
      if (!uiSmoke) panel->send(L"buses|"+monitor.list());
    } else if (s.rfind(L"bus ",0)==0) {
      unsigned index=unsigned(_wtoi(s.c_str()+4));
      if (index>monitor.sources.size()) return;
      track.close();
      reset();
      monitor.source=index ? monitor.sources[index-1] : L"";
      if (!on) toggle();
    } else if (s==L"lights") {
      if(testLights || waitForLights){testLights=waitForLights=0;send();return;}
      testJoy=0;
      if (!on) toggle();
      waitForLights=GetTickCount64()+12000;
      testLights=0;
    } else if (s==L"speaker") {
      if (game.sony.hid) {
        speaker=!speaker;
        game.sony.release();
        if (engine) engine->stream.clear();
      }
      lastMode=-1;
    } else if (s==L"basic") {
      basic=!basic;
      if (game.sony.hid) game.sony.release();
      if(engine) engine->stream.clear();
      lastMode=-1;
    } else if (s.rfind(L"speakerLevel ",0)==0) {
      speakerLevel=std::clamp(_wtoi(s.c_str()+13),0,100);
    } else if (s.rfind(L"cfg ", 0) == 0) {
      configure(s.substr(4), !uiSmoke);
#ifdef HAPTIDECK_QA
      if (uiSmoke && !checking) {
        checking = true;
        panel->check();
      }
    } else if (uiSmoke && (s == L"passed" || s == L"failed")) {
      bool pass = s == L"passed" && !on && english && profile.pad == 4 &&
                  profile.v[8] == 6 && profile.v[7];
      PostQuitMessage(pass ? 0 : 21);
#endif
    } else if (s.rfind(L"height ", 0) == 0) {
      height = std::clamp(_wtoi(s.c_str() + 7), 165, 650);
      fit();
    } else if (s == L"quit")
      PostMessageW(window, WM_APP + 3, 0, 0);
    else if (s == L"hide")
      PostMessageW(window, WM_CLOSE, 0, 0);
    else if (s == L"stop") {
      if (track.solo)track.close();
      if (on)
        toggle();
    } else if (s == L"start") {
      if (!on)
        toggle();
      if (direct() && !ble.radio)search();
      linkOnly=false;
    } else if (s==L"classicOn" || s==L"classicOff") {
      classicGuide=s==L"classicOn";
      classicRefresh=0;
      if(!uiSmoke)hd_classic_pair(0,window);
    } else if(s==L"repairL" || s==L"repairR" || s==L"repairPro"){
      unsigned side=s==L"repairL"?0:s==L"repairR"?1:2;
      if(classicGuide && !uiSmoke && profile.pad==(side==2?3:4) &&
         !(game.classicMask() & (1u<<side)))
        hd_classic_repair(side,window,english);
    } else if (s==L"pairClassic" || s==L"cancelPair") {
      if(classicGuide && !uiSmoke && (profile.pad==3 || profile.pad==4)){
        unsigned wanted=profile.pad==3?4u:3u;
        hd_classic_pair(s==L"cancelPair"?0u:wanted & ~game.classicMask(),window);
        classicRefresh=game.retry=0;
      }
    } else if (s==L"pair") {
      search();
    } else if (s==L"unpair" && !on) {
      disconnect();
    } else if(s==L"enableMix" && !uiSmoke) {
      rack.request(english);
    } else if(s==L"retryMix" && !uiSmoke) {
      rack.retry();
      if(on && !track.stream && monitor.source.empty()){reset();mixSeen=GetTickCount64();}
    } else if (s==L"endJam" && track.solo) {
      track.close();
      if(on && !resumeAfterJam)toggle();
      else reset();
    } else if (s == L"system") {
      monitor.source.clear();
      track.close();
      reset();
      if (!on)
        toggle();
    } else if (s == L"file")
      PostMessageW(window, WM_APP + 4, 0, 0);
    else if (s == L"testJoy") {
      if(testJoy || waitForGrip) {testJoy=waitForGrip=0;send();}
      else if(level>0){
        if(direct() && !ble.radio) search();
        testLights=waitForLights=0;
        waitForGrip=GetTickCount64()+12000;
      }
      else panel->send(english?L"notice|Raise vibration strength first":L"notice|请先调高震动强度");
    } else if (s == L"solo") {
      if(!track.solo)resumeAfterJam=on;
      monitor.source.clear();
      reset();
      if(!on)toggle();
      if (!track.instrument()) panel->send(english?L"notice|Playback unavailable":L"notice|音频输出不可用");
    } else if (s == L"beat") {
      monitor.source.clear();
      reset();
      wchar_t exe[MAX_PATH]{};
      GetModuleFileNameW(nullptr, exe, MAX_PATH);
      std::wstring path = exe;
      path.resize(path.find_last_of(L"/\\") + 1);
      if(!on)toggle();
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
    if ((!rate || (!track.stream && !(finish?workerCapture:capture.rate))) && on)
      label = english ? L"Waiting for audio" : L"等待音频设备";
    if (english && ble.radio && !connected)
      label = hd_mask(ble.radio) < 0 ? L"Bluetooth unavailable"
                                     : L"Hold SYNC to pair";
    // Report link changes separately from rapidly updating counters.
    // This keeps the guide stable when only one side is connected.
    const auto clock=GetTickCount64();
    int links=ble.radio ? hd_mask(ble.radio):0,busy=0,slow=0;
    if(ble.radio)for(int i=0;i<3;i++){
      if(hd_count(ble.radio,i,4))busy|=1<<i;
      if(hd_count(ble.radio,i,5))slow|=1<<i;
    }
    if(profile.pad==3 || profile.pad==4)links=int(game.classicMask());
    if(!slow)congestionSince=0;
    else if(!congestionSince)congestionSince=clock;
    if(slow && clock-congestionSince<400)slow=0;
    if(liveEffect() || vst.live(clock))mixSeen=clock;
    const auto mix=rack.message();
    // A VST3 host can suspend its callbacks. Only a managed rack can be retried here.
    bool offline=!mix.empty() && on && !track.stream && monitor.source.empty() && mixSeen && clock-mixSeen>900;
    std::wostringstream stateMsg;
    stateMsg<<L"link|"<<links<<L","<<busy<<L","<<slow<<L","<<linkOnly<<L","<<(ble.radio!=nullptr)
            <<L","<<(testJoy || waitForGrip?1:(testLights||waitForLights)?2:0)<<L","<<offline;
    if(classicGuide && !uiSmoke){
      const auto status=hd_classic_state(clock>=classicRefresh,game.classicMask());
      if(clock>=classicRefresh)classicRefresh=clock+1000;
      stateMsg<<L","<<(status&15)<<L","<<((status>>4)&15)<<L","<<((status>>8)&15)<<L","<<(status>>12);
    }
    if(!mix.empty() && mix!=lastMix){lastMix=mix;panel->send(mix);}
    if(stateMsg.str()!=lastLink){lastLink=stateMsg.str();panel->send(lastLink);}
    if (!game.sony.hid) speaker=false;
    if (connected && (track.stream || capture.rate) && !game.failed && !ble.radio && !profile.pad) {
      if (vst.live(GetTickCount64())) label=L"DualSense · VST3";
      else if (liveEffect()) label=english ? L"DualSense · System mix" : L"DualSense · 系统混音";
      else if (track.solo) label=english ? L"DualSense · Play a button" : L"DualSense · 按键试音";
      else if (track.stream || !monitor.source.empty()) label=english ? L"DualSense · Live mix" : L"DualSense · 原声混音";
      else label=english ? L"DualSense · System haptics" : L"DualSense · 系统触感";
    }
    if(connected && game.sony.congested.load())
      label=english ? L"DualSense · Weak Bluetooth signal" : L"DualSense · 蓝牙连接不稳";
    if (!monitor.source.empty() && !rate)
      label=english ? L"Check DJ bus and output" : L"检查独立音源与默认输出";
    int mode=(liveEffect()?129:vst.live(GetTickCount64())?257:0) | (track.solo?64:0) | (!monitor.source.empty() ? 33 : track.stream ? 1 : 0) | (game.sony.hid ? 2 : 0) |
             (speaker ? 4 : 0) | (basic ? 8 : 0) | (game.sony.fallback ? 16 : 0);
    if (mode!=lastMode) {
      lastMode=mode;
      panel->send(L"mode|"+std::to_wstring(mode));
    }

    auto &c = game.c;
    std::wostringstream msg;
    msg << L"frame|" << on << L"," << (track.stream != nullptr) << L","
        << connected;
    for (float v :
         {pulse.wave, pulse.left, pulse.right, pulse.phase, pulse.wet})
      msg << L"," << int(std::round(v * 1000));
    msg << L"," << keys;
    for (float v : {c.lx, c.ly, c.rx, c.ry})
      msg << L"," << int(v * 1000);
    msg << L"," << (held | contact) << L"," << int(100*c.room) << L"," << int(100*c.echo)
        << L"," << int(100*c.lt) << L"," << int(100*c.rt);
    msg << L"," << (engine ? int(std::round(engine->field.spread*100)) : 0)
        << L"," << (engine && engine->field.closing() ? int(std::round(engine->field.lastSpeed*100)) : -1)
        << L"," << (engine?engine->tempo():0);
    unsigned notice=0;
    if(profile.pad==1 && ble.radio)notice=ble.proLow;
    if(profile.pad==2 && ble.radio){
      int mask=hd_mask(ble.radio);
      double t=std::chrono::duration<double>(std::chrono::steady_clock::now().time_since_epoch()).count();
      for(int i=0;i<2;i++)if(mask>0 && (mask&(1<<i)) && hd_count(ble.radio,i,0)>45 &&
          t-ble.lane[i].poseTime>1.25)notice|=1<<i;
    }
    msg<<L","<<notice;
    for(size_t i=1;i<joyCount;i++)msg<<L","<<recentJoy[i];
    joyCount=0;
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
    if(liveEffect()){
      Profile muted;
      muted.v[Profile::Volume]=0;
      endpointFX.send(Controls{},muted,140);
    }
    axes={};localStrikes.discard();game.raw.strikes.discard();
    vst.close();
    endpointFX.close();liveUntil=0;
    if(finish)resetAudio=true;
    else {monitor.close();capture.stop();}
    lastMeter=0;
    engine.reset();
    rate = 0;
    probe = 0;
    pulse = {};
    waitForGrip=testJoy=testLights=waitForLights=0;
    joyCount=0;
    history.fill(0);
    send();
  }
  void toggle() {
    on = !on;
    if (track.stream)
      SDL_PauseAudioStreamDevice(track.stream);
    reset();
    if(direct()){
      if(!on)disconnect();
      else if(!ble.radio)search();
      linkOnly=false;
    }
    if (on && track.stream)
      SDL_ResumeAudioStreamDevice(track.stream);
    InvalidateRect(window, nullptr, FALSE);
  }
  void file() {
    wchar_t path[1024] = {};
    OPENFILENAMEW dlg{};
    dlg.lStructSize = sizeof(dlg);
    dlg.hwndOwner = window;
    dlg.lpstrFile = path;
    dlg.nMaxFile = 1024;
    dlg.lpstrFilter = L"Audio (MP3, FLAC, WAV)\0*.mp3;*.flac;*.wav\0";
    dlg.Flags = OFN_FILEMUSTEXIST | OFN_NOCHANGEDIR | OFN_PATHMUSTEXIST;
    if (GetOpenFileNameW(&dlg)) {
      std::lock_guard<std::recursive_mutex> guard(state);
      monitor.source.clear();
      reset();
      if(!on)toggle();
      if (!track.open(path))
        MessageBoxW(window, english ? L"Choose an MP3, FLAC or PCM WAV (WAV up to 96 MB)." : L"请选择 MP3、FLAC 或 96 MB 内的 PCM WAV 文件。", english ? L"Playback failed" : L"无法播放",
                    MB_OK);
    }
  }
  int gripMask() const {
    if(ble.radio)return SwitchRadio::gripMask(hd_mask(ble.radio));
    if(!game.pad)return 0;
    if(!game.peer && game.single())return Controller::kind(game.pad)==0x2006?1:2;
    return 3;
  }
  void testGrips(Uint64 now,Pulse &out) {
    if (testJoy) {
      auto dt=now-testJoy;
      int mask=gripMask();
      if (mask<=0 || dt>=(mask==3?510u:210u)) testJoy=0;
      else {
        // Two short pulses with a silent gap. Never feed the test to audio.
        unsigned phase=unsigned(dt%300);
        float a=phase<140 ? level*std::min(1.f,(140.f-phase)/60.f) : 0;
        bool left=mask==1 || (mask==3 && dt<300);
        out.left=left?a:0; out.right=left?0:a;
        out.weight=out.impact=out.accent=a; out.glide=0;
        out.low=int(220*out.left);out.high=int(220*out.right);
      }
    }
  }
  void tick() {tick(capture,monitor,outputWatch);}
  void tick(Loopback& capture,Monitor& monitor,deck::OutputWatch& outputWatch) {
    auto now = GetTickCount64();
    const double sampleTime=std::chrono::duration<double>(std::chrono::steady_clock::now().time_since_epoch()).count();
    // Publish DualSense gestures before waiting for a capture packet.
    // Retain a separate set of edges for local haptics and the scope.
    const bool fast=on && game.input && !profile.pad && !track.stream &&
                    monitor.source.empty() && !liveEffect() && rack.canSend();
    if(fast){
      auto pending=game.c;
      pending.lt=game.pendingL;pending.rt=game.pendingR;
      game.consume();
      game.poll();
      vst.poll(now);
      if(vst.live(now)){
        auto fresh=game.c;
        fresh.held&=~0xc000u;
        auto at=SDL_GetTicks();
        size_t axis=0;
        for(float* value:{&fresh.lx,&fresh.ly,&fresh.rx,&fresh.ry,&fresh.lt,&fresh.rt})
          axes[axis++].sample(*value,at);
        // A continuous touch is state. Only queue a new scratch once per render block.
        if(!fresh.taps && pending.drag!=0)fresh.drag=0;
        auto bpm=engine?engine->tempo():0;
        vst.tx.send(fresh,profile,bpm?bpm:140);
      }
      if(game.input){
        auto& sample=game.c;
        localStrikes.push(sample.taps,now);
        if(std::abs(pending.drag)>std::abs(sample.drag))sample.drag=pending.drag;
        sample.hitL=std::max(sample.hitL,pending.hitL);
        sample.hitR=std::max(sample.hitR,pending.hitR);
        sample.lt=game.pendingL=std::max(sample.lt,pending.lt);
        sample.rt=game.pendingR=std::max(sample.rt,pending.rt);
      }
    }else if (!ble.radio && !direct()){localStrikes.discard();game.poll();}
    if(waitForGrip){
      if(gripMask()>0){testJoy=now;waitForGrip=0;}
      else if(now>=waitForGrip){
        waitForGrip=0;
        PostMessageW(window,WM_APP+5,2,0);
      }
    }
    if (!on) {
      if (ble.radio) ble.poll(sampleTime,1.f,{},true); // Drain without replaying paused presses.
      game.consume();game.raw.strikes.discard();localStrikes.discard();game.raw.ui=held=keys=contact=0;
      if(testJoy){
        Pulse grip{};
        testGrips(now,grip);
        send(grip,!testJoy);
      }
      return;
    }
    if (ble.radio) {
      float sensitivity=profile.pad==2 ? .45f+profile.amount(Profile::Sensitivity) : 1.f;
      game.c=ble.poll(sampleTime,sensitivity,game.c);
    }
    // UI events do not depend on a successful audio read.
    auto &c=game.c;
    if (!game.pad || !game.sony.hid || game.sony.fallback) speaker=false;
    uint32_t pressed = c.held | (c.lt > ((held&1024) ? .055f : .09f) ? 1024u : 0u) |
                       (c.rt > ((held&2048) ? .055f : .09f) ? 2048u : 0u);
    if (game.raw.finger>=0 && !contact) contact=PadInput::Contact;
    if (game.raw.finger<0) contact=0;
    const auto swipes=game.raw.ui & (PadInput::Up|PadInput::Down|PadInput::LeftSwipe|PadInput::Swipe);
    if (contact && swipes) contact=swipes;
    if (profile.pad==2) {
      // The view redraws less often than the audio/control pump. Avoid
      // merging successive taps or counting an unconsumed tap twice.
      if (!joyCount && !c.taps) keys |= c.joyEvents();
    }
    else if(!profile.pad && game.input){
      // Held buttons have their own state. Display each strike just once
      // even if two identical strokes arrive before a single WebView frame.
      auto taps=c.taps | ((pressed & ~held)&0xc00u) | game.raw.ui;
      if(fast || !c.taps || !joyCount)remember(taps);
      if(!joyCount)keys|=c.events()&0x180000u;
    }else keys |= (c.events() & ~(1u<<21)) | (pressed & ~held) | game.raw.ui;
    game.raw.ui=0;
    held=pressed;
    in.clear();
    if (track.stream) {
      if (!track.next(in)) {
        PostMessageW(window,WM_APP+5,0,0);
        track.close();
        reset();
        return;
      }
    } else {
      if(outputWatch.changed())probe=0;
      if (now >= probe) {
        probe = now + 1000;
        outputWatch.start();
        if (monitor.source.empty()) probeEffect(monitor);
        if (!capture.ensure(monitor.source.empty(),monitor.source) ||
            (!monitor.source.empty() && !monitor.open(capture.rate))) {
          reset();
          probe = now + 1300;
        } else if (!capture.rate) probe=now+16;
      }
      if (capture.rate && !capture.read(in)) {
        reset();
        return;
      }
    }
    int hz = track.stream ? 48000 : capture.rate;
    // A delayed pump may drain several packets. Keep the newest 20 ms for
    // live output.
    if (!track.stream && hz && in.size() > size_t(hz / 5))
      in.erase(in.begin(), in.end() - (hz / 50) * 2);
    if (hz && rate != hz) {
      engine = std::make_unique<Player>(hz);
      rate = hz;
    }
    // Let controls drive cues and the LED even if the endpoint is absent.
    if (!engine && !track.stream && monitor.source.empty() && (game.pad || ble.radio)) {
      rate=48000;
      engine=std::make_unique<Player>(rate);
    }
    if (!engine) return;
    auto audioNow=SDL_GetTicks();
    if (in.empty()) {
      if (audioNow - last < (track.stream ? 45 : 14))
        return;
      if (track.stream) {
        send();
        return;
      }
      in.resize(int(std::min<Uint64>(20,audioNow-last)*rate/1000) * 2, 0.f);
    }
    last = audioNow;
    engine->profile = profile;
    engine->solo=track.solo;
    bool full=!monitor.source.empty();
    bool mixing=!track.stream && rate>=16000 && rate<=192000;
    engine->speaker=game.sony.hid && speaker;
    engine->waveform=game.sony.hid && !speaker && !basic;
    if(profile.pad==2 && c.taps)remember(c.joyEvents());
    if(fast)c.taps=localStrikes.take(now);
    auto controls=c;
    if (!profile.pad) controls.held&=~0xc000u;
    // Never replay loopback. A live native system effect takes precedence
    // over a user-loaded VST3, so a gesture can only be consumed once.
    if(endpointFX.p && !track.stream && !full){
      auto beat=deck::Channel::read(endpointFX.p->heartbeat);
      if(beat!=endpointFX.last) {liveUntil=now+180;endpointFX.last=beat;}
      if(liveEffect()){
        int bpm=engine->tempo();
        endpointFX.send(controls,profile,bpm?bpm:140);
      }
    }
    if(!track.stream && !full && !liveEffect() && rack.canSend()){
      vst.poll(now);
      if(!fast && vst.live(now)){
        int bpm=engine->tempo();
        vst.tx.send(controls,profile,bpm?bpm:140);
      }
    }else if(vst.tx.p)vst.close();
    deck::Channel* source=nullptr;
    if(profile.pad==2 && !track.stream && !full) {
      if(liveEffect())source=&endpointFX;
      else if(vst.live(now))source=&vst.tx;
    }
    engine->externalMeter=false;
    if(source){
      std::array<float,13> meter{};
      if(source->meters(meter)){
        lastMeter=now;engine->meter=meter;
      }
      engine->externalMeter=lastMeter && now-lastMeter<45;
    }else lastMeter=0;
    out.resize(in.size());
    bool cue=false;
    Pulse strongest{};
    for (int i = 0, n = int(in.size()) / 2; i < n;) {
      int len = std::min(n - i, rate / 50);
      pulse = engine->tick(in.data() + i * 2,
                           (track.stream || (mixing && !engine->externalMeter)) ? out.data() + i * 2 : nullptr, len,
                           level, controls, false, profile.pad!=0);
      // One BLE write per pump. Retain attacks from earlier audio blocks.
      if (direct()) {
        strongest.left=std::max(strongest.left,pulse.left);
        strongest.right=std::max(strongest.right,pulse.right);
        strongest.impact=std::max(strongest.impact,pulse.impact);
        strongest.accent=std::max(strongest.accent,pulse.accent);
        strongest.weight=std::max(strongest.weight,pulse.weight);
        if(std::abs(pulse.glide)>std::abs(strongest.glide)) strongest.glide=pulse.glide;
      }
      cue|=pulse.cue;
      controls.clearJoyEdges();
      controls.taps=0; controls.drag=0;
      controls.hitL=controls.hitR=0;
      game.consume();
      i += len;
    }
    if(direct()) {
      pulse.left=strongest.left; pulse.right=strongest.right;
      pulse.impact=strongest.impact; pulse.accent=strongest.accent;
      pulse.weight=strongest.weight; pulse.glide=strongest.glide;
    }
    pulse.cue=cue;
    if (track.stream && !SDL_PutAudioStreamData(track.stream, out.data(),
                                                int(out.size() * 4))) {
      track.close();
      reset();
      return;
    }
    if (full && (!mixing || !monitor.play(out))) {reset();return;}
    // The external player owns its render stream. Never replay captured
    // system audio, including residuals, on top of the original program.
    if(waitForLights){
      if(game.pad && !ble.radio){testLights=now;waitForLights=0;}
      else if(now>=waitForLights){
        waitForLights=0;
        PostMessageW(window,WM_APP+5,1,0);
      }
    }
    if (testLights && now-testLights>=2160) testLights=0;
    if (testLights) {
      // Match the Mac RGB test: no concurrent motor or trigger output.
      pulse={};
      int phase=int((now-testLights)/720);
      pulse.r=phase==0 ? 255 : 0;
      pulse.g=phase==1 ? 255 : 0;
      pulse.b=phase==2 ? 255 : 0;
    }
    testGrips(now,pulse);
    if (ble.radio) ble.send(pulse);
    else if (game.sony.hid && game.sony.send(pulse,lights || testLights,triggers && !testLights,*engine,
                                      speaker && !testLights && !testJoy,basic || testLights || testJoy,speakerLevel*.01f))
      game.failed=false;
    else game.send(pulse,lights || testLights,triggers && !testLights,false);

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
      rack.poll();
      if(ble.radio) {
        SDL_PumpEvents();
        SDL_FlushEvents(SDL_EVENT_FIRST, SDL_EVENT_LAST);
      }
      if(!finish)tick();
      if (IsWindowVisible(window) && GetTickCount64() - redraw >= 32) {
        std::lock_guard<std::recursive_mutex> guard(state);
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
    case WM_APP + 5:
      if(panel && w==2)panel->send(english?L"notice|Connect a controller to test the grips":L"notice|请连接手柄再测试握把");
      else if(panel)panel->send(w?(english?L"notice|Connect a DualSense to test the light bar":L"notice|请连接 DualSense 再测试灯条"):
                            (english?L"notice|Audio decoding failed":L"notice|音频解码失败"));
      return 0;
    case WM_APP + 6:
      stopPump();reset();return 0;
    case WM_APP + 4:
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
        if (cmd == 1){
          std::lock_guard<std::recursive_mutex> guard(state);
          toggle();
        }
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
      if(classicGuide && !uiSmoke)hd_classic_pair(0,window);
      if (tray.hWnd)
        ShowWindow(window, SW_HIDE);
      else
        DestroyWindow(window);
      return 0;
    case WM_DESTROY:
      if(classicGuide && !uiSmoke)hd_classic_pair(0,window);
      stopPump();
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
  // Only the interactive installer creates this opt-in marker. Never
  // request elevation or change an endpoint during normal application launch.
  int run(HINSTANCE instance, bool smoke, bool checkUI) {
    uiSmoke = checkUI;
#ifndef HAPTIDECK_RELEASE
    if (!smoke && !checkUI) rack.start();
#endif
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
#ifdef HAPTIDECK_QA
    if (smoke) {
      deck::OutputEvents notice;
      notice.OnDefaultDeviceChanged(eCapture,eConsole,L"microphone");
      notice.OnDefaultDeviceChanged(eRender,eCommunications,L"chat");
      if(notice.take())return 31;
      notice.OnDefaultDeviceChanged(eRender,eConsole,L"test");
      notice.OnDeviceAdded(L"test");
      if(!notice.take() || notice.take())return 32;
      if(!outputWatch.start())return 33;
      game.virtualOnly=true;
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
      if(game.classicMask()!=3)return 15;
      auto survivor=game.peer;
      SDL_DetachVirtualJoystick(lid);
      game.poll();
      if(game.pad!=survivor || game.classicMask()!=2)return 16;
      game.send(test, false, false);
      if (!game.pad || game.peer || r.bytes != test.nintendo(true))
        return 12;
      pad.product_id=0x2006;
      pad.name="Virtual Joy-Con L";
      pad.userdata=&l;
      lid=SDL_AttachVirtualJoystick(&pad);
      game.retry=0;
      game.poll();
      if(!lid || game.pad!=survivor || game.classicMask()!=3)return 17;
      SDL_DetachVirtualJoystick(lid);
      game.poll();
      if(game.pad!=survivor || game.classicMask()!=2)return 18;
      game.close();
      SDL_DetachVirtualJoystick(rid);
      pad.userdata=&r;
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
#endif
    wchar_t stored[1024] = {};
    DWORD bytes = sizeof(stored);
    setLanguage(0);
    if (!uiSmoke &&
        RegGetValueW(HKEY_CURRENT_USER, L"Software\\HaptiDeck", L"Panel",
                     RRF_RT_REG_SZ, nullptr, stored, &bytes) == ERROR_SUCCESS)
      {std::lock_guard<std::recursive_mutex> guard(state);configure(stored, false);}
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
    // WM_TIMER is normally rounded to a 15.6 ms Windows timer tick.
    // Use a local clock only while a DualSense is driving system audio.
    HANDLE clock=uiSmoke?nullptr:CreateWaitableTimerExW(nullptr,nullptr,2,TIMER_ALL_ACCESS);
    bool armed=false;
    for(;;){
      bool fast=clock && !finish && on && game.input && !profile.pad &&
                !track.stream && monitor.source.empty() && rack.canSend();
      if(fast && !armed){
        LARGE_INTEGER start{};start.QuadPart=-40000;
        armed=SetWaitableTimer(clock,&start,4,nullptr,nullptr,FALSE)!=0;
      }else if(!fast && armed){CancelWaitableTimer(clock);armed=false;}
      if(armed){
        auto result=MsgWaitForMultipleObjectsEx(1,&clock,INFINITE,QS_ALLINPUT,MWMO_INPUTAVAILABLE);
        if(result==WAIT_OBJECT_0)tick();
        if(result==WAIT_FAILED){CloseHandle(clock);clock=nullptr;armed=false;continue;}
        if(!PeekMessageW(&m,nullptr,0,0,PM_REMOVE))continue;
        if(m.message==WM_QUIT)break;
      }else if(GetMessageW(&m,nullptr,0,0)<=0)break;
      TranslateMessage(&m);
      DispatchMessageW(&m);
    }
    if(clock)CloseHandle(clock);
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
#ifdef HAPTIDECK_QA
    result = app.run(instance, wcscmp(args, L"--smoke") == 0,
                     wcscmp(args, L"--ui-smoke") == 0);
#else
    result = app.run(instance,false,false);
#endif
  }
  SDL_Quit();
  CoUninitialize();
  return result;
}
