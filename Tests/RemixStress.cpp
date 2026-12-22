// clang++ -I Sources -std=c++17 -O1 -fsanitize=undefined,bounds -fno-sanitize-recover=all Sources/Engine.cpp Tests/RemixStress.cpp -lz -o .build/stress && .build/stress
#include "Engine.h"
#include <cmath>
#include <cstdio>
#include <cassert>
#include <random>
int main(){
    std::mt19937 gen(534);
    for(int sr:{16000,44100,48000,96000,192000}){
        auto m=utRemixCreate(sr);
        float a[1024],b[1024],voice[320];
        int count=0;
        for(int i=0;i<2000;i++){
            if(i%6==0){
                auto axis=[&]{return int(gen()%201-100)*.01f;};
                unsigned buttons=(1<<(gen()%19))|(1<<(gen()%19));
                utDeck(m,axis(),fabs(axis()),fabs(axis()));
                utRemixControl(m,buttons,buttons,axis(),axis(),axis(),axis(),fabs(axis()),fabs(axis()),.97,75+gen()%125);
                for(auto& x:voice)x=axis()*.38;
                utRemixVoice(m,voice,320);
            }
            for(auto& x:a)x=sin(count++*.037);
            utRemixProcess(m,a,b,512);
            for(auto v:b)assert(std::isfinite(v)&&fabs(v)<=1);
        }
        for(int i=0;i<2*sr/512;i++)utRemixProcess(m,a,b,512);
        for(int i=0;i<1024;i++)assert(a[i]==b[i]);
        printf("%d Hz, %llu frames, combinations finite and limited, dry recovery passed\n",sr,utRemixFrames(m));
        utRemixDestroy(m);
    }
}
