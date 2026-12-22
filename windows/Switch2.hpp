#pragma once
#include "../portable/Switch2.hpp"
#include <string>
extern "C" {
void *hd_start(int, const void *);
void hd_stop(void *);
int hd_mask(void *);
int hd_read(void *, size_t, uint8_t *);
void hd_write(void *, size_t, const uint8_t *);
}

struct SwitchRadio {
    void *radio = nullptr;
    bool pro = false;
    undertone::SwitchInput lane[3];
    ~SwitchRadio() { stop(); }
    void stop() {
        if (radio)
            hd_stop(radio);
        radio = nullptr;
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
    undertone::Controls poll(double now) {
        undertone::Controls c{};
        int mask = hd_mask(radio);
        for (int i = 0; i < 3; i++) {
            if (mask <= 0 || !(mask & (1 << i))) {
                lane[i] = {};
                continue;
            }
            uint8_t bytes[62];
            while (hd_read(radio, i, bytes))
                lane[i].read(bytes, sizeof bytes, i, now);
            lane[i].merge(c, now);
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
