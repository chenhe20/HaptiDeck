#include "DeckEffect.hpp"
#pragma comment(linker, "/EXPORT:DllGetClassObject,PRIVATE")
#pragma comment(linker, "/EXPORT:DllCanUnloadNow,PRIVATE")

namespace deck {
class Factory final : public IClassFactory {
  std::atomic<ULONG> refs{1};
public:
  Factory(){++objects;}
  ~Factory(){--objects;}
  HRESULT STDMETHODCALLTYPE QueryInterface(REFIID id,void** out) override {
    if(!out)return E_POINTER;
    *out=nullptr;
    if(id!=IID_IUnknown && id!=IID_IClassFactory)return E_NOINTERFACE;
    *out=static_cast<IClassFactory*>(this);AddRef();return S_OK;
  }
  ULONG STDMETHODCALLTYPE AddRef() override{return ++refs;}
  ULONG STDMETHODCALLTYPE Release() override{
    auto n=--refs;if(!n)delete this;return n;
  }
  HRESULT STDMETHODCALLTYPE LockServer(BOOL lock) override{
    objects+=lock?1:-1;return S_OK;
  }
  HRESULT STDMETHODCALLTYPE CreateInstance(IUnknown* outer,REFIID id,void** out) override{
    if(!out)return E_POINTER;
    *out=nullptr;
    if(outer)return CLASS_E_NOAGGREGATION;
    Effect* e=nullptr;
    try {e=new Effect;} catch(...) {return E_OUTOFMEMORY;}
    auto hr=e->QueryInterface(id,out);e->Release();return hr;
  }
};
}
STDAPI DllCanUnloadNow(){
  return deck::objects.load()==0?S_OK:S_FALSE;
}
STDAPI DllGetClassObject(REFCLSID clsid,REFIID iid,void** out){
  if(!out)return E_POINTER;
  *out=nullptr;
  if(clsid!=deck::effectId)return CLASS_E_CLASSNOTAVAILABLE;
  auto f=new(std::nothrow) deck::Factory;
  if(!f)return E_OUTOFMEMORY;
  auto result=f->QueryInterface(iid,out);f->Release();return result;
}
