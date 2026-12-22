#include "Engine.h"
#include <algorithm>
#include <atomic>
#include <cmath>
using std::clamp;
namespace {
constexpr int cap=8192;
constexpr double tau=6.283185307179586;
// Direct-form II transposed. Coefficients are fixed for the source sample rate.
struct RoomFilter {
    float b0,b1,b2,a1,a2,z1=0,z2=0;
    void init(double rate,double freq,double q,bool high=false){
        double w=tau*freq/rate, c=std::cos(w), a=std::sin(w)/(2*q);
        b0=b2=(high ? 1+c : 1-c)/(2*(1+a)); b1=(high ? -2:2)*b0;
        a1=-2*c/(1+a); a2=(1-a)/(1+a);
    }
    float operator()(float x){
        float y=b0*x+z1;
        z1=b1*x-a1*y+z2; z2=b2*x-a2*y;
        return y;
    }
};
struct LP {
    float k=0, v=0;
    void init(double hz, double rate) { k=1-exp(-tau*hz/rate); }
    float operator()(float x){return v+=k*(x-v);}
};
float follow(float x,float &env,float attack,float release){
    return env+=(x-env)*(x>env ? attack:release);
}
}
struct UTBus {
    // Producer is the audio callback. Only the radio writer moves the read cursor.
    UTFrame samples[cap]{};
    // One peak pair and stereo moments per 5 ms. A second SPSC queue
    // isolates the view from both motor timing and the real-time callback.
    UTPoint trace[512]{},point{};
    std::atomic<unsigned> plotWrite{0},plotRead{0};
    double tracePhase=0;
    std::atomic<unsigned> head{0},tail{0};
    std::atomic<float> level{0.48f},hit{0.85f},body{0.68f};
    std::atomic<float> crisp{.72f},density{.68f};
    float snapHistory[8]{}, snapPeak=0, tickPower=0, candidate=0, candidatePeak=0;
    bool hasEdge=false;
    int tickAge=3000;
    double tickPhase=0, attackPhase=0;
    double rate,phase=0,osc=0,pulse=0;
    LP hp,low1,low2,sub1,sub2,side,edge,hi;
    float fast=0,weight=0,trans=0,volume=0.06f,gate=0,peak=0,top=0,base=0;
    std::atomic<float> spatial{0},gliding{0};
    std::atomic<bool> speaker{false};
    LP lBand,rBand,midLo,midHi;
    RoomFilter roomHP,roomLP1,roomLP2;
    float roomPrevious=0;
    bool primed=false; // consumer only
    float leftEnergy=0,rightEnergy=0,trebleEnergy=0;
    float wet[5]{},reflection[1024]{};
    unsigned wetIndex=0,echoIndex=0;
    double wetPhase=0;
    bool wasSpace=false;
    float hzMemory[5]{},sweep=0;
    int periods=0,slideAge=3000;
    float previous=0,hz=60;
    // 4 ms analysis hops, 32 ms trailing reference; no look-ahead.
    float lowHistory[8]{}, edgeHistory[8]{}, crest=0, edgeCrest=0;
    float recentPeak=.04f, punchLevel=0, color=0, tailLevel=0, load=0;
    int hop=0, cursor=0, age=3000, length=0, cooldown=0;
    LP knock1,knock2;
    int since=0;
    explicit UTBus(double sr):rate(sr){
        lBand.init(330,sr);rBand.init(330,sr);
        roomHP.init(sr,240,.68,true);
        roomLP1.init(sr,2500,.5412);roomLP2.init(sr,2500,1.3066);
        midLo.init(920,sr);midHi.init(4900,sr);
        knock1.init(90,sr);knock2.init(220,sr);
        hp.init(22,sr); low1.init(134,sr);low2.init(134,sr);
        sub1.init(76,sr);sub2.init(76,sr);edge.init(420,sr);hi.init(1700,sr);side.init(150,sr);
    }
    void stage(float l,float r,float mid,bool space){
        const float a=lBand(l),b=rBand(r);
        const float k=1.f/(rate*.021f);
        leftEnergy+=k*(a*a+.08f*l*l-leftEnergy);
        rightEnergy+=k*(b*b+.08f*r*r-rightEnergy);
        const float edge=midHi(mid)-midLo(mid);
        trebleEnergy+=k*(fabsf(edge)-trebleEnergy);
        if(!space)return;
        // Keep a continuous center. Limit the side contribution, remove sub-bass
        // and filter BEFORE decimation, so cymbals cannot dominate the speaker.
        const float mix=mid+.18f*(l-r)*.5f;
        const float dry=roomLP2(roomLP1(roomHP(mix)));
        wetPhase+=15000;
        while(wetPhase>=rate){
            wetPhase-=rate;
            const float u=static_cast<float>(wetPhase/15000);
            const float sample=dry+u*(roomPrevious-dry);
            const float room=.12f*reflection[(echoIndex-283)&1023]+.06f*reflection[(echoIndex-487)&1023];
            reflection[echoIndex]=sample;echoIndex=(echoIndex+1)&1023;
            if(wetIndex<5)wet[wetIndex++]=.46f*std::tanh(1.55f*(sample+room));
        }
        roomPrevious=dry;
    }
    UTFrame render(float low,float sub,float click,float knock,float stereo,float power){
        // 3 kHz timebase. Compare a few ms of attack against the local musical bed.
        float amp=fabsf(low),snap=fabsf(click);
        follow(amp,volume,.00065f,.000065f);
        float gain=clamp(.32f/(.018f+volume),1.0f,12.0f);
        follow(amp,fast,.14f,.018f);
        follow(fabsf(sub),weight,.028f,.008f);
        follow(snap,top,.22f,.03f);follow(snap,base,.006f,.004f);
        follow(amp>.0013f || fast>.002f ? 1.f:0.f,gate,.08f,.026f);
        crest=std::max(crest,amp);
        edgeCrest=std::max(edgeCrest,fabsf(knock));
        snapPeak=std::max(snapPeak,snap);
        if(tickAge<3000)++tickAge;
        if(age<3000)++age;
        if(cooldown>0)--cooldown;
        if(++hop==12) {
            hop=0;
            const float floor=*std::max_element(lowHistory,lowHistory+8);
            const float edgeFloor=*std::max_element(edgeHistory,edgeHistory+8);
            const float scale=std::max(.026f,volume);
            const float rise=(crest-1.16f*floor)/scale;
            const float knockRise=(edgeCrest-1.28f*edgeFloor)/scale;
            const float clickRise=std::max(0.f,top-1.48f*base)/scale;
            // An attack on an existing note can have little change in sub-bass.
            // Require a simultaneous bass component so consonants and hats stay quiet.
            const bool bassPresent=crest>.006f && crest>.42f*top && crest>.26f*scale;
            const float novelty=std::max(rise,knockRise*1.34f);
            const float detail=density.load(std::memory_order_relaxed);
            const float threshold=(.36f-.19f*detail)+.85f*load;
            const bool attack=bassPresent && (rise>threshold ||
                (knockRise>threshold*.78f && (clickRise>.055f || rise>.08f)));
            recentPeak=std::max(crest,recentPeak*.997f);
            float relative=clamp(crest/std::max(.024f,recentPeak),0.f,1.f);
            float dynamics=clamp(.36f*novelty+.19f*crest/scale+.09f*clickRise,0.f,1.f);
            dynamics*=.19f+.81f*relative;
            // Consolidate the first few ms into the same event. Never sustain a motor
            // from the continuous input RMS.
            if((attack && cooldown==0) || (age<42 && bassPresent)) {
                if(cooldown==0) {
                    age=0;punchLevel=tailLevel=0;pulse=attackPhase=0;tickAge=3000;
                    color=clamp(1.9f*edgeCrest/(crest+.006f),0.f,1.f);
                }
                punchLevel=std::max(punchLevel,clamp(.12f+.88f*dynamics,0.f,1.f));
                tailLevel=std::max(tailLevel,relative*clamp(crest/(1.6f*scale),0.f,1.f));
                const int gapMs=110-int(85*detail);
                length=int(94*3*(.52f+.48f*punchLevel));
                cooldown=std::max(0,length+gapMs*3-age);
            }
            // A separate, short higher-pitched strike for a broadband attack between kicks.
            // A sustained vocal, steady tone or bright hi-hat alone lacks both edges.
            const float prior=*std::max_element(snapHistory,snapHistory+8);
            const float snapDelta=snapPeak-prior*(2.0f-.76f*detail);
            const bool doubleEdge=edgeCrest>edgeFloor*1.17f+.002f &&
                edgeCrest>.085f*snapPeak && snapPeak>.32f*edgeCrest;
            const int tickGap=3*int(260-145*detail);
            // Mid and upper bands can peak one hop apart. Requiring a second hop
            // rejects the single click at a hard mute without delaying the bass path.
            if(detail>.01f && candidate>0 &&
               (hasEdge || doubleEdge) && snapPeak>candidatePeak*.32f && edgeCrest>snapPeak*.18f &&
               age>length+114 && tickAge>tickGap && load<.46f) {
                tickAge=0;tickPhase=0;
                tickPower=clamp(candidate/(.05f+scale),.42f,1.f)*(.38f+.5f*detail);
            }
            candidate=snapDelta>std::max(.006f,.12f*scale)*(1.8f-detail) ? snapDelta:0;
            candidatePeak=snapPeak;
            hasEdge=doubleEdge;
            snapHistory[cursor]=snapPeak;snapPeak=0;
            lowHistory[cursor]=crest;edgeHistory[cursor]=edgeCrest;
            cursor=(cursor+1)%8;crest=edgeCrest=0;
        }
        if (++since>3000) since=3000;
        if(previous<0 && sub>=0){
            if(since>=28 && since<=111 && weight>.006f) {
                float estimate=3000.f/since;
                if(periods && fabsf(estimate-hzMemory[0])>19.f)periods=0;
                for(int i=4;i>0;--i)hzMemory[i]=hzMemory[i-1];
                hzMemory[0]=estimate;
                periods=std::min(5,periods+1);
                hz+=.36f*(estimate-hz);
                if(periods==5 && slideAge>1080 && age>length+75) {
                    float delta=estimate-hzMemory[4], travel=0;
                    for(int i=1;i<5;i++)travel+=fabsf(hzMemory[i-1]-hzMemory[i]);
                    if(fabsf(delta)>5.5f && fabsf(delta)>.78f*travel) {
                        sweep=clamp(delta/13.f,-1.f,1.f);slideAge=0;
                    }
                }
            } else periods=0;
            since=0;
        }
        previous=sub;
        if(since>125)periods=0;
        if(slideAge<3000)++slideAge;
        float pos=clamp(slideAge/640.f,0.f,1.f);
        float glide=weight<.006f || age<length || pos>=1 ? 0.f :
            gliding.load(std::memory_order_relaxed)*sweep*std::sin(.5*tau*pos);
        float pan=(std::sqrt(leftEnergy)-std::sqrt(rightEnergy))/(.004f+std::sqrt(leftEnergy)+std::sqrt(rightEnergy));
        const float spread=spatial.load(std::memory_order_relaxed);
        pan=clamp(pan*1.6f,-1.f,1.f)*spread;
        const float intensity=level.load(std::memory_order_relaxed);
        const float progress=clamp(float(age)/std::max(1,length),0.f,1.f);
        const float end=clamp((1-progress)*3.6f,0.f,1.f);
        const float attack=clamp(float(age+1)/9,0.f,1.f);
        const float shape=attack*end;
        const float bright=crisp.load(std::memory_order_relaxed);
        // Give even a short kick a full radio frame near its peak.
        const float fall=std::max(0.f,1-std::max(0.f,progress-.21f)*1.84f);
        trans=punchLevel*shape*fall;
        float k=trans*hit.load(std::memory_order_relaxed);
        float w=shape*tailLevel*body.load(std::memory_order_relaxed)*
            (.42f+.58f*std::min(1.f,4*progress))*(1-.65f*progress);
        float u=clamp(float(tickAge)/105.f,0.f,1.f);
        float tick=tickPower*std::min(1.f,12*u)*std::min(1.f,1.65f*(1-u))*hit.load(std::memory_order_relaxed);
        follow(shape>0 || tick>0 ? 1.f:0.f,load,.00033f,.00033f);
        float tail=fabsf(glide)*clamp(weight*gain*3,0.f,1.f)*body.load(std::memory_order_relaxed);
        w+=tail*.76f;
        float sweepHz=glide==0 ? 0 : (sweep>0 ? pos:1-pos)*85;
        osc=fmod(osc+(52+hz*.53+sweepHz)/3000.,1.);
        pulse=fmod(pulse+(58+37*bright+(48+color*52)*trans)/3000.,1.);
        attackPhase=fmod(attackPhase+(165+65*bright)/3000.,1.);
        tickPhase=fmod(tickPhase+(145+85*bright)/3000.,1.);
        float raw=low*gain, wave=
            w*(.74f*std::sin(tau*osc)+.50f*clamp(raw,-1.f,1.f))+1.16f*k*std::sin(tau*pulse);
        float width=.16f*spread*clamp(stereo*gain,-1.f,1.f)*w;
        float g=gate*intensity;
        const float accent=k*bright*clamp(1.f-progress*2.4f,0.f,1.f);
        const float clickWave=.95f*accent*std::sin(tau*attackPhase);
        const float tap=tick*std::sin(tau*tickPhase);
        auto drive=[g](float x){return .76f*g*std::tanh(1.65f*x);};
        float tg=intensity*tick;
        float left=drive(wave+width+.80f*clickWave)+.28f*intensity*tap;
        float right=drive(wave-width+.80f*clickWave)+.75f*intensity*tap;
        UTFeatures music{};
        music.bass=clamp(weight*gain*2.45f,0.f,1.f);
        music.attack=clamp(std::max(trans,tick),0.f,1.f);
        music.treble=clamp(trebleEnergy*11,0.f,1.f);
        music.pan=pan;music.pitch=hz;music.glide=glide;
        for(unsigned i=0;i<wetIndex;i++)music.room[i]=wet[i];
        wetIndex=0;
        // Preserve center energy. Attenuate the far grip only.
        left*=1+.85f*std::min(0.f,pan);right*=1-.85f*std::max(0.f,pan);
        return {left,right,g*k,g*w,g*accent+tg,power,music};
    }
};
UTBus *utCreate(double sr){return new UTBus(sr);}
void utDestroy(UTBus *b){delete b;}
void utParams(UTBus *b,float g,float p,float w){
    b->level=clamp(g,0.f,1.f);b->hit=clamp(p,0.f,1.f);b->body=clamp(w,0.f,1.f);
}
void utArticulation(UTBus *b,float c,float d) {
    b->crisp=clamp(c,0.f,1.f);
    b->density=clamp(d,0.f,1.f);
}
void utSpace(UTBus *b,float width,float glide,int speaker) {
    b->spatial=clamp(width,0.f,1.f);
    b->gliding=clamp(glide,0.f,1.f);
    b->speaker=speaker!=0;
}
void utTrace(UTBus *b,const float *l,const float *r,int stride,int n){
    unsigned w=b->plotWrite.load(std::memory_order_relaxed),t=b->plotRead.load(std::memory_order_acquire);
    for(int i=0;i<n;i++,l+=stride,r+=stride){
        float a=std::isfinite(*l) ? clamp(*l,-1.f,1.f):0;
        float c=std::isfinite(*r) ? clamp(*r,-1.f,1.f):0;
        auto &p=b->point;
        p.hi=std::max({p.hi,a,c});p.lo=std::min({p.lo,a,c});
        p.ll+=a*a;p.rr+=c*c;p.lr+=a*c;
        if(a*a+c*c>p.l*p.l+p.r*p.r){p.l=a;p.r=c;}
        b->tracePhase+=200;
        if(b->tracePhase>=b->rate){
            b->tracePhase-=b->rate;
            if(w-t<512)b->trace[w++%512]=p;
            p={};
        }
    }
    b->plotWrite.store(w,std::memory_order_release);
}
int utTraceRead(UTBus *b,UTPoint *out,int size){
    auto w=b->plotWrite.load(std::memory_order_acquire),t=b->plotRead.load(std::memory_order_relaxed);
    int count=std::min(int(w-t),size);
    for(int j=0;j<count;j++)out[j]=b->trace[(w-count+j)%512];
    b->plotRead.store(w,std::memory_order_release);
    return count;
}
void utAnalyze(UTBus *b,const float *l,const float *r,int stride,int count){
    auto h=b->head.load(std::memory_order_relaxed), t=b->tail.load(std::memory_order_acquire);
    const bool space=b->speaker.load(std::memory_order_relaxed);
    if(space!=b->wasSpace){
        std::fill_n(b->reflection,1024,0.f);
        b->wetIndex=b->echoIndex=0;
        b->wetPhase=std::fmod(5*b->phase,b->rate);
        b->roomPrevious=0;
        for(auto f:{&b->roomHP,&b->roomLP1,&b->roomLP2})f->z1=f->z2=0;
        b->wasSpace=space;
    }
    for(int i=0;i<count;i++,l+=stride,r+=stride){
        float a=std::isfinite(*l)?clamp(*l,-1.f,1.f):0;
        float c=std::isfinite(*r)?clamp(*r,-1.f,1.f):0;
        float x=.5f*(a+c), y=x-b->hp(x);
        b->stage(a,c,x,space);
        float bass=b->low2(b->low1(y)),sub=b->sub2(b->sub1(y));
        float knock=b->knock2(y)-b->knock1(y);
        float edge=b->hi(y)-b->edge(y), side=b->side(.5f*(a-c));
        b->peak=std::max(b->peak,std::max(fabsf(a),fabsf(c)));
        b->phase+=3000;
        if(b->phase>=b->rate){
            b->phase-=b->rate;
            auto f=b->render(bass,sub,edge,knock,side,b->peak);b->peak=0;
            if(h-t<cap)b->samples[h++%cap]=f;
        }
    }
    b->head.store(h,std::memory_order_release);
}
int utRead(UTBus *b,UTFrame *out,int n,int wait){
    auto h=b->head.load(std::memory_order_acquire),t=b->tail.load(std::memory_order_relaxed);
    int avail=int(h-t)-wait;
    if(avail<=0)return 0;
    // Keep jitter headroom, discard old beats after a scheduler pause.
    if(avail>n+96){t+=avail-n-32;avail=n+32;}
    int read=std::min(n,avail);
    for(int i=0;i<read;i++)out[i]=b->samples[t++%cap];
    b->tail.store(t,std::memory_order_release);return read;
}
// Live capture only. Allow 8 ms of callback jitter at startup. The synth and
// haptics-only paths have no prebuffer. Never restart on a fragment.
int utReadLive(UTBus *b,UTFrame *out,int n,int wait){
    if(!b->speaker.load())return utRead(b,out,n,wait);
    const int available=int(b->head.load(std::memory_order_acquire)-b->tail.load())-wait;
    if(!b->primed && available<n+24)return 0;
    const bool fadeIn=!b->primed || available>n+96;
    int read=utRead(b,out,n,wait);
    b->primed=read==n;
    if(fadeIn || !b->primed){
        for(int i=0;i<read;i++)for(int j=0;j<5;j++){
            float gain=1;
            if(fadeIn)gain=std::min(gain,(i*5+j)/60.f);
            if(!b->primed)gain=std::min(gain,((read-i)*5-j-1)/60.f);
            out[i].music.room[j]*=gain;
        }
    }
    return read;
}
void utFlush(UTBus *b){b->tail.store(b->head.load());b->primed=false;}
#ifndef _WIN32
#include <zlib.h>
#endif
void utChecksum(uint8_t *report,int n){
    const uint8_t hidOutput=0xa2;
#ifdef _WIN32
    uint32_t value=~0u;
    for(int i=-1;i<n-4;i++){
        value^=i<0 ? hidOutput : report[i];
        for(int j=0;j<8;j++) value=(value>>1)^((value&1)?0xedb88320u:0u);
    }
    value=~value;
#else
    auto value=crc32(crc32(0,&hidOutput,1),report,n-4);
#endif
    for(int i=0;i<4;i++)report[n-4+i]=uint8_t(value>>(8*i));
}
#include "Remix.hpp"
#include "HD.hpp"
