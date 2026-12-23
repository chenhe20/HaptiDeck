#include "public.sdk/source/main/pluginfactory.h"
#include "public.sdk/source/vst/vstaudioeffect.h"
#include "public.sdk/source/vst/vsteditcontroller.h"
#include "pluginterfaces/vst/ivstparameterchanges.h"
#include "pluginterfaces/base/ibstream.h"
#include <memory>
#include "Bridge.hpp"

namespace hd {
using namespace Steinberg;
using namespace Steinberg::Vst;
const FUID processorId(0xBE96F4DA,0xD6AC4D76,0x920CD45E,0x8ABB24AD);
const FUID controllerId(0x6F2A8632,0x9CD449CF,0xBC354DAA,0xFEAAB02A);
constexpr ParamID bypassId=1;

class Editor final : public EditController {
public:
  static FUnknown* create(void*){return static_cast<IEditController*>(new Editor);}
  tresult PLUGIN_API initialize(FUnknown* context) override {
    auto r=EditController::initialize(context);
    if(r!=kResultOk)return r;
    parameters.addParameter(STR16("Bypass"),nullptr,1,0,
        ParameterInfo::kCanAutomate|ParameterInfo::kIsBypass,bypassId);
    return kResultOk;
  }
  tresult PLUGIN_API setComponentState(IBStream* state) override {
    unsigned char b=0;
    if(!state || state->read(&b,1,nullptr)!=kResultOk)return kResultFalse;
    return setParamNormalized(bypassId,b?1.:0.);
  }
};

class Processor final : public AudioEffect {
  deck::PluginInput link;
  std::unique_ptr<undertone::Player> player;
  undertone::Controls controls;
  float scratch[2*3840]{};
  unsigned age=0,timeout=0,chunk=0;
  bool bypass=false;
  int channels=2;
public:
  Processor(){setControllerClass(controllerId);}
  static FUnknown* create(void*){return static_cast<IAudioProcessor*>(new Processor);}
  tresult PLUGIN_API initialize(FUnknown* context) override {
    auto r=AudioEffect::initialize(context);
    if(r!=kResultOk)return r;
    addAudioInput(STR16("Input"),SpeakerArr::kStereo);
    addAudioOutput(STR16("Output"),SpeakerArr::kStereo);
    return kResultOk;
  }
  tresult PLUGIN_API setBusArrangements(SpeakerArrangement* in,int32 ni,
                                        SpeakerArrangement* out,int32 no) override {
    if(ni!=1 || no!=1 || !in || !out || *in!=*out)return kResultFalse;
    auto n=SpeakerArr::getChannelCount(*in);
    if(n<1 || n>8 || (n>1 && (*in&SpeakerArr::kStereo)!=SpeakerArr::kStereo))
      return kResultFalse;
    getAudioInput(0)->setArrangement(*in);
    getAudioOutput(0)->setArrangement(*out);
    channels=n;
    return kResultOk;
  }
  tresult PLUGIN_API setupProcessing(ProcessSetup& setup) override {
    if(setup.symbolicSampleSize!=kSample32 || !(setup.sampleRate>=16000 && setup.sampleRate<=192000))
      return kResultFalse;
    return AudioEffect::setupProcessing(setup);
  }
  tresult PLUGIN_API setActive(TBool enabled) override {
    link.close();
    player.reset();
    if(enabled){
      const auto rate=processSetup.sampleRate;
      if(!(rate>=16000 && rate<=192000))return kResultFalse;
      try {player=std::make_unique<undertone::Player>(int(rate));}
      catch(...){return kOutOfMemory;}
      player->renderBpm=140;
      timeout=age=unsigned(.16*rate);
      chunk=unsigned(rate/50);
      controls={};
      link.attach();
    }
    return AudioEffect::setActive(enabled);
  }
  tresult PLUGIN_API getState(IBStream* state) override {
    unsigned char b=bypass;
    return state?state->write(&b,1,nullptr):kInvalidArgument;
  }
  tresult PLUGIN_API setState(IBStream* state) override {
    unsigned char b=0;
    if(!state || state->read(&b,1,nullptr)!=kResultOk)return kResultFalse;
    bypass=b!=0;
    return kResultOk;
  }
  uint32 PLUGIN_API getTailSamples() override {return timeout;}
  tresult PLUGIN_API process(ProcessData& d) override {
    if(auto changes=d.inputParameterChanges){
      for(int32 i=0;i<changes->getParameterCount();i++){
        auto q=changes->getParameterData(i);
        int32 at=0;ParamValue v=0;
        if(q && q->getParameterId()==bypassId && q->getPointCount() &&
           q->getPoint(q->getPointCount()-1,at,v)==kResultOk)bypass=v>=.5;
      }
    }
    if(!d.numSamples || !d.numInputs || !d.numOutputs)return kResultOk;
    if(d.numSamples<0 || !d.inputs || !d.outputs || d.symbolicSampleSize!=kSample32 ||
       d.inputs[0].numChannels!=channels || d.outputs[0].numChannels!=channels)return kInvalidArgument;
    auto src=d.inputs[0].channelBuffers32;
    auto dst=d.outputs[0].channelBuffers32;
    if(!src || !dst)return kInvalidArgument;
    auto silent=d.inputs[0].silenceFlags;
    for(int c=0;c<channels;c++)if(!src[c] || !dst[c])return kInvalidArgument;
    auto& rx=link.rx;
    if(player && rx.p){
      if(rx.receive(controls,player->profile,player->renderBpm))age=0;
      if(!bypass)InterlockedIncrement(&rx.p->heartbeat);
    }
    const bool wet=player && rx.p && !bypass && age<timeout &&
        player->profile.v[undertone::Profile::Volume]>0;
    if(bypass){age=timeout;rx.discard();}
    d.outputs[0].silenceFlags=silent;
    for(int c=wet?std::min(channels,2):0;c<channels;++c){
      if(silent&(1ull<<c))std::fill_n(dst[c],d.numSamples,0.f);
      else if(dst[c]!=src[c])std::copy_n(src[c],d.numSamples,dst[c]);
    }
    if(!wet){controls={};age=timeout;return kResultOk;}
    d.outputs[0].silenceFlags&=~uint64(channels==1?1:3);
    for(int32 offset=0;offset<d.numSamples;){
      auto n=std::min<int32>(chunk,d.numSamples-offset);
      for(int i=0;i<n;++i){
        scratch[2*i]=(silent&1)?0.f:src[0][offset+i];
        scratch[2*i+1]=channels==1?scratch[2*i]:(silent&2)?0.f:src[1][offset+i];
      }
      player->tick(scratch,scratch,n,0,controls);
      if(player->profile.pad==2)rx.publish(player->meter);
      controls.taps=0;
      controls.drag=controls.hitL=controls.hitR=0;
      for(int i=0;i<n;++i){
        float a=scratch[2*i],b=scratch[2*i+1];
        dst[0][offset+i]=(channels==1 && a!=b)?.5f*a+.5f*b:a;
        if(channels>1)dst[1][offset+i]=b;
      }
      age=std::min(timeout,age+unsigned(n));
      offset+=n;
    }
    return kResultOk;
  }
};
}
BEGIN_FACTORY("HaptiDeck","https://github.com/chenhe20/HaptiDeck","",Steinberg::PFactoryInfo::kNoFlags)
DEF_CLASS2(INLINE_UID_FROM_FUID(hd::processorId),Steinberg::PClassInfo::kManyInstances,
           kVstAudioEffectClass,"HaptiDeck",0,"Fx","0.12.0.39",kVstVersionString,hd::Processor::create)
DEF_CLASS2(INLINE_UID_FROM_FUID(hd::controllerId),Steinberg::PClassInfo::kManyInstances,
           kVstComponentControllerClass,"HaptiDeck Controller",0,"","0.12.0.39",kVstVersionString,hd::Editor::create)
END_FACTORY
