#define _WIN32_WINNT 0x0A00
#define NOMINMAX
#include "Loopback.hpp"
#include "../portable/Player.hpp"
#include <cstdio>
int main(int argc,char**) {
    CoInitializeEx(nullptr,COINIT_APARTMENTTHREADED);
    int status=1;
    {
        Loopback capture;
        for(int i=0; i<150 && !capture.rate;++i){
            if (!capture.ensure(argc==1)) break;
            MSG m;
            while(PeekMessageW(&m,nullptr,0,0,PM_REMOVE)) DispatchMessageW(&m);
            Sleep(10);
        }
        printf("isolated=%d rate=%d\n",capture.isolated,capture.rate);
        if (!capture.rate) return 2;
        undertone::Player engine(capture.rate);
        std::vector<float> pcm;
        int frames=0, lit=0, rumble=0,blocks=0,active=0;
        float peak=0;
        for(int i=0;i<150;++i){
            Sleep(14);
            if(!capture.read(pcm)) return 3;
            frames+=int(pcm.size()/2);
            for(size_t j=0;j<pcm.size();){
                int n=std::min(int(pcm.size()-j)/2,capture.rate/50);
                auto p=engine.tick(&pcm[j],nullptr,n,.54f);
                peak=std::max(peak,p.wave);
                lit+=p.r+p.g+p.b>0;rumble+=p.low+p.high>0;
                active+=p.wave>.01f;blocks++;
                j+=n*2;
            }
        }
        printf("frames=%d peak=%.6f blocks=%d waveform=%d RGB=%d motors=%d\n",frames,peak,blocks,active,lit,rumble);
        status=frames?0:4;
    }
    CoUninitialize();
    return status;
}
