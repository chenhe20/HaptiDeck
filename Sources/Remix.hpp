// Compiled with Engine.cpp. One writer on the controller queue and one
// consumer on the device callback. No HAL calls or allocations in process().
#include <vector>
#include <array>
static_assert(std::atomic<float>::is_always_lock_free);
struct UTRemix {
    struct Stereo { float ch[2]={}; };
    const float sr,window,slew;
    std::vector<Stereo> history;
    int cursor=0;
    std::atomic<uint64_t> frames{0},signal{0},changed{0};
    std::atomic<uint32_t> tick{0},edges{0},held{0};
    std::atomic<float> lx{0},ly{0},rx{0},ry{0},lt{0},rt{0},amount{0},tempo{140};
    static constexpr unsigned capacity=2048;
    float kit[capacity]={};
    std::atomic<unsigned> head{0},tail{0};
    float fraction=0;
    uint32_t seen=0;
    int missed=0,remaining[19]={},age[19]={};
    float bass[2]={},filter[2]={},filter2[2]={};
    std::atomic<float> scratch{0},reverb{0},echoSend{0},wetMeter{0},cutoff{0};
    std::atomic<int> passEdge{0};
    std::atomic<float> widthTarget{-1};
    float width=0,ping=0,fieldLow[2]={},passTail[2]={},seam[2]={},splice=0;
    // Capture the beat length at launch to keep the repeats in time.
    // Positions into the preallocated three-second history. A half beat lasts
    // at most 400 ms. The catch window plus a one-beat return fits in 3 s.
    int clipStart=0,clipFrames=0,clipAge=0,playhead=0,origin=0;
    bool returning=false;
    float drag=0,platter=0,offset=0,roomMix=0;
    // Four decorrelated delay lines, orthogonal feedback, damped highs.
    struct Line {
        std::vector<float> data;
        int at=0;
        float low=0;
        void push(float v){
            data[at]=v;
            if(++at==int(data.size()))at=0;
        }
        float value(float k){return low+=k*(data[at]-low);}
    } lines[4];
    float phase=0,ratio=1,wet=0,cut=0,side=0,dub=0,hp=0,duck=1,level=0;
    float loopMix=0,loopPos=0;
    int loopSize=0,loopStart=0,pattern=0;
    int echoSide=1;
    explicit UTRemix(float rate):sr(rate),window(rate*.052f),slew(1-std::exp(-1/(rate*.004f))),history(int(rate*3)){
        int j=0;
        for(float seconds:{.0297f,.0371f,.0411f,.0533f})lines[j++].data.resize(int(seconds*rate));
    }
    float voice(){
        unsigned t=tail.load(std::memory_order_relaxed),n=head.load(std::memory_order_acquire)-t;
        if(n<2)return 0;
        float a=kit[t%capacity],b=kit[(t+1)%capacity];
        float y=a+fraction*(b-a);
        fraction+=15000/sr;
        if(fraction>=1){fraction-=1;tail.store(t+1,std::memory_order_release);}
        return y;
    }
    float read(float delay,int ch) const {
        int d=int(delay),i=cursor-d;
        if(i<0)i+=int(history.size());
        int j=i ? i-1:int(history.size())-1;
        return history[i].ch[ch]+(history[j].ch[ch]-history[i].ch[ch])*(delay-d);
    }
    static float limit(float x){
        float a=std::abs(x);
        if(a<=.88f)return x;
        return std::copysign(1-.0144f/(a-.76f),x);
    }
    void process(const float *src,float *dst,int n){
        auto update=tick.load(std::memory_order_acquire);
        missed=update==seen ? std::min(int(sr),missed+n):0;
        seen=update;
        bool live=missed<sr*.16f;
        uint32_t taps=edges.exchange(0),buttons=live ? held.load():0;
        float strength=live ? amount.load():0;
        float beat=sr*60/tempo.load();
        float field=widthTarget.load();
        int event=passEdge.exchange(0);
        if(clipFrames && playhead<2*clipFrames && (event || !live || strength<=0 || field<0)){
            // A catch can interrupt a repeat between zero crossings.
            seam[0]=passTail[0];seam[1]=passTail[1];splice=1;
        }
        if(!live || strength<=0 || field<0){
            clipFrames=0;origin=0;field=0;
        }else if(event==1 || event==-1){
            origin=event;
            clipFrames=std::min(int(beat*.5f),int(std::min<uint64_t>(frames.load(),history.size())));
            clipStart=(cursor+int(history.size())-clipFrames)%int(history.size());
            clipAge=playhead=0;returning=false;
        }else if(origin && event==-2*origin && !returning && clipAge<=int(sr*1.17f)){
            playhead=0;returning=true;
        }
        for(int i=0;i<19;i++){
            if(taps&(1u<<i)){
                age[i]=0;
                remaining[i]=int((i==13 || i==17) ? beat : (i==9 || i==8 || i==3) ? beat*.8f:sr*.19f);
            }
            if(remaining[i]>0 && live)buttons|=1u<<i;
            remaining[i]=std::max(0,remaining[i]-n);
        }
        auto on=[&](int b){return bool(buttons & (1u<<b));};
        float x=live ? lx.load():0, y=live ? ly.load():0;
        float echo=live ? rx.load():0,sweep=live ? ry.load():0;
        float pitch=y*12+9*(rt.load()-lt.load())+(on(4)?12:0)+(on(5)?7:0)-(on(6)?12:0)-(on(7)?5:0);
        float desired=std::exp2(clamp(pitch,-19.f,19.f)/12);
        if(x!=0)desired+=x*(x<0 ? 2.5f:1.5f);
        if(on(12))desired=-1.65f;
        if(on(14))desired=.66f;
        if(on(16))sweep=.77f;
        if(on(18))sweep=-.92f;
        if(on(2))echo=.95f;
        if(on(15))echo=-.89f;
        float touch=live ? scratch.load():0;
        float space=live ? std::max(reverb.load(),field*.84f):0;
        if(live && echoSend.load()>std::abs(echo))echo=echoSend.load();
        float mix=std::min(1.f,strength*2.95f);
        float target=(std::abs(desired-1)>.004 || on(0)||on(1)||on(13)||on(17)) ? mix:0;
        // Freeze the most recent fraction of a beat, crossfading over the wrap.
        int key=on(3)?3:on(9)?9:on(8)?8:0;
        if(key && (key!=pattern || (taps&(1u<<key)) || age[key]>sr*1.5f)){
            age[key]=0;
            loopSize=int(beat/(key==3 ? 6:key==9 ? 4:2));
            loopStart=(cursor+int(history.size())-loopSize-int(sr*.004f))%int(history.size());
            loopPos=0;
        }
        pattern=key;
        if(key)age[key]+=n;
        float split=1-std::exp(-float(tau)*135/sr);
        float hz=sweep>0 ? 38*std::exp2(6.65f*sweep):16500*std::exp2(7.1f*sweep);
        float k=1-std::exp(-float(tau)*hz/sr);
        if(echo!=0)echoSide=echo<0 ? -1:1;
        float delay=beat*(echoSide<0 ? .25f:.75f);
        const float damping=1-std::exp(-float(tau)*3600/sr);
        cutoff=(sweep==0 || mix==0) ? 0:(sweep>0 ? hz:-hz);
        if(std::abs(touch)>.018f && drag<.001f)offset=sr*.14f;
        uint64_t nonzero=0,modified=0;
        float passPeak=0;
        const float lift=1-std::exp(-float(tau)*630/sr);
        if(width<.001f)ping=beat*.5f;
        for(int i=0;i<n;i++){
            float speed=desired;
            if(on(0))speed=1-2.6f*std::sin(float(tau)*age[0]/(sr*.25f));
            if(on(1))speed*=1-.62f*std::exp(-age[1]/(sr*.085f));
            if(on(13))speed*=1+std::min(1.f,age[13]/beat);
            if(on(17))speed*=std::max(.035f,1-age[17]/beat);
            ratio+=slew*.5f*(speed-ratio);
            wet+=slew*(target-wet);
            side+=slew*(std::min(1.f,std::abs(sweep)*3)*mix-side);
            if(sweep!=0) {
                cut+=slew*(k-cut);
                hp+=slew*((sweep>0 ? 1.f:0.f)-hp);
            }
            dub+=slew*(std::abs(echo)*mix-dub);
            loopMix+=slew*((key ? mix:0)-loopMix);
            roomMix+=slew*(space*mix-roomMix)*(space>0 ? .32f:.035f);
            drag+=slew*((std::abs(touch)>.018f ? mix:0)-drag)*(touch!=0 ? 1:.26f);
            platter+=slew*(touch*3.5f-platter);
            if(drag>.00001f)offset=clamp(offset+1-platter,2.f,sr*1.85f);
            float drum=voice();
            duck+=slew*((std::abs(drum)>.008f ? .68f:1)-duck)*(std::abs(drum)>.008f ? 1:.06f);
            if(duck>.999f)duck=1;
            phase+=(1-ratio)/window;
            phase-=std::floor(phase);
            float other=phase<.5f ? phase+.5f:phase-.5f;
            float w=.5f-.5f*std::cos(float(tau)*phase);
            int p=int(loopPos);
            float wrap=clamp(1-(loopSize-p)/(sr*.004f),0.f,1.f);
            float amp=std::max(std::abs(src[2*i]),std::abs(src[2*i+1]));
            if(!std::isfinite(amp))amp=0;
            nonzero+=amp>.00001f;
            level=std::max(amp,level*(1-2/sr));
            float sound=drum*clamp(.24f+level*1.65f,.24f,1.35f);
            width+=slew*.23f*(field*mix-width);
            float transfer=0,pan=0,clip[2]={};
            if(clipFrames>1 && playhead<2*clipFrames){
                // First half beat crosses the stereo field. Two short cuts
                // answer at the destination, audible even after mono downmix.
                bool repeat=playhead>=clipFrames;
                int size=repeat ? clipFrames/2:clipFrames;
                int at=repeat ? (playhead-clipFrames)%size:playhead;
                int offset=repeat ? clipFrames-size+at:at;
                int pos=returning ? clipFrames-1-offset:offset;
                const auto &sample=history[(clipStart+pos)%int(history.size())];
                float u=float(pos)/clipFrames;
                pan=repeat ? (returning ? origin:-origin)*.81f:origin*(1-2*u*u*(3-2*u));
                float edge=std::min(1.f,std::min(playhead,2*clipFrames-1-playhead)/(sr*.008f));
                transfer=mix*edge;
                float gate=std::min(1.f,std::min(at,size-1-at)/(sr*.006f));
                if(repeat)gate*=clamp((.79f*size-at)/(sr*.012f),0.f,1.f);
                for(int c=0;c<2;c++){
                    float gain=std::sqrt(.5f*(1+(c ? pan:-pan)));
                    clip[c]=gate*gain*(.72f*sample.ch[c]+.28f*sample.ch[1-c]);
                }
                ++playhead;
                passPeak=std::max(passPeak,transfer);
            }
            if(clipFrames && ++clipAge>int(sr*1.98f))clipFrames=0;
            splice=std::max(0.f,splice-1/(sr*.004f));
            bool neutral=wet+side+loopMix+dub+drag+roomMix+width+transfer+splice+(1-duck)<.0001f && sound==0;
            float delta=0;
            float room[2]={};
            float a=lines[0].value(damping),b=lines[1].value(damping),d=lines[2].value(damping),e=lines[3].value(damping);
            room[0]=a+d*.64f;room[1]=b-e*.64f;
            float sendL=std::isfinite(src[2*i]) ? clamp(src[2*i],-1.f,1.f)*roomMix:0;
            float sendR=std::isfinite(src[2*i+1]) ? clamp(src[2*i+1],-1.f,1.f)*roomMix:0;
            lines[0].push(sendL+.38f*(a+b+d+e));
            lines[1].push(sendR+.38f*(a-b+d-e));
            lines[2].push(sendR+.38f*(a+b-d-e));
            lines[3].push(-sendL+.38f*(a-b-d+e));
            // Keep low frequencies centred. Only widen the high-band side signal.
            for(int c=0;c<2;c++){
                float raw=src[2*i+c];
                if(!std::isfinite(raw))raw=0;
                bass[c]+=split*(raw-bass[c]);
                float high=raw-bass[c];
                history[cursor].ch[c]=high;
            }
            for(int c=0;c<2;c++){
                float raw=std::isfinite(src[2*i+c]) ? src[2*i+c]:0;
                float high=history[cursor].ch[c];
                float h=high;
                // Thin the centre bass during the lift, leave a short,
                // tempo-locked stereo reflection behind the vocal.
                fieldLow[c]+=lift*(high-fieldLow[c]);
                if(width>.00001f){
                    float reflected=.55f*read(ping,1-c)+.32f*read(2*ping,c);
                    h+=width*(.48f*(high-history[cursor].ch[1-c])-.94f*fieldLow[c]+reflected);
                }
                if(wet>.00001f){
                    float a=read(2+window*phase,c),b=read(2+window*other,c);
                    h+=wet*(a*w+b*(1-w)-h);
                }
                if(loopMix>.00001f && loopSize){
                    int a=(loopStart+p)%int(history.size());
                    int b=(a+int(history.size())-loopSize)%int(history.size());
                    auto sample=[&](int at){
                        float first=history[at].ch[c];
                        return first+(loopPos-p)*(history[(at+1)%history.size()].ch[c]-first);
                    };
                    h+=loopMix*(sample(a)*(1-wrap)+sample(b)*wrap-h);
                }
                if(dub>.00001f){
                    float tap=read(delay,c)*.56f+read(2*delay,1-c)*.31f+read(3*delay,c)*.18f;
                    h+=dub*(tap-.34f*h);
                }
                if(drag>.00001f)h+=drag*(read(offset,c)-h);
                float v=bass[c]*(1-.97f*width)+duck*h+sound;
                if(roomMix>.00001f)v=v*(1-.3f*roomMix)+.39f*room[c]*std::min(1.f,roomMix*6)*(1-.64f*width);
                float change=transfer*(1.44f*clip[c]+.31f*bass[c]-.94f*v);
                passTail[c]=change+(seam[c]-change)*splice;
                v+=passTail[c];
                filter[c]+=cut*(v-filter[c]);
                filter2[c]+=cut*(filter[c]-filter2[c]);
                float filtered=hp*(v-filter[c])+(1-hp)*filter2[c];
                dst[2*i+c]=neutral ? raw:limit(v+side*(filtered-v));
                delta=std::max(delta,std::abs(raw-dst[2*i+c]));
            }
            modified+=delta>.001f;
            if(++cursor==int(history.size()))cursor=0;
            if(loopSize) {
                loopPos+=1+wet*(ratio-1);
                if(loopPos>=loopSize)loopPos-=loopSize;
                if(loopPos<0)loopPos+=loopSize;
            }
            for(int b:{0,1,13,17})age[b]=on(b)?std::min(int(sr*3600),age[b]+1):0;
        }
        wetMeter=clamp(std::max({drag,roomMix,wet,side,loopMix,dub,width,passPeak}),0.f,1.f);
        frames.fetch_add(n,std::memory_order_relaxed);
        changed.fetch_add(modified,std::memory_order_relaxed);
        signal.fetch_add(nonzero,std::memory_order_relaxed);
    }
};
UTRemix *utRemixCreate(double rate){return rate>=16000 && rate<=192000 ? new UTRemix(rate):nullptr;}
void utRemixDestroy(UTRemix *m){delete m;}
uint64_t utRemixFrames(UTRemix *m){return m->frames.load();}
uint64_t utRemixChanged(UTRemix *m){return m->changed.load();}
uint64_t utRemixSignal(UTRemix *m){return m->signal.load();}
void utRemixControl(UTRemix *m,uint32_t taps,uint32_t held,float lx,float ly,float rx,float ry,
                    float left,float right,float amount,float bpm){
    m->held=held;m->lx=lx;m->ly=ly;m->rx=rx;m->ry=ry;m->lt=left;m->rt=right;
    m->amount=amount;m->tempo=clamp(bpm,75.f,200.f);
    m->edges.fetch_or(taps);
    m->tick.fetch_add(1,std::memory_order_release);
}
void utDeck(UTRemix *m,float scratch,float room,float echo){
    m->scratch=clamp(scratch,-1.f,1.f);m->reverb=clamp(room,0.f,1.f);m->echoSend=clamp(echo,0.f,1.f);
}
void utJoyDuet(UTRemix *m,int active,float spread,int hand){
    m->widthTarget=active ? clamp(spread,0.f,1.f):-1.f;
    if(!active || hand)m->passEdge.store(active ? hand:0);
}
float utRemixWet(UTRemix *m){return m->wetMeter.load();}
float utRemixCutoff(UTRemix *m){return m->cutoff.load();}
void utRemixVoice(UTRemix *m,const float *samples,int count){
    unsigned h=m->head.load(std::memory_order_relaxed);
    if(h-m->tail.load(std::memory_order_acquire)>640 || count<0 || count>320)return;
    for(int i=0;i<count;i++)m->kit[(h+i)%UTRemix::capacity]=samples[i];
    m->head.store(h+count,std::memory_order_release);
}
void utRemixProcess(UTRemix *m,const float *src,float *dst,int n){m->process(src,dst,n);}
