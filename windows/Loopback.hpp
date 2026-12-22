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

// COM and capture polling live on the same apartment. A changed default
// endpoint invalidates the engine sample rate and discards stale audio.
class Loopback {
    template <class T> using Ptr = Microsoft::WRL::ComPtr<T>;
    Ptr<IMMDeviceEnumerator> devices;
    Ptr<IAudioClient> client;
    Ptr<IAudioCaptureClient> capture;
    std::wstring id;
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
    int rate = 0;
    void stop() {
        if (client)
            client->Stop();
        capture.Reset();
        client.Reset();
        rate = 0;
    }
    ~Loopback() { stop(); }
    bool ensure() {
        if (!devices && FAILED(CoCreateInstance(__uuidof(MMDeviceEnumerator), nullptr, CLSCTX_ALL,
                                                IID_PPV_ARGS(&devices))))
            return false;
        Ptr<IMMDevice> device;
        if (FAILED(devices->GetDefaultAudioEndpoint(eRender, eConsole, &device))) {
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
        id = next;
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
            if (result == AUDCLNT_S_BUFFER_EMPTY)
                return true;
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
        return true;
    }
};
