#include "Switch2.hpp"
#include "../android/SessionVoice.hpp"
#include "../android/SessionJam.hpp"
#include "../android/Deck.hpp"
#include <cassert>
#include <cstdio>
using namespace undertone;
static void checkSwitch2() {
    for (bool pro : {false, true}) {
        auto boot = switchBoot(pro);
        assert(sizeof boot == 140 && boot[3][5] == 20 && boot[3][17] == 53);
        assert(boot[2][8] == (pro ? 47 : 39) && boot[4][8] == boot[2][8]);
    }
    Pulse p;
    p.left = .77f;
    p.impact = .6f;
    p.weight = .68f;
    for (int i = 0; i < 32; i++) {
        auto l = switchMotor(p, Left, false, i), r = switchMotor(p, Right, false, i);
        auto pro = switchMotor(p, Pro, false, i);
        assert(l[1] == (80 | (i & 15)) && l[6] > 30 && r[1] == (16 | (i & 15)));
        assert(std::equal(l.begin() + 1, l.begin() + 7, pro.begin() + 1));
        assert(std::equal(r.begin() + 1, r.begin() + 7, pro.begin() + 17));
        assert(switchMotor(p, Right, true, i) == l);
        assert(std::all_of(l.begin() + 7, l.end(), [](uint8_t b) { return b == 0; }));
    }
    auto idle = switchMotor({}, Pro, false);
    assert(idle[1] == 16 && idle[17] == 16 && idle[6] == 0 && idle[22] == 0);
    uint8_t report[62] = {};
    report[4] = 0x88;
    report[6] = 0x42;
    report[10] = 255;
    report[11] = 15;
    report[12] = 128;
    report[49] = 16;
    SwitchInput left, right, pro;
    pro.read(report, 61, Pro, 0);
    assert(pro.c.held == 0);
    pro.read(report, 62, Pro, 0);
    left.read(report, 62, Left, 0);
    right.read(report, 62, Right, 0);
    Controls pair;
    left.merge(pair, .02);
    right.merge(pair, .02);
    assert(pair.held == pro.c.held && pair.rt == 1 && pair.lx > .9f);
    assert((pair.held & 0x914) == 0x914);
    assert((left.c.held & right.c.held) == 0);
    report[42] = 1;
    report[55] = 12;
    left.read(report, 62, Left, .03);
    pair = {};
    left.merge(pair, .04);
    assert(pair.hitL > .6f && !pair.hitR && pair.taps == 0);
    left.read(report, 62, Left, .05);
    pair = {};
    left.merge(pair, .06);
    assert(!pair.hitL);
    pair = {};
    left.merge(pair, .50);
    assert(pair.held == 0 && !pair.lx);
    Wrist w;
    assert(!w.read(1, 1, 1) && !w.read(95, 1, 1.03) && w.read(100, 1, 1.06) > .6f);
    assert(!w.read(430, 2, 1.07) && !w.read(1, 1, 1.1) && !w.read(380, 1, 1.15));
    for (int side : {Left, Right, Pro}) {
        Player engine;
        float dry[1920] = {}, mixed[1920] = {};
        Controls x;
        if (side != Right)
            x.hitL = .9f;
        if (side != Left)
            x.hitR = .95f;
        auto first = engine.tick(dry, mixed, 960, .75f, x);
        assert(std::any_of(mixed, mixed + 1920, [](float v) { return std::abs(v) > .03f; }));
        assert(first.impact > 0 && (side == Right || first.left > .55f) &&
               (side == Left || first.right > .55f));
        for (int i = 0; i < 80; i++)
            engine.tick(dry, mixed, 960, .75f);
        assert(std::all_of(mixed, mixed + 1920, [](float v) { return std::abs(v) < .0001f; }));
        auto zero = engine.tick(dry, nullptr, 960, 0, x);
        assert(!zero.left && !zero.right && !zero.low && !zero.high);
    }
    puts("Switch 2: L/R/Pro startup, slots, input, motion, audio and release passed");
}
static void checkPanel() {
    static_assert(Profile::Count == 21);
    Profile p;
    auto v = p.v;
    v[Profile::Force] = 260;
    v[Profile::Delay] = 300;
    p.read(4, v.data());
    assert(p.joy() && p.amount(Profile::Force) == 1 && p.v[Profile::Delay] == 300);
    auto release = [](int steps) {
        Field field;
        for (int i=0;i<20;++i) field.step(.83f,.02f);
        assert(field.open && field.spread>.95f);
        for (int i=0;i<steps+40;++i) {
            field.step(.74f-.43f*(i+1)/steps,.02f);
            if (field.landing >= 0) return field.landing;
        }
        return -1.f;
    };
    float slow=release(60), fast=release(4);
    assert(slow>=0 && slow<.2f && fast>.8f);
    using Block=std::array<float,1920>;
    Block quiet{}, audio{};
    Controls hit;
    hit.hitL=.9f;
    auto strike=[&](int tone, bool enabled) {
        Player player;
        player.profile.pad=2;
        player.profile.v[Profile::ToneL]=tone;
        player.profile.v[Profile::Drums]=enabled;
        Block sound{};
        auto result=player.tick(quiet.data(),sound.data(),960,1,hit);
        assert((result.left>.5f)==enabled);
        return sound;
    };
    assert(strike(0,false)==quiet);
    auto kick=strike(0,true);
    for (int i=1;i<9;i++) {
        auto note=strike(i,true);
        assert(note!=quiet && note!=kick);
    }
    Player player;
    player.profile.pad=4;
    player.profile.v[Profile::Delay]=60;
    for(int i=0;i<4;++i){
        auto result=player.tick(quiet.data(),audio.data(),960,1,i?Controls{}:hit);
        assert((result.left>.5f)==(i==3));
    }
    Controls pose;
    pose.rollL=pose.rollR=.8f;
    player.profile.v[Profile::Drums]=0;
    for(int i=0;i<18;i++) player.tick(quiet.data(),audio.data(),960,1,pose);
    assert(player.field.open);
    player.profile.v[Profile::Motion]=0;
    player.tick(quiet.data(),audio.data(),960,1,pose);
    assert(!player.field.open && player.field.spread==0);
    puts("Panel: delay, wrist speed, independent drum switch and nine tones passed");
}
// Mirrors JoyField.update with identical 20 ms, dual-IMU reports.
// Reference values captured from the Swift implementation at full strength.
static void checkField() {
    for (int steps : {6,19,55}) {
        Player p;
        p.profile.pad=2;
        p.profile.v[Profile::Drums]=0;
        SwitchInput sides[2];
        float dry[1920]={}, out[1920];
        int ticks=0, closes=0;
        bool active=false;
        for (int i=0;i<140;++i) {
            double angle=.77*std::clamp(1-double(i-45)/steps,0.,1.);
            Controls c;
            for(int side:{0,1}) {
                uint8_t v[62]={};
                v[42]=i;
                int x=int(std::sin(angle)*4096)*(side==0?1:-1), z=int(std::cos(angle)*4096);
                v[48]=x; v[49]=x>>8; v[52]=z; v[53]=z>>8;
                sides[side].read(v,62,side,i*.02);
                sides[side].merge(c,i*.02);
            }
            Pulse v=p.tick(dry,out,960,1,c,false,true);
            if (p.field.open && !active && v.left>.01f) ++ticks;
            active=v.left>.01f;
            if (p.field.landing>=0) {
                ++closes;
                assert(i==(steps==6?51:steps==19?57:82));
                assert(std::abs(v.left-(steps==55?.36233532f:1.f))<.00001f);
                assert(std::abs(p.field.landing-(steps==55?.06225783f:1.f))<.00001f);
            }
        }
        assert(ticks==2 && closes==1 && !active && !p.field.closing());
        Controls stale;
        sides[0].merge(stale,3.0);
        assert(stale.rollL < -4);
    }
    Field f;
    for (int j=0;j<20;j++) f.step(.8,.02,true,true);
    assert(!f.open);
    for (int j=0;j<20;j++) f.step(.8,.02);
    assert(f.open);
    f.step(0,.02,false);
    assert(f.open && f.spread>.95f);
    for (int j=0;j<30;j++) {
        f.step(0,.02,false);
        assert(f.landing<0);
    }
    assert(!f.open);
    puts("Joy-Con field: Swift reference, double pulse, return speeds and stale IMU passed");
}

static void checkParallelFX() {
    using Block = std::array<float,1920>;
    Block input{}, fx{}, zero{};
    for (int i=0;i<960;i++)
        input[2*i]=input[2*i+1]=.33f*std::sin(i*.31f)+.19f*std::sin(i*.042f);
    Player p;
    p.profile.pad=2;
    p.profile.v[Profile::Volume]=65;
    auto step = [&](Controls c={}) {
        auto v=p.tick(input.data(),fx.data(),960,.7f,c,true);
        for (float x : fx) assert(std::isfinite(x) && std::abs(x)<=1);
        return v;
    };
    for(int i=0;i<55;i++) {
        const auto v=step();
        assert(fx==zero && v.wave>.1f);
    }
    for (int key=0; key<24; key++) {
        Controls c;
        if(key<19) c.taps=c.held=1u<<key;
        if(key==10) c.lt=1;
        if(key==11) c.rt=1;
        if(key==19) c.lx=-.82f;
        if(key==20) c.ly=.8f;
        if(key==21) c.rx=.8f;
        if(key==22) c.ry=-.65f;
        if(key==23) c.hitR=.92f;
        float peak=0;
        for(int i=0;i<5;i++){
            step(c);
            c.taps=0;
            c.hitR=0;
            for(float x:fx) peak=std::max(peak,std::abs(x));
        }
        if(peak<.003f) std::fprintf(stderr,"Silent FX %d\n",key);
        assert(peak>.003f);
        for(int i=0;i<35;i++) step();
        assert(fx==zero);
    }
    p.profile.v[Profile::DJ]=0;
    Controls key;
    key.taps=512;
    step(key);
    assert(fx==zero);
    p.profile.v[Profile::DJ]=1;
    p.profile.v[Profile::Volume]=0;
    step(key);
    assert(fx==zero);
    for (auto bit : {8,9}) {
        Player quiet;
        quiet.profile.pad=2;
        key.taps=1u<<bit;
        auto start=quiet.tick(zero.data(),fx.data(),960,.65f,key,true);
        assert((start.left>.5f)==(bit==8) && (start.right>.5f)==(bit==9));
        assert(fx==zero);
        quiet.tick(zero.data(),fx.data(),960,.65f,{},true);
        auto end=quiet.tick(zero.data(),fx.data(),960,.65f,{},true);
        assert(!end.left && !end.right);
    }
    puts("Android FX return: idle, 19 keys, 4 axes, drum, release, mute and directional pulses passed");
}
static void testProPerformance() {
  // Feed raw Switch 2 Pro shoulder reports, including release. Only the
  // instrument path should add audio. Both paths pulse the corresponding grip.
  for (bool standalone : {false,true}) for(int side : {0,1}) {
    SessionJam jam;
    SwitchInput pad;
    int attacks=0;
    bool previous=false;
    for(int i=0;i<45;i++) {
      uint8_t report[62]{};
      if(!i) report[side?4:6]=64;
      Controls c;
      pad.readButtons(report,Pro);
      pad.last=i*.02;
      pad.merge(c,pad.last);
      jam.prepare(c,c.taps,standalone,true,140,.02f);
      bool now=c.accent[side]>.1f;
      if(now && !previous) ++attacks;
      previous=now;
      assert(c.accent[1-side]==0);
      float out[1920]{};
      jam.render(out,960,48000,.65f);
      float peak=0;
      for(float v:out) peak=std::max(peak,std::abs(v));
      if(!i) assert((peak>.08f)==standalone);
      if(!standalone || i>28) assert(peak==0);
    }
    assert(attacks==(side?4:2));
  }
  for(int axis=0;axis<4;axis++) for(float x : {-1.f,1.f}) {
    SessionJam jam;
    for(int i=0;i<40;i++) {
      Controls c;
      float* axes[]={&c.lx,&c.ly,&c.rx,&c.ry};
      *axes[axis]=i<15 ? x:0;
      jam.prepare(c,0,true,true,140,.02f);
      assert((c.accent[axis/2]>.1f)==(i<4));
      float out[1920]{};
      jam.render(out,960,48000,.65f);
      SessionVoice voice;
      if(i==0) voice.render(out,960,48000,.65f,0,0,-1,140,c.rx);
      if(!i) assert(*std::max_element(out,out+1920)>.04f);
      if(i>22) for(float v:out) assert(v==0);
    }
  }
  puts("Switch 2 Pro: shoulder fills, eight stick gestures, dry music controls and release passed");
}

static void testSessionVoice() {
  for (int tap : {4,0}) {
    SessionVoice voice;
    float peak = 0, stereo = 0;
    for (int j=0; j<60; j++) {
      float out[1920]{};
      voice.render(out,960,48000,1,j==0 ? tap : 0,!tap && j<6 ? -.8f : 0,-1);
      for (int i=0; i<1920; i+=2) {
        peak = std::max(peak,std::abs(out[i]));
        stereo = std::max(stereo,std::abs(out[i+1]-out[i]));
        assert(std::isfinite(out[i]) && std::isfinite(out[i+1]));
        if (j>45) assert(out[i]==0 && out[i+1]==0);
      }
    }
    assert(peak>.03f && peak<.25f);
    if (tap==4) assert(stereo>.01f);
    float mute[1920]{};
    voice.render(mute,960,48000,0,5,1,0);
    for (float v : mute) assert(v==0);
  }
  std::array<std::array<float, 9600>,9> signatures{};
  int index=0;
  for (int key : {16,32,64,128,32768,2,4096,8192,4}) {
    SessionVoice voice;
    auto &out=signatures[index];
    voice.render(out.data(),4800,48000,1,key,0,-1);
    float energy=0;
    for (float sample : out) energy+=sample*sample;
    assert(energy>.05f);
    for (int j=0;j<index;j++) {
      float dot=0,ref=0;
      for(size_t i=0;i<out.size();i++) {
        dot+=out[i]*signatures[j][i];
        ref+=signatures[j][i]*signatures[j][i];
      }
      assert(std::abs(dot)/std::sqrt(ref*energy)<.8f);
    }
    index++;
  }
  puts("Android: nine distinct voice attacks, swipe, stereo dub, release and mute passed");
}

static void checkAndroidStage() {
  BeatGuide beat;
  for (double dt : {.50,.4,.34}) {
    beat={};
    for (int i=0;i<8;i++) {
      beat.observe(i*dt,.8f,1);
      beat.observe(i*dt+.06,0,0);
    }
    assert(beat.bpm==int(std::round(60/dt)));
    beat.observe(9,0,0);
    assert(beat.bpm==140);
  }
  for (unsigned i : {14u,15u}) {
    StickHold stick;
    unsigned held=1u<<i, taps=held;
    assert(stick.resolve(0,.25f,held,taps)==0 && !held && !taps);
    assert(stick.resolve(.12,.25f,held,taps)==0 && taps==(1u<<i));
    held=taps=1u<<i;
    assert(stick.resolve(.20,.25f,held,taps)==0 && !taps);
    float depth=0;
    for(int t=1;t<30;t++) {
      held=1u<<i;
      depth=stick.resolve(.2+t*.02,1.f,held,taps);
      if(t<9) assert(depth==0);
    }
    assert(i==14 ? depth>.99f : depth<-.99f);
    assert(stick.resolve(1,-10,held,taps)==0 && !held && !taps);
  }
  MusicStage stage;
  auto kick=stage.feedback(.1,64,0);
  auto snare=stage.feedback(.3,32,0);
  auto hat=stage.feedback(.5,16,16);
  auto rim=stage.feedback(.7,128,0);
  assert(kick[0]>kick[1] && snare[1]>snare[0] && hat[1]<snare[1] && rim[0]<kick[0]);
  assert(stage.feedback(.76,0,0)[0]>.3f && stage.feedback(.8,0,0)[0]==0);
  assert(stage.feedback(1,8,0)[1]>.8f && stage.feedback(1.08,0,0)[0]>.8f);
  int l=0,r=0,strike=0;
  stage.triggers(.01,.9f,.7f,.45f,.8f,l,r,strike);
  assert(l>r && r>0 && strike>0);
  stage.triggers(.12,0,0,.45f,.8f,l,r,strike);
  assert(strike==0 && r>0);
  stage.triggers(.22,0,0,0,.8f,l,r,strike);
  assert(l==0 && r==0 && strike==0);
  auto a=stage.lights(.1,.02f,.7f,.2f,.9f,.7f,0,1);
  auto b=stage.lights(.25,.02f,0,.1f,0,.5f,.8f,1);
  auto dark=stage.lights(.8,.02f,0,0,0,0,0,1);
  assert(a!=b && b!=dark && dark==MusicStage::Color{});
  Player p;
  p.profile.v[Profile::Delay]=60;
  float bands[]={.5f,1,.74f,.2f,.42f};
  Controls c;
  c.stage=&stage;
  c.spectrum=bands;
  float silence[1920]{}, out[1920]{};
  for (int i=0;i<4;i++) {
    auto v=p.tick(silence,out,960,.9f,c,true,true);
    assert(v.wave>.4f);
    if(i<3) assert(!v.low && !v.high);
    else {
      assert(v.low>0 && v.high>0 && v.force>0);
      assert(v.r+v.g+v.b>0);
    }
  }
  puts("Android stage: tempo, click/tilt, lights, trigger release and delayed spectrum passed");
}

static void testDeck() {
  Deck d;
  Deck::Pose pose;
  BeatGuide bpm;
  bpm.bpm=120;
  Controls c;
  double t=4.09;
  auto tick=[&](unsigned keys=0) {
    t+=.02;
    c.accent={};
    c.lt=(keys&Deck::ZL)?1:0;
    c.rt=(keys&Deck::ZR)?1:0;
    d.step(t,c,keys,0,bpm,Field{},pose,true,.65f);
    for(auto cut:d.cuts) assert(cut>=0 && cut<=2200);
  };
  auto dry=[&](){for(auto cut:d.cuts) assert(cut==0);};
  tick();dry();
  // A new bass attack starts a grid independent of system uptime.
  for(int i=0;i<9;i++)tick();
  bpm.last=.2;
  tick(Deck::L);
  assert(d.division==2 && d.cuts[2]>2000 && c.accent[0]>.8 && c.accent[1]==0);
  for(int i=0;i<8;i++)tick(Deck::L);
  dry();
  for(int i=0;i<5;i++)tick(Deck::L);
  assert(d.cuts[2]>2000);
  for(int i=0;i<15;i++)tick();
  dry();
  for(int i=0;i<110;i++)tick(Deck::Build);
  assert(d.progress==100 && d.division==8 && d.cuts[0]>1600);
  tick();dry();
  assert((d.flags&Deck::Landing) && c.accent[0]==1 && c.accent[1]==1);
  for(int i=0;i<32;i++)tick(Deck::Drop);
  assert(d.cuts[4]>1800 && d.cuts[0]==0 && d.cuts[2]>1800);
  tick();dry();
  // A bass bounce must not turn into a full-band gate, regardless of tempo.
  for(int tempo:{75,120,140,200}) {
    bpm.bpm=tempo; bpm.last+=1;
    int dips=0; bool dipped=false;
    for(int i=0;i<60;i++) {
      tick(i ? 0 : Deck::Bounce);
      assert(d.division==0 && d.cuts[3]==0 && d.cuts[4]==0);
      if(d.cuts[0]>1000 && !dipped)dips++;
      dipped=d.cuts[0]>1000;
    }
    assert(dips==3);
    dry();
  }
  bpm.bpm=120; bpm.last+=1;
  tick(Deck::Radio);assert(d.cuts[0]>1800 && d.cuts[2]==0 && d.cuts[4]>1800);
  for(int i=0;i<26;i++)tick();
  tick(Deck::Scoop);assert(d.cuts[0]==0 && d.cuts[2]>1800 && d.cuts[4]==0);
  for(int i=0;i<26;i++)tick();
  tick(Deck::Flip);
  float bass=d.cuts[0];
  for(int i=0;i<6;i++)tick(Deck::Flip);
  if(d.cuts[0]==bass)tick(Deck::Flip);
  assert(d.cuts[0]!=bass);
  for(int i=0;i<27;i++)tick();
  tick(Deck::ZL);assert(d.cuts[0]>2000 && d.cuts[4]==0);
  tick(Deck::ZR);assert(d.cuts[4]>2000 && d.cuts[0]==0);
  tick(Deck::BassLock);tick();
  assert(d.bassLock && d.cuts[0]>2000);
  tick(Deck::BassLock);tick();dry();
  c.rx=-1; c.ry=-1;tick();
  assert(d.division==2 && d.depth<.2f);
  c.rx=1;c.ry=1;tick(Deck::BeatLock);
  assert(d.division==8 && d.depth>.99f);
  c.rx=c.ry=0;tick();
  assert(d.division==8 && d.beatLock);
  tick(Deck::BeatLock);tick();dry();
  c.ly=1;tick();assert(d.cuts[0]>1900 && d.cuts[4]==0);
  c.ly=-1;tick();assert(d.cuts[4]>1900 && d.cuts[0]==0);
  tick(Deck::BassLock);tick(Deck::Reset);dry();
  tick();dry();
  c.ly=0;tick();tick();dry();
  assert(!d.bassLock && !d.beatLock);
  tick(Deck::Motion);dry();
  pose.sample=t; pose.pitch=.03f; tick(Deck::Motion);
  pose.pitch=.63f; tick(Deck::Motion);
  assert(d.cuts[0]>1800 && d.cuts[4]==0);
  pose.pitch=.03f;tick(Deck::Motion);
  assert((d.flags&Deck::Landing) && c.accent[0]==1 && c.accent[1]==1);
  pose.roll=-.6f;tick(Deck::Motion);assert(d.division==2);
  pose.roll=.6f;tick(Deck::Motion);assert(d.division==8);
  for(int i=0;i<12;i++)tick(Deck::Motion);
  assert(!d.gating);dry();
  tick(Deck::Cut);assert(d.cuts[0]==2200);
  for(int i=0;i<7;i++)tick();
  tick(Deck::BassLock);tick();assert(d.bassLock);
  t+=1;tick();dry();assert(!d.bassLock);
  tick(Deck::Motion);tick();
  assert((d.flags&Deck::Bell) && d.voiceHits==Deck::BellVoice && c.accent[1]>.8);
  dry();tick();assert(d.voiceHits==0);
  for(int i=0;i<16;i++)tick();
  c.drag=-.9f;tick();assert(c.accent[0]>.9 && d.sweep==-90);
  c.drag=.9f;tick();assert(c.accent[1]>.9 && d.sweep==90);
  c.drag=0;
  for(float v:{-1.f,1.f}) {
    d.step(t+=.02,c,0,0,bpm,Field{},pose,true,.65f,v);
    assert((d.flags&Deck::Touch) && !d.gating && d.cuts[v<0?4:0]==2200);
    assert(d.voiceHits==(v<0?Deck::RewindVoice:Deck::RiseVoice));
    d.step(t+=.02,c,0,0,bpm,Field{},pose,true,.65f,v);
    assert(d.voiceHits==0);
    for(int j=0;j<24;j++)tick();
    dry();
  }
  Deck::Modifier mod;
  unsigned down=Deck::BassLock,edge=down;
  mod.apply(t,down,edge,true);assert(!down && !edge);
  mod.apply(t+.1,down,edge,true);assert(edge==Deck::BassLock);
  down=edge=Deck::BassLock;
  mod.apply(t+.2,down,edge,true);
  down=Deck::BassLock;
  mod.apply(t+.5,down,edge,true);assert(down==Deck::Motion && !edge);
  down=0;mod.apply(t+.6,down,edge,true);assert(!down && !edge);
  puts("Android deck: beat phase, ramp, drop, masks, locks, tilt, return and stale input passed");
}

static void checkNintendoShoulders() {
    // Mac polls at 15 or 20 ms and Android typically renders 20 ms blocks.
    for (double dt : {.015, .020}) {
        UTShoulders single{}, dual{};
        float early = 0, late = 0;
        int gaps = 0, frames = 0;
        double t = 0;
        for (; t < 1.; t += dt) {
            auto l = utNintendoShoulders(&single,t,3,1,0,1,.8f,0,150);
            auto z = utNintendoShoulders(&dual,t,3,3,0,1,.8f,0,150);
            assert(l.right == 0 && z.left == z.right && z.left >= l.left && z.left <= 1);
            if (t == 0) assert(l.left > .9f && l.accent > l.weight);
            if (t > .1 && t < .35) early = std::max(early,z.left);
            if (t > .65) late = std::max(late,z.left);
            gaps += l.left == 0;
            ++frames;
        }
        assert(gaps > frames/2 && late > early + .12f);
        auto solo = utNintendoShoulders(&single,t,3,0,0,1,0,0,150);
        auto both = utNintendoShoulders(&dual,t,3,0,0,1,0,0,150);
        assert(solo.left > .6f && solo.right == 0 && both.left > solo.left);
        assert(both.left == both.right && both.weight > both.accent);
        assert(utNintendoShoulders(&dual,t+.09,3,0,0,1,0,0,150).left == 0);
    }
    UTShoulders state{};
    auto right = [&](double t, int down, int taps=0, int live=3, float level=1, float attack=0) {
        return utNintendoShoulders(&state,t,live,down,taps,level,.75f,attack,120).right;
    };
    assert(right(0,0,2) > .9f && right(.05,0) == 0 && right(.06,0) > .4f);
    assert(right(.15,0) == 0);
    assert(right(.16,2) > .9f && right(.26,2) == 0 && right(.3,2,0,3,1,.6f) > .3f);
    assert(right(.32,0,0,1) == 0 && right(.34,0) == 0); // lost R, then neutral
    assert(right(.36,2) > .9f && right(.38,2,0,3,0) == 0 && right(.4,0) == 0);
    for (int pad : {1,2,3,4}) {
        Player p;
        p.profile.pad = pad;
        p.profile.v[Profile::Delay] = 180;
        std::array<float,1920> silence{};
        Controls c;
        c.nintendo = true;
        auto tick = [&]() { return p.tick(silence.data(),nullptr,960,1,c,false,true); };
        c.taps = c.held = 2048;
        auto press = tick();
        assert(press.high > 220 && !press.low && press.right > .9f && !press.left);
        auto hd = press.nintendo();
        auto ble = switchMotor(press,Pro,false);
        assert(hd[2] == 0 && hd[3] == 1 && hd[7] != 1 && ble[1] == 16 && ble[17] == 80);
        c.taps = 0;
        p.profile.v[Profile::DJ] = 0;
        assert(!tick().high);
        c.held = 0;
        p.profile.v[Profile::DJ] = 1;
        for (int i=0; i<13; ++i) assert(!tick().high); // no delayed duplicate
        c.lt = 1;
        assert(tick().low > 220);
        c.lt = 0;
        p.profile.pad = pad % 4 + 1;
        assert(!tick().low);
    }
    puts("Nintendo ZL/ZR: click, pulsed hold, dual charge, release, disconnect and hard-off passed");
}
int main() {
    checkNintendoShoulders();
  testDeck();
  checkAndroidStage();
  testSessionVoice();
  testProPerformance();
    checkField();
    checkParallelFX();
    checkPanel();
    checkSwitch2();
    const std::array<uint8_t, 10> idle = {16, 0, 0, 1, 64, 64, 0, 1, 64, 64};
    if (Pulse{}.nintendo() != idle)
        return 4;
    for (int i = 1; i <= 1024; i++) {
        Pulse p;
        p.left = i / 1024.f;
        p.right = 0;
        p.attack = .85f;
        p.pitch = 60;
        p.accent = .84f;
        auto pair = p.nintendo(), single = p.nintendo(true);
        if (!std::equal(pair.begin() + 6, pair.end(), idle.begin() + 6))
            return 5;
        if (!std::equal(single.begin() + 2, single.begin() + 6, single.begin() + 6))
            return 6;
        if ((pair[3] >> 1) > 87 || pair[5] > 107)
            return 7;
        if (i >= 16 && single == idle)
            return 8;
    }
    printf("Switch HD: 1024 intensities, mono/stereo and neutral verified\n");
    for (int rate : {44100, 48000, 96000}) {
        Player p(rate);
        int n = rate / 50;
        std::vector<float> a(n * 2), b(n * 2);
        int peaks = 0, quiet = 0, colors = 0, diffs = 0, attacks = 0;
        for (int k = 0; k < 200; k++) {
            for (int i = 0; i < n; i++) {
                double t = (k * n + i) / double(rate);
                a[2 * i] = a[2 * i + 1] = t < 2.5 ? .64 * sin(370 * t) * exp(-12 * fmod(t, .4)) : 0;
            }
            Controls c;
            if (k == 25)
                c.taps = 1;
            auto v = p.tick(a.data(), b.data(), n, .83f, c);
            if (v.low > 55)
                peaks++;
            if (v.r + v.g + v.b > 60)
                colors++;
            if (v.hit)
                attacks++;
            if (k > 175 && !v.low && !v.high && !v.force)
                quiet++;
            if (k >= 25 && k < 35 && fabs(a[182] - b[182]) > .00001)
                diffs++;
            if (!std::isfinite(v.phase) || !std::isfinite(v.wave))
                return 2;
            auto off = v.effects(true, true, true);
            if (off[2] || off[3] || off[10] != 5 || off[21] != 5)
                return 3;
        }
        printf("%d Hz: peaks=%d colors=%d attacks=%d remix=%d quiet=%d\n", rate, peaks, colors, attacks,
               diffs, quiet);
        if (peaks < 4 || colors < 10 || !attacks || !diffs || quiet != 24)
            return 1;
    }
}
