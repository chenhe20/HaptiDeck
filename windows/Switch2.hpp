#pragma once
#include "../portable/Switch2.hpp"
#include <string>
#include <deque>
extern "C" {
void *hd_start(int, const void *);
void hd_stop(void *);
int hd_mask(void *);
uint32_t hd_count(void *, size_t, int);
int hd_read(void *, size_t, uint8_t *);
void hd_write(void *, size_t, const uint8_t *);
}

struct SwitchRadio {
    void *radio = nullptr;
    bool pro = false;
    undertone::SwitchInput lane[3];
    uint8_t shoulders[3]{};
    // Store each rising report separately. A press-release-press burst
    // must survive a single WinRT callback batch or a late audio read.
    struct Edge { double time; uint32_t taps,rails,shoulders; };
    std::deque<Edge> queue[2];
    int lastMask=0;
    unsigned proMillivolts=0;
    bool proLow=false;
    // The Pro has a single BLE link but drives both grips.
    static int gripMask(int links) { return links==4 ? 3 : links; }
    void proPower(const uint8_t* bytes) {
        // Report 0x05 offset 0x1f. Advisory only, never suppress motor output.
        unsigned mv=bytes[31] | (unsigned(bytes[32])<<8);
        if(mv<1800 || mv>5000)return;
        proMillivolts=mv;
        if(mv<3200)proLow=true;
        if(mv>=3300)proLow=false;
    }
    ~SwitchRadio() { stop(); }
    void stop() {
        if (radio)
            hd_stop(radio);
        radio = nullptr;
        lastMask=0;proMillivolts=0;proLow=false;
        for(auto &q:queue) q.clear();
        for(auto &bits:shoulders) bits=0;
        for (auto &l : lane)
            l = {};
    }
    void start(bool isPro) {
        stop();
        pro = isPro;
        auto boot = undertone::switchBoot(pro);
        radio = hd_start(pro, &boot);
    }
    std::wstring label() const {
        if (!radio)
            return L"";
        switch (hd_mask(radio)) {
        case -1:
            return L"蓝牙不可用 · 检查蓝牙开关";
        case -2:
            return L"连接中断 · 请重新长按 SYNC";
        case 1:
            return L"Joy-Con 2 L";
        case 2:
            return L"Joy-Con 2 R";
        case 3:
            return L"Joy-Con 2 L + R";
        case 4:
            return L"Switch 2 Pro";
        default:
            return pro ? L"长按顶部 SYNC" : L"长按内侧 SYNC";
        }
    }
    undertone::Controls poll(double now, float sensitivity=1.f, undertone::Controls pending={}, bool paused=false) {
        undertone::Controls c{};
        int mask = hd_mask(radio);
        if(!paused && mask>0 && mask==lastMask) {
            c=pending;
            c.held=0;
            c.lt=c.rt=c.lx=c.ly=c.rx=c.ry=0;
            c.rollL=c.rollR=-10;
            c.flippedL=c.flippedR=c.unstable=c.turning=false;
        }
        // A topology change can occur between a button edge and the next
        // audio buffer. Keep pending events only for hands still present.
        if(!paused && mask>0 && lastMask>0 && mask!=lastMask) {
            int retained=mask & lastMask;
            if(retained & 1) {
                c.joyLeft=pending.joyLeft;
                c.hitL=pending.hitL;
                c.joyRails|=pending.joyRails & 3;
                c.joyShoulders|=pending.joyShoulders & 256;
            }
            if(retained & 2) {
                c.joyRight=pending.joyRight;
                c.hitR=pending.hitR;
                c.joyRails|=pending.joyRails & 12;
                c.joyShoulders|=pending.joyShoulders & 512;
            }
            c.taps=c.joyLeft | c.joyRight;
        }
        lastMask=mask;
        if(mask!=4){proMillivolts=0;proLow=false;}
        for (int i = 0; i < 3; i++) {
            if (mask <= 0 || !(mask & (1 << i))) {
                if(i<2) queue[i].clear();
                shoulders[i]=0;
                lane[i] = {};
                continue;
            }
            uint8_t bytes[62];
            // hd_read returns age in milliseconds plus one, zero for empty.
            while (int age=hd_read(radio,i,bytes)) {
                if(i==undertone::Pro)proPower(bytes);
                double at=now-.001*(age-1);
                if(at-lane[i].last>.28) shoulders[i]=0;
                lane[i].read(bytes,sizeof bytes,i,at,sensitivity);
                if(i==undertone::Pro) continue;
                auto &taps=lane[i].c.taps;
                uint8_t down=bytes[i==0?6:4];
                uint8_t edge=down & ~shoulders[i];
                shoulders[i]=down;
                // Each rail has its own SL and SR. Keep their physical identity
                // even when an equivalent shoulder action is already held.
                uint32_t rails=0, shoulder=0;
                if(edge & 32) { rails |= 1u<<(2*i); taps |= 256; }
                if(edge & 16) { rails |= 2u<<(2*i); taps |= 512; }
                if(edge & 64) { shoulder=256u<<i; taps |= shoulder; }
                if(taps && !paused) {
                    auto &q=queue[i];
                    if(q.size()>=16) q.pop_front();
                    q.push_back({at,taps,rails,shoulder});
                }
                taps=0;
            }
            lane[i].merge(c, now);
            if(i==undertone::Pro) continue;
            auto &q=queue[i];
            if(paused) q.clear();
            while(!q.empty() && now-q.front().time>.16) q.pop_front();
            auto &hand=i==0?c.joyLeft:c.joyRight;
            if(!q.empty() && !hand) {
                auto press=q.front(); q.pop_front();
                hand=press.taps;
                c.taps|=hand;
                c.joyRails|=press.rails;
                c.joyShoulders|=press.shoulders;
            }
        }
        return c;
    }
    void send(undertone::Pulse p) {
        if (!radio)
            return;
        int mask = hd_mask(radio);
        if (mask <= 0)
            return;
        for (int i = 0; i < 3; i++)
            if (mask & (1 << i)) {
                auto bytes = undertone::switchMotor(p, i, mask != 3);
                hd_write(radio, i, bytes.data());
            }
    }
};
