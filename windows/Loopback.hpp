#pragma once
#include <audioclient.h>
#include <cstring>
#include <ks.h>
#include <ksmedia.h>
#include <mmdeviceapi.h>
#include <string>
#include <vector>
#include <windows.h>
#include <wrl/client.h>
#include <endpointvolume.h>

// Some MinGW-w64 headers only forward-declare this Core Audio interface.
// Match the Windows SDK vtable and IID for IMMDevice::Activate.
#if defined(__MINGW32__) && !defined(__IAudioMeterInformation_INTERFACE_DEFINED__)
#define __IAudioMeterInformation_INTERFACE_DEFINED__
struct IAudioMeterInformation : IUnknown {
    virtual HRESULT STDMETHODCALLTYPE GetPeakValue(float*) = 0;
    virtual HRESULT STDMETHODCALLTYPE GetMeteringChannelCount(UINT*) = 0;
    virtual HRESULT STDMETHODCALLTYPE GetChannelsPeakValues(UINT, float*) = 0;
    virtual HRESULT STDMETHODCALLTYPE QueryHardwareSupport(DWORD*) = 0;
};
__CRT_UUID_DECL(IAudioMeterInformation, 0xc02216f6, 0x8c67, 0x4b5b,
                0x9d, 0x00, 0xd0, 0x08, 0xe7, 0x3e, 0x00, 0x64)
#endif
#include <algorithm>
#include <cmath>
#include "ProcessTap.hpp"

// COM and capture polling live on the same apartment. A changed default
// endpoint invalidates the engine sample rate and discards stale audio.
class Loopback {
    template <class T> using Ptr = Microsoft::WRL::ComPtr<T>;
    Ptr<IMMDeviceEnumerator> devices;
    Ptr<IAudioClient> client;
    Ptr<IAudioCaptureClient> capture;
    Ptr<ProcessTap> tap;
    Ptr<IAudioEndpointVolume> volume;
    Ptr<IAudioMeterInformation> meter;
    bool attempted = false;
    ULONGLONG deadline = 0;
    std::wstring id;
    bool startTap() {
        client = tap->get();
        tap.Reset();
        if (!client) return false;
        WAVEFORMATEX format{WAVE_FORMAT_IEEE_FLOAT,2,48000,384000,8,32,0};
        if (FAILED(client->Initialize(AUDCLNT_SHAREMODE_SHARED, AUDCLNT_STREAMFLAGS_LOOPBACK |
                                      AUDCLNT_STREAMFLAGS_AUTOCONVERTPCM, 1500000,0,&format,nullptr)) ||
            FAILED(client->GetService(IID_PPV_ARGS(&capture))) || FAILED(client->Start())) {
            stop();
            return false;
        }
        width=4; channels=2; step=8; floating=true; rate=48000;
        isolated=true;
        return true;
    }
    // Some endpoint drivers apply software master gain before loopback.
    // Match the independent endpoint meter, never amplify a quiet passage
    // solely because its samples are small. No changes to device volume.
    void compensate(std::vector<float>& pcm) {
        if (isolated || !volume || !meter || pcm.empty()) return;
        float db=0, reference=0, peak=0;
        BOOL mute=FALSE;
        if (FAILED(volume->GetMute(&mute)) || mute ||
            FAILED(volume->GetMasterVolumeLevel(&db)) || db>=-1 ||
            FAILED(meter->GetPeakValue(&reference)) || reference<.0001f) return;
        for (float x:pcm) peak=std::max(peak,std::abs(x));
        if (peak<1e-8f) return;
        float gain=std::min(4096.f,std::pow(10.f,-db/20));
        if (peak*std::sqrt(gain)>reference) return;
        gain=std::min(gain,1.f/peak);
        for (auto &x:pcm) x*=gain;
    }
    int width = 0, step = 0, channels = 0;
    bool floating = false;
    float sample(const BYTE *p) {
        if (floating) {
            float v;
            memcpy(&v, p, 4);
            return std::isfinite(v) ? v : 0;
        }
        if (width == 1)
            return (*p - 128) / 128.f;
        int32_t value = 0;
        memcpy(reinterpret_cast<BYTE *>(&value) + 4 - width, p, width);
        return value / 2147483648.f;
    }

  public:
    bool isolated = false;
    int rate = 0;
    void stop() {
        if (client)
            client->Stop();
        capture.Reset();
        client.Reset();
        tap.Reset();
        volume.Reset();
        meter.Reset();
        isolated=false;
        attempted=false;
        rate = 0;
    }
    ~Loopback() { stop(); }
    bool ensure(bool allowTap=true,const std::wstring& source={}) {
        if (isolated) return true;
        if (allowTap && !attempted) {
            attempted=true;
            deadline=GetTickCount64()+2000;
            tap.Attach(new ProcessTap());
            if (!tap->begin()) tap.Reset();
        }
        if (tap) {
            if (!tap->ready() && GetTickCount64()<deadline) return true;
            if (startTap()) return true;
        }
        if (!devices && FAILED(CoCreateInstance(__uuidof(MMDeviceEnumerator), nullptr, CLSCTX_ALL,
                                                IID_PPV_ARGS(&devices))))
            return false;
        Ptr<IMMDevice> device;
        if (FAILED(source.empty() ? devices->GetDefaultAudioEndpoint(eRender, eConsole, &device)
                                  : devices->GetDevice(source.c_str(),&device))) {
            stop();
            return false;
        }
        LPWSTR uid = nullptr;
        if (FAILED(device->GetId(&uid)))
            return false;
        std::wstring next(uid);
        CoTaskMemFree(uid);
        if (client && rate && next == id)
            return true;
        stop();
        attempted=true;
        id = next;
        // Never compensate a stream that will be sent to speakers.
        if (source.empty()) device->Activate(__uuidof(IAudioEndpointVolume), CLSCTX_ALL, nullptr,
                         (void**)volume.GetAddressOf());
        device->Activate(__uuidof(IAudioMeterInformation), CLSCTX_ALL, nullptr,
                         (void**)meter.GetAddressOf());
        if (FAILED(device->Activate(__uuidof(IAudioClient), CLSCTX_ALL, nullptr,
                                    (void **)client.GetAddressOf())))
            return false;
        WAVEFORMATEX *f = nullptr;
        if (FAILED(client->GetMixFormat(&f)))
            return false;
        int tag = f->wFormatTag;
        if (tag == WAVE_FORMAT_EXTENSIBLE && f->cbSize >= 22) {
            const GUID &fmt = reinterpret_cast<WAVEFORMATEXTENSIBLE *>(f)->SubFormat;
            if (fmt == KSDATAFORMAT_SUBTYPE_IEEE_FLOAT)
                tag = WAVE_FORMAT_IEEE_FLOAT;
            if (fmt == KSDATAFORMAT_SUBTYPE_PCM)
                tag = WAVE_FORMAT_PCM;
        }
        floating = tag == WAVE_FORMAT_IEEE_FLOAT;
        width = f->wBitsPerSample / 8;
        channels = f->nChannels;
        step = f->nBlockAlign;
        int sr = f->nSamplesPerSec;
        bool ok = channels > 0 && step >= channels * width && sr >= 8000 && sr <= 384000 &&
                  ((floating && width == 4) || (tag == WAVE_FORMAT_PCM && width >= 1 && width <= 4)) &&
                  SUCCEEDED(client->Initialize(AUDCLNT_SHAREMODE_SHARED, AUDCLNT_STREAMFLAGS_LOOPBACK,
                                               1500000, 0, f, nullptr));
        CoTaskMemFree(f);
        if (!ok || FAILED(client->GetService(IID_PPV_ARGS(&capture))) || FAILED(client->Start())) {
            stop();
            return false;
        }
        rate = sr;
        return true;
    }
    bool read(std::vector<float> &pcm) {
        pcm.clear();
        if (!rate)
            return false;
        for (int i = 0; i < 20; i++) {
            BYTE *data = nullptr;
            UINT32 n = 0;
            DWORD flags = 0;
            auto result = capture->GetBuffer(&data, &n, &flags, nullptr, nullptr);
            if (result == AUDCLNT_S_BUFFER_EMPTY || (SUCCEEDED(result) && !n))
                break;
            if (FAILED(result)) {
                stop();
                return false;
            }
            auto start = pcm.size();
            pcm.resize(start + 2 * n, 0.f);
            if (!(flags & AUDCLNT_BUFFERFLAGS_SILENT) && data) {
                for (unsigned j = 0; j < n; j++, data += step) {
                    pcm[start + 2 * j] = sample(data);
                    pcm[start + 2 * j + 1] = sample(data + (channels > 1 ? width : 0));
                }
            }
            if (FAILED(capture->ReleaseBuffer(n))) {
                stop();
                return false;
            }
        }
        compensate(pcm);
        return true;
    }
};
