#pragma once
#include <algorithm>
#include <array>
#include <cmath>

namespace undertone {
// Keep the phase thresholds, palette and trigger envelopes in sync with
// Sources/Stage.swift. The analysis clock advances by audio frames, not UI ticks.
struct Stage {
    using Color = std::array<double,3>;
    enum Phase { Silent, Warm, Groove, Build, Gap, Drop } phase = Silent;
    double lastInput=-10;
    double last=-1, lastHit=-10, lastDrop=-10, lastSound=-10, lastBass=-10, start=-1;
    double old=0, rolling=0, fast=0, pulse=0, build=0, recentAir=0, averageAir=0;
    double returnWindow=-1;
    unsigned hits=0;
    bool hadBass=false;
    struct Trigger {
        double end=-1, lastHit=-1, lastUpdate=-1, body=0;
        int left=0, strength=0;
    } trigger;

    template<class P>
    void update(P& p, double now, double input, double bass, double air,
                double brightness, double force) {
        const double dt=last<0 ? .021 : std::clamp(now-last,0.,.5);
        last=now;
        const double accent=std::max({p.attack,p.left,p.right,p.impact});
        if (input>.0003 || accent>.01) {
            lastSound=now;
            if (start<0) start=now;
        }
        const double level=std::min(1.,.65*bass+.32*air+.27*input);
        fast+=(level-fast)*(1-std::exp(-dt/.21));
        rolling+=(level-rolling)*(1-std::exp(-dt/2.4));
        const double pause=now-lastBass;
        pulse*=std::exp(-dt/.115);
        if (accent>.055 && old<.055 && now-lastHit>.21) {
            lastHit=now; ++hits; pulse=std::min(1.,.44+accent*1.6);
        }
        old=accent;
        if (hadBass && pause>.75 && pause<5) returnWindow=now+.18;
        if (now<returnWindow && bass>.30 && (accent>.14 || now-lastHit<.13)
            && now-lastDrop>3.2) {
            lastDrop=now; returnWindow=-1;
        }
        if (bass>.24) { lastBass=now; hadBass=true; }
        if (now==start) recentAir=averageAir=air;
        recentAir+=(air-recentAir)*(1-std::exp(-dt/.11));
        averageAir+=(air-averageAir)*(1-std::exp(-dt/1.1));
        if (recentAir>.065 && recentAir>averageAir*1.27 &&
            (fast>rolling*1.2 || bass<.2) && now-start>.8)
            build=std::min(1.,build+dt*.9);
        else build=std::max(0.,build-dt*.62);
        if (now-lastSound>.38) {
            phase=Silent; start=-1; build=0;
            if (now-lastSound>5) { hadBass=false; hits=0; }
        } else if (now-lastDrop<.74) { phase=Drop; build=0; }
        else if (build>.53) phase=Build;
        else if (hadBass && now-lastBass>.68 && bass<.12) phase=Gap;
        else phase=now-lastHit<1.25 || fast>.28 ? Groove : Warm;

        static constexpr Color palette[]={{80,0,175},{255,0,48},{0,204,170},{208,8,255}};
        static constexpr Color flash[]={{255,28,7},{0,255,150},{255,8,114},{255,148,0}};
        static constexpr Color tint={255,28,165};
        const double breath=.5+.5*std::sin(now*1.8);
        Color base{};
        double gain=std::min(1.,.12+.35*fast+.76*pulse);
        switch (phase) {
        case Silent: break;
        case Warm: base={35+40*breath,4,95+55*breath}; gain=.76; break;
        case Gap: base={5,1,10+14*air}; gain=.76; break;
        case Groove: base=palette[hits/4%4]; break;
        case Build: base={255,40+120*build,80*(1-build)}; gain=std::min(1.,build+.22*pulse); break;
        case Drop: base=now-lastDrop<.105 ? Color{255,245,232} : Color{255,23,3}; gain=1; break;
        }
        auto channel=[&](int i) {
            const double mix=phase==Groove ? pulse*.88 : 0;
            const double wet=std::clamp(double(p.wet),0.,1.);
            const double color=base[i]*(1-mix)+flash[hits%4][i]*mix;
            return int(std::clamp((color*(1-wet)+tint[i]*wet)*gain*brightness,0.,255.));
        };
        p.r=channel(0); p.g=channel(1); p.b=channel(2);
        p.hit=p.force=p.rest=0;
        // One missing WASAPI packet must not drop both trigger walls.
        // Explicit disable, real silence and controller release still win.
        if (force<=0 || (input<=.0003 && (!trigger.left || now-lastInput>.100))) {
            trigger={}; return;
        }
        if(input>.0003)lastInput=now;
        p.rest=std::max(1,int(std::round(force*4.2)));
        trigger.body=std::max(bass,trigger.body*.86);
        int target=std::min(7,p.rest+int(std::round(trigger.body*force*4.6)));
        if (now-trigger.lastUpdate>.085 || target>trigger.left) {
            trigger.left=target; trigger.lastUpdate=now;
        }
        if (p.attack>.17 && now-trigger.lastHit>.14) {
            trigger.lastHit=now; trigger.end=now+.082;
            trigger.strength=std::min(7,p.rest+std::max(1,int(std::round(p.attack*force*5))));
        }
        p.force=trigger.left;
        if (now<trigger.end) p.hit=trigger.strength;
    }
};
}
