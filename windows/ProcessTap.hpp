#pragma once
#include <atomic>
#include <mmdeviceapi.h>
#include <wrl/client.h>

// Binary layout of AUDIOCLIENT_ACTIVATION_PARAMS for SDKs predating 20348.
// The process tree exclusion keeps our own DJ return out of the next block.
class ProcessTap final : public IActivateAudioInterfaceCompletionHandler {
    std::atomic<ULONG> refs{1};
    struct { DWORD type, pid, exclude; } args{1, GetCurrentProcessId(), 1};
    Microsoft::WRL::ComPtr<IAudioClient> client;
    std::atomic<bool> done{false};
public:
    HRESULT STDMETHODCALLTYPE QueryInterface(REFIID riid,void **out) override {
        if (!out) return E_POINTER;
        *out=nullptr;
        if (riid!=IID_IUnknown && riid!=__uuidof(IActivateAudioInterfaceCompletionHandler)
            && riid!=__uuidof(IAgileObject)) return E_NOINTERFACE;
        *out=static_cast<IActivateAudioInterfaceCompletionHandler*>(this);
        AddRef();
        return S_OK;
    }
    ULONG STDMETHODCALLTYPE AddRef() override { return ++refs; }
    ULONG STDMETHODCALLTYPE Release() override {
        ULONG n=--refs;
        if (!n) delete this;
        return n;
    }
    HRESULT STDMETHODCALLTYPE ActivateCompleted(IActivateAudioInterfaceAsyncOperation *op) override {
        Microsoft::WRL::ComPtr<IUnknown> result;
        HRESULT hr=E_FAIL;
        if (SUCCEEDED(op->GetActivateResult(&hr,&result)) && SUCCEEDED(hr) && result)
            result.As(&client);
        done.store(true);
        return S_OK;
    }
    bool begin() {
        PROPVARIANT v{};
        v.vt=VT_BLOB;
        v.blob.cbSize=sizeof(args);
        v.blob.pBlobData=reinterpret_cast<BYTE*>(&args);
        Microsoft::WRL::ComPtr<IActivateAudioInterfaceAsyncOperation> op;
        return SUCCEEDED(ActivateAudioInterfaceAsync(L"VAD\\Process_Loopback",__uuidof(IAudioClient),
                                                    &v,this,&op));
    }
    bool ready() const { return done.load(); }
    IAudioClient* get() const { return ready() ? client.Get() : nullptr; }
};
