// Replay BLE notifications through the Windows polling and rendering paths.
#define NOMINMAX
#include "Switch2.hpp"
#include "apo/Control.hpp"
#include <deque>
#include <cstdio>
#include <cstdlib>
using namespace undertone;
#define CHECK(x) do { if (!(x)) { std::printf("FAIL at %d: %s\n",__LINE__,#x); std::exit(1); } }while(0)
using Report=std::array<uint8_t,62>;
static std::deque<Report> input[3];
static MotorPacket sent[3];
static int live=3;
extern "C" {
void *hd_start(int, const void *) {return &live;}
void hd_stop(void *) {}
int hd_mask(void *) {return live;}
int hd_read(void *,size_t i,uint8_t *out) {
    if(input[i].empty()) return 0;
    memcpy(out,input[i].front().data(),62);
    input[i].pop_front();
    return 1+int(input[i].size())*4;
}
void hd_write(void *,size_t i,const uint8_t *data) {memcpy(sent[i].data(),data,42);}
}

static Controls key(int side,int byte,int value) {
    SwitchRadio radio;
    radio.start(false);
    Report frame{};
    frame[byte]=uint8_t(value);
    input[side].push_back(frame);
    input[side].push_back({});
    auto c=radio.poll(1);
    CHECK(!c.held && !radio.poll(1.01).taps);
    return c;
}

static void checkKey(int side, int byte, int bit, int logical, int icon) {
    auto c=key(side,byte,1<<bit);
    CHECK(c.taps==(1u<<logical));
    CHECK(c.joyEvents()==(1u<<icon));
    CHECK((side?c.joyRight:c.joyLeft)==c.taps);
    Player player;
    player.profile.pad=2;
    player.solo=true;
    float silence[960]{}, dst[960]{};
    float peak=0, wave=0;
    for(int i=0;i<24;i++){
        auto p=player.tick(silence,dst,480,.85f,i?Controls{}:c,false,true);
        if(i==0) {
            CHECK((side?p.right:p.left)>.29f);
            auto a=switchMotor(p,side,false);
            CHECK((a[1]&64) && a[6]>48 && !a[17]);
            CHECK(!(switchMotor(p,1-side,false)[1]&64));
        }
        for(float x:dst) peak=std::max(peak,std::abs(x));
        wave=std::max(wave,p.wave);
    }
    if(peak<=.005f || wave<=.001f) std::printf("logical=%d peak=%g wave=%g\n",logical,peak,wave);
    CHECK(peak>.005f && wave>.001f);
}

static void burst() {
    deck::Page page{};
    deck::Channel tx,rx;
    tx.p=rx.p=&page;
    Profile cfg,decoded; cfg.pad=2;
    Controls c{}; int bpm=0;
    const unsigned pattern[]={4,4,4,8,256,4,4,2048,2048};
    for(auto k:pattern) {c.taps=k;tx.send(c,cfg,142);}
    tx.send({},cfg,142);
    for(auto k:pattern) {
        CHECK(rx.receive(c,decoded,bpm));
        CHECK(c.taps==k && !c.held && decoded.pad==2 && bpm==142);
    }
    CHECK(!rx.receive(c,decoded,bpm) && page.delivered==9);
    for(int round=0;round<100;++round){
        for(int j=0;j<100;++j){
            c={};c.drag=(j&1)?.9f:-.5f;
            if(j%10==1)c.taps=2;
            tx.send(c,cfg,142);
        }
        for(int i=0;i<10;++i)CHECK(rx.receive(c,decoded,bpm) && c.taps==2);
        CHECK(!rx.receive(c,decoded,bpm) && !page.dropped);
    }
    puts("PASS: 1,000 presses interleaved with 10,000 touchpad samples");
    c={};c.hitR=.7f;tx.send(c,cfg,142);
    c={};c.hitL=.6f;tx.send(c,cfg,142);
    CHECK(rx.receive(c,decoded,bpm) && !c.hitL && c.hitR>.69f);
    CHECK(rx.receive(c,decoded,bpm) && !c.hitR && c.hitL>.59f);
    c={};c.taps=4;
    tx.send(c,cfg,140);cfg.v[Profile::Volume]=0;tx.send({},cfg,140);
    CHECK(rx.receive(c,decoded,bpm) && !c.taps);
    cfg.v[Profile::Volume]=65;c.taps=1;tx.send(c,cfg,140);
    page.events[unsigned(page.tail)%64].at-=1000;
    CHECK(rx.receive(c,decoded,bpm) && !c.taps);
    for(int i=0;i<70;i++){c.taps=1u<<(i%19);tx.send(c,cfg,142);}
    CHECK(page.dropped==6);
    for(int i=6;i<70;i++)CHECK(rx.receive(c,decoded,bpm) && c.taps==(1u<<(i%19)));
    CHECK(!rx.receive(c,decoded,bpm));
    tx.p=rx.p=nullptr;
    puts("PASS: ordered plugin queue, repeated taps, strikes, mute, timeout and overflow");
}

static void sourceMeter() {
    Player reference,effect;
    reference.renderBpm=effect.renderBpm=140;
    reference.profile.pad=effect.profile.pad=2;
    deck::Page page{};
    deck::Channel tx,rx;
    tx.p=rx.p=&page;
    bool changed=false,source=false,trace=false;
    for(int b=0;b<160;b++) {
        float a[960],z[960];
        for(int i=0;i<480;i++){
            float x=.4f*std::sin(.008f*(i+480*b));
            a[2*i]=z[2*i]=a[2*i+1]=z[2*i+1]=x;
        }
        Controls c;
        if(b==60)c.taps=1u<<17;
        effect.tick(a,a,480,0,c);
        reference.tick(z,z,480,0,{});
        changed |= memcmp(a,z,sizeof(a))!=0;
        for(int i=0;i<11;i++)CHECK(reference.meter[i]==effect.meter[i]);
        trace |= std::abs(reference.meter[12]-effect.meter[12])>.01f;
        source |= effect.meter[0]>.01f;
        tx.publish(effect.meter);
        std::array<float,13> remote{};
        CHECK(rx.meters(remote));
        CHECK(std::abs(remote[0]-effect.meter[0])<.00011f);
        CHECK(!rx.meters(remote));
    }
    CHECK(changed && source && trace);
    tx.p=rx.p=nullptr;
    puts("PASS: in-place audio modified, pre-effect motor features identical, post-effect waveform and IPC verified");
}
static void timbre() {
    float silent[1440]{},dst[1440]{};
    auto hit=[&](int tone,int side) {
        Player p;p.profile.pad=2;
        p.profile.v[Profile::ToneL]=p.profile.v[Profile::ToneR]=tone;
        Controls c;
        (side?c.hitR:c.hitL)=1.f;
        auto pulse=p.tick(silent,dst,720,1,c,false,true);
        auto f=switchMotor(pulse,side,false);
        for(int i=0;i<3;i++)p.tick(silent,dst,720,1,{},false,true);
        auto tail=p.tick(silent,dst,720,1,{},false,true);
        CHECK((std::max(tail.left,tail.right)>0)==(tone==0));
        return f;
    };
    auto bass=hit(0,1),rim=hit(2,1);
    CHECK(bass==hit(0,0) && rim==hit(2,0) && bass!=rim);
    auto low=[](MotorPacket f){return ((f[3]|(f[4]<<8))>>2)&1023;};
    CHECK(low(bass)>low(rim) && bass[6]<rim[6]);
    Player p;p.profile.pad=2;
    Controls c;c.joyRight=c.taps=4;
    auto light=p.tick(silent,dst,720,1,c,false,true);
    c.joyRight=c.taps=2;
    auto heavy=p.tick(silent,dst,720,1,c,false,true);
    CHECK(heavy.right>light.right && heavy.weight>light.weight);
    CHECK(!p.tick(silent,dst,720,1,{},false,true).right);
    puts("PASS: both hands, kick vs rim tone, 68/52 ms tails and distinct key accents");
}
int main(){
    {
        SwitchRadio pro;
        live=4;
        pro.start(true);
        CHECK(pro.gripMask(live)==3 && pro.gripMask(1)==1 && pro.gripMask(2)==2);
        Report report{};
        for(int mv:{2520,3220,3340}){
            report[31]=uint8_t(mv);report[32]=uint8_t(mv>>8);
            input[Pro].push_back(report);
            pro.poll(1.);
            CHECK(pro.proMillivolts==unsigned(mv) && pro.proLow==(mv<3300));
        }
        Pulse p{};p.left=p.weight=.7f;
        pro.send(p);
        CHECK(sent[Pro][1]==0x50 && sent[Pro][17]==0x10);
        p.right=p.left;p.left=0;
        pro.send(p);
        CHECK(sent[Pro][1]==0x10 && sent[Pro][17]==0x50);
        live=0;pro.poll(2.);
        CHECK(!pro.proMillivolts && !pro.proLow);
        live=3;
        puts("PASS: Switch 2 Pro battery, left and right grip packets and disconnect");
    }
    burst();sourceMeter();timbre();
    const int logical[2][8]={{6,4,5,7,9,8,8,10},{0,3,1,2,9,8,9,11}};
    for(int side:{0,1})for(int b=0;b<8;b++){
        int k=logical[side][b];
        checkKey(side,side?4:6,b,k,b==4?27+2*side:b==5?26+2*side:k);
    }
    int shared[]={12,13,15,14,16,17,18};
    for(int b=0;b<7;b++)checkKey(b==0||b==3||b==5?0:1,5,b,shared[b],shared[b]);
    SwitchRadio r; r.start(false);
    Report a{}; a[4]=8;
    for(int i=0;i<5;i++){input[1].push_back(a);input[1].push_back({});}
    auto pending=r.poll(.5);
    CHECK(pending.taps==4);
    CHECK(r.poll(.502,1,pending).taps==4);
    for(int i=1;i<5;i++) CHECK(r.poll(.5+.016*i).taps==4);
    CHECK(!r.poll(.60).taps);
    for(int i=0;i<3;i++){input[1].push_back(a);input[1].push_back({});}
    CHECK(r.poll(.7).taps==4);
    CHECK(!r.poll(.72,1,pending,true).taps);
    CHECK(!r.poll(.75).taps);
    puts("PASS: Joy-Con 2 five rapid A taps in one batch, pending audio, pause and resume");

    Report l{},right{};
    l[6]=64;
    input[0].push_back(l);
    CHECK(r.poll(1).joyEvents()==256);
    l[6]|=32; input[0].push_back(l);
    right[4]=32; input[1].push_back(right);
    auto both=r.poll(1.01);
    CHECK(both.joyLeft==256 && both.joyRight==256 && both.joyRails==5);
    CHECK(r.poll(1.02,1,both).joyRails==5);
    CHECK(!r.poll(1.03).taps);
    live=2;
    auto kept=r.poll(1.04,1,both);
    CHECK(kept.joyRails==4 && kept.joyRight==256 && !kept.joyLeft);
    CHECK(kept.joyEvents()==(1u<<28));
    live=3;
    CHECK(r.poll(1.05,1,kept).joyEvents()==(1u<<28));
    CHECK(!r.poll(1.06).taps);
    live=1;
    CHECK(!r.poll(1.07,1,kept).taps);
    live=2;
    Pulse p{}; p.left=p.impact=.9f;
    r.send(p);
    CHECK((sent[1][1]&64) && sent[1][17]==0);
    r.send({});
    CHECK(sent[1][1]==16);
    CHECK(!r.poll(1.4).held);
    live=3;
    for(float sensitivity:{.45f,1.45f}){
        Report v{};
        v[53]=16;
        input[0].push_back(v);
        v[42]=1;
        v[54]=0xd0; v[55]=7; // 122 degrees per second
        input[0].push_back(v);
        CHECK((r.poll(sensitivity+3,sensitivity).hitL>0)==(sensitivity>1));
    }
    for(int side:{0,1}){
        Player fx;
        fx.profile.pad=2;
        fx.renderBpm=140;
        auto press=key(side,side?4:6,128);
        CHECK(press.lt==0 && press.rt==0);
        float src[960],out[960];
        double difference=0;
        for(int b=0;b<65;b++){
            for(int i=0;i<480;i++) src[i*2]=src[i*2+1]=.3f*std::sin((i+480*b)*.03f);
            fx.tick(src,out,480,.8f,b==50?press:Controls{});
            if(b>=50 && b<56)for(int i=0;i<960;i++)difference+=std::abs(src[i]-out[i]);
        }
        CHECK(difference>10);
    }
    puts("PASS: Joy-Con 2, 23 physical keys, solo sound + waveform, motor side, simultaneous SL, disconnect, wrist sensitivity, quick ZL/ZR bends");
    return 0;
}
