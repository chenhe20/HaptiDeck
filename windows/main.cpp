#define NOMINMAX
#define WIN32_LEAN_AND_MEAN
#include "../portable/Player.hpp"
#include "Loopback.hpp"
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
        return product == 0x2006 || product == 0x2007 || product == 0x2009 ? product : 0;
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
        // SDL HIDAPI pads the common packet and owns each device's sequence counter.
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
        if (SDL_GetGamepadType(pad) == SDL_GAMEPAD_TYPE_PS5 && SDL_GetGamepadVendor(pad) == 0x054c) {
            auto bytes = p.effects(light, triggers, release);
            if (SDL_SendGamepadEffect(pad, bytes.data(), int(bytes.size()))) {
                failed = false;
                return;
            }
        }
        failed = !SDL_RumbleGamepad(pad, release ? 0 : p.low * 257, release ? 0 : p.high * 257, 70);
        if (SDL_GetBooleanProperty(SDL_GetGamepadProperties(pad), SDL_PROP_GAMEPAD_CAP_RGB_LED_BOOLEAN,
                                   false))
            SDL_SetGamepadLED(pad, light && !release ? p.r : 0, light && !release ? p.g : 0,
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
        for(auto &w:wrists)w={};
    }
    ~Controller() { close(); }
    void poll() {
        SDL_Event e;
        const int mapping[] = {1, 2, 0, 3, 12, 16, 13, 14, 15, 8, 9, 4, 6, 7, 5, 18, -1, -1, -1, -1, 17};
        while (SDL_PollEvent(&e)) {
            if (e.type == SDL_EVENT_GAMEPAD_ADDED)
                retry = 0;
            if (pad && e.type == SDL_EVENT_GAMEPAD_BUTTON_DOWN &&
                (e.gbutton.which == SDL_GetGamepadID(pad) ||
                 (peer && e.gbutton.which == SDL_GetGamepadID(peer))) &&
                e.gbutton.button < std::size(mapping) && mapping[e.gbutton.button] >= 0)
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
            for (int i = 0; i < n && !pad; i++)
                pad = SDL_OpenGamepad(ids[i]);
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
                    SDL_GetGamepadProductForID(ids[i]) == (kind(pad) == 0x2006 ? 0x2007 : 0x2006))
                    peer = SDL_OpenGamepad(ids[i]);
            }
            SDL_free(ids);
        }
        auto motion=[&](SDL_Gamepad* device){
            if(!kind(device) || !SDL_GamepadHasSensor(device,SDL_SENSOR_GYRO))return;
            if(!SDL_GamepadSensorEnabled(device,SDL_SENSOR_GYRO)){
                SDL_SetGamepadSensorEnabled(device,SDL_SENSOR_GYRO,true);
                SDL_SetGamepadSensorEnabled(device,SDL_SENSOR_ACCEL,true);
            }
            float v[3],a[3];
            if(!SDL_GetGamepadSensorData(device,SDL_SENSOR_GYRO,v,3))return;
            auto norm=[](float* x){return std::sqrt(x[0]*x[0]+x[1]*x[1]+x[2]*x[2]);};
            float g=SDL_GetGamepadSensorData(device,SDL_SENSOR_ACCEL,a,3) ? norm(a)/9.80665f : 1;
            int lane=kind(device)==0x2006 ? Left : kind(device)==0x2007 ? Right : Pro;
            float power=wrists[lane].read(norm(v)*57.29578f,g,GetTickCount64()*.001);
            if(lane!=Right)c.hitL=std::max(c.hitL,power);
            if(lane!=Left)c.hitR=std::max(c.hitR,power);
        };
        motion(pad); motion(peer);
        c.held = 0;
        for (unsigned i = 0; i < std::size(mapping); i++)
            if (mapping[i] >= 0 && (SDL_GetGamepadButton(pad, SDL_GamepadButton(i)) ||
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
        if (!WideCharToMultiByte(CP_UTF8, 0, path, -1, file, sizeof(file), nullptr, nullptr))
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
        bool ok = in.freq >= 8000 && in.channels && SDL_ConvertAudioSamples(&in, src, n, &out, &pcm, &size);
        SDL_free(src);
        if (!ok || size < 8 ||
            !(stream =
                  SDL_OpenAudioDeviceStream(SDL_AUDIO_DEVICE_DEFAULT_PLAYBACK, &out, nullptr, nullptr)) ||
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
constexpr COLORREF mint = RGB(169, 199, 255), bg = RGB(13, 17, 23), pale = RGB(238, 244, 248),
                   muted = RGB(154, 166, 182), card = RGB(27, 34, 43);
struct App {
    HWND window = nullptr;
    NOTIFYICONDATAW tray{};
    UINT restore = RegisterWindowMessageW(L"TaskbarCreated");
    Loopback capture;
    Track track;
    Controller game;
    SwitchRadio ble;
    void send(Pulse p={},bool release=true){
        if(ble.radio)ble.send(p);
        else game.send(p,lights,triggers,release);
    }
    void choose(){
        HMENU m=CreatePopupMenu();
        AppendMenuW(m,ble.radio?0:MF_CHECKED,1,L"系统手柄 · Switch Pro / Joy-Con / DualSense");
        AppendMenuW(m,ble.radio && !ble.pro?MF_CHECKED:0,2,L"Joy-Con 2 · 长按内侧 SYNC");
        AppendMenuW(m,ble.radio && ble.pro?MF_CHECKED:0,3,L"Switch 2 Pro · 长按顶部 SYNC");
        POINT pt;GetCursorPos(&pt);
        int id=TrackPopupMenu(m,TPM_RETURNCMD,pt.x,pt.y,0,window,nullptr);
        DestroyMenu(m);
        if(!id)return;
        reset();game.close();ble.stop();
        if(id>1)ble.start(id==3);
    }
    std::unique_ptr<Player> engine;
    std::vector<float> in, out;
    Pulse pulse;
    int rate = 0;
    float level = .8f;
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
                MessageBoxW(window, L"请使用 96 MB 内的 PCM WAV 文件。", L"无法播放", MB_OK);
        }
    }
    void tick() {
        auto now = GetTickCount64();
        if(ble.radio) {
            SDL_PumpEvents();
            SDL_FlushEvents(SDL_EVENT_FIRST,SDL_EVENT_LAST);
        } else game.poll();
        if (!on) {
            game.c.taps = 0;game.c.hitL=game.c.hitR=0;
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
        // A delayed WM_TIMER may drain several packets. Keep the newest 20 ms for live output.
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
        if(ble.radio)game.c=ble.poll(now*.001);
        out.resize(in.size());
        for (int i = 0, n = int(in.size()) / 2; i < n;) {
            int len = std::min(n - i, rate / 50);
            pulse = engine->tick(in.data() + i * 2, track.stream ? out.data() + i * 2 : nullptr, len, level,
                                 game.c);
            game.c.taps = 0;game.c.hitL=game.c.hitR=0;
            i += len;
        }
        if (track.stream && !SDL_PutAudioStreamData(track.stream, out.data(), int(out.size() * 4))) {
            track.close();
            reset();
            return;
        }
        send(pulse,false);
        std::rotate(history.begin(), history.begin() + 1, history.end());
        history.back() = pulse.wave;
    }
    void paint() {
        PAINTSTRUCT ps;
        auto dc = BeginPaint(window, &ps);
        auto h = CreateCompatibleDC(dc);
        auto bitmap = CreateCompatibleBitmap(dc, 390, 440);
        auto prev = SelectObject(h, bitmap);
        SetBkMode(h, TRANSPARENT);
        auto rect = [&](int x, int y, int w, int height, COLORREF color, int r = 10) {
            auto brush = CreateSolidBrush(color);
            auto old = SelectObject(h, brush);
            auto pen = SelectObject(h, GetStockObject(NULL_PEN));
            RoundRect(h, x, y, x + w, y + height, r, r);
            SelectObject(h, pen);
            SelectObject(h, old);
            DeleteObject(brush);
        };
        auto label = [&](int x, int y, int w, std::wstring text, int size, COLORREF color, int bold = 500) {
            auto font = CreateFontW(-size, 0, 0, 0, bold, FALSE, FALSE, FALSE, DEFAULT_CHARSET, 0, 0,
                                    CLEARTYPE_QUALITY, 0, L"Microsoft YaHei UI");
            auto old = SelectObject(h, font);
            SetTextColor(h, color);
            RECT rc{x, y, x + w, y + size + 11};
            DrawTextW(h, text.c_str(), -1, &rc, DT_SINGLELINE | DT_END_ELLIPSIS | DT_NOPREFIX);
            SelectObject(h, old);
            DeleteObject(font);
        };
        auto sw = [&](int y, bool yes) {
            rect(318, y, 48, 26, yes ? mint : muted, 26);
            rect(321 + (yes ? 22 : 0), y + 3, 20, 20, bg, 20);
        };
        rect(0, 0, 390, 440, bg, 0);
        label(24, 17, 198, L"HaptiDeck", 27, pale, 750);
        rect(221,21,78,32,card,12);
        label(235,25,65,L"手柄 ▾",15,mint);
        sw(24, on);
        label(24, 59, 340,
              !on           ? L"已暂停"
              : !rate       ? L"等待音频设备"
              : ble.radio   ? ble.label()
              : !game.pad   ? L"等待手柄连接"
              : game.failed ? L"手柄震动不可用"
                            : game.label(),
              14, muted);
        rect(23, 96, 344, 134, card, 24);
        for (int i = 0; i < 104; i++) {
            int v = int(39 * sqrtf(std::min(1.f, history[i])));
            rect(40 + i * 3, 149 - v, 2, 2 * v + 2, mint, 2);
        }
        label(39, 194, 147, track.stream ? L"WAV  /  DJ" : L"系统声音", 14, pale);
        label(231, 194, 133, L"相位  " + std::to_wstring(int(pulse.phase * 100)) + L"%", 14, muted);
        label(24, 250, 78, L"强度", 16, pale);
        rect(97, 258, 263, 6, card);
        rect(97, 258, int(263 * level), 6, mint);
        rect(90 + int(263 * level), 253, 16, 16, mint, 16);
        if (ble.radio || Controller::kind(game.pad)) {
            label(24, 293, 326, L"HD 震动", 16, pale);
            label(24, 337, 326, ble.radio ? (ble.pro ? L"Switch 2 Pro · 蓝牙" : L"Joy-Con 2 · 蓝牙") : game.single() && !game.peer ? L"单只 · 合并左右声道" : L"左右独立", 16, mint);
        } else {
            label(24, 293, 200, L"灯光", 16, pale);
            sw(292, lights);
            label(24, 337, 240, L"自适应扳机", 16, pale);
            sw(335, triggers);
        }
        rect(22, 383, 345, 40, card, 16);
        label(39, 392, 315, track.stream ? L"返回系统声音" : L"打开 WAV 演奏", 15, mint);
        BitBlt(dc, 0, 0, 390, 440, h, 0, 0, SRCCOPY);
        SelectObject(h, prev);
        DeleteObject(bitmap);
        DeleteDC(h);
        EndPaint(window, &ps);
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
            tick();
            if (IsWindowVisible(window) && GetTickCount64() - redraw >= 32) {
                InvalidateRect(window, nullptr, FALSE);
                redraw = GetTickCount64();
            }
            return 0;
        case WM_PAINT:
            paint();
            return 0;
        case WM_LBUTTONDOWN: {
            int y = GET_Y_LPARAM(l), x = GET_X_LPARAM(l);
            if(y<61 && x>=218 && x<=300) {choose();return 0;}
            if (y < 61 && x > 300)
                toggle();
            if (!ble.radio && !Controller::kind(game.pad) && y >= 280 && y < 325)
                lights = !lights;
            if (!ble.radio && !Controller::kind(game.pad) && y >= 325 && y < 371)
                triggers = !triggers;
            if (y >= 383 && y < 425)
                file();
            if (y >= 240 && y <= 279 && x >= 87) {
                SetCapture(window);
                level = std::clamp((x - 97) / 263.f, 0.f, 1.f);
            }
            return 0;
        }
        case WM_MOUSEMOVE:
            if (GetCapture() == window)
                level = std::clamp((GET_X_LPARAM(l) - 97) / 263.f, 0.f, 1.f);
            return 0;
        case WM_LBUTTONUP:
            ReleaseCapture();
            return 0;
        case WM_APP + 1:
            if (l == WM_LBUTTONUP)
                show();
            if (l == WM_RBUTTONUP) {
                HMENU menu = CreatePopupMenu();
                AppendMenuW(menu, 0, 1, on ? L"暂停" : L"开启");
                AppendMenuW(menu, 0, 2, L"退出");
                POINT p;
                GetCursorPos(&p);
                SetForegroundWindow(window);
                int cmd = TrackPopupMenu(menu, TPM_RETURNCMD, p.x, p.y, 0, window, nullptr);
                DestroyMenu(menu);
                if (cmd == 1)
                    toggle();
                if (cmd == 2)
                    DestroyWindow(window);
            }
            return 0;
        case WM_CLOSE:
            if (tray.hWnd)
                ShowWindow(window, SW_HIDE);
            else
                DestroyWindow(window);
            return 0;
        case WM_DESTROY:
            Shell_NotifyIconW(NIM_DELETE, &tray);
            PostQuitMessage(0);
            return 0;
        default:
            return DefWindowProcW(window, msg, w, l);
        }
    }
    int run(HINSTANCE instance, bool smoke) {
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
        RECT rc{0, 0, 390, 440};
        AdjustWindowRect(&rc, style, FALSE);
        if (!CreateWindowW(cls.lpszClassName, L"HaptiDeck", style, CW_USEDEFAULT, CW_USEDEFAULT,
                           rc.right - rc.left, rc.bottom - rc.top, nullptr, nullptr, instance, this))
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
            bool ok = engine && track.stream && *std::max_element(history.begin(), history.end()) > .001f;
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
            if (!rid || !game.peer || r.bytes != test.nintendo() || l.bytes != r.bytes)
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
            auto pro = SDL_AttachVirtualJoystick(&pad);
            game.poll();
            game.send(test, false, false);
            if (!pro || Controller::kind(game.pad) != 0x2009 || r.bytes != test.nintendo())
                return 13;
            game.close();
            SDL_DetachVirtualJoystick(pro);
            if (r.bytes != Pulse{}.nintendo())
                return 14;
            return 0;
        }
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
        SetTimer(window, 1, 12, nullptr);
        MSG m{};
        while (GetMessageW(&m, nullptr, 0, 0) > 0) {
            TranslateMessage(&m);
            DispatchMessageW(&m);
        }
        return 0;
    }
};
int WINAPI wWinMain(HINSTANCE instance, HINSTANCE, PWSTR args, int) {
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
        result = app.run(instance, wcscmp(args, L"--smoke") == 0);
    }
    SDL_Quit();
    CoUninitialize();
    return result;
}
