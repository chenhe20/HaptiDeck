#include "Player.hpp"
#include <cstdio>
using namespace undertone;
int main() {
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
