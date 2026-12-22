"""Original short, low-level bass and kick sequence for local smoke checks."""
import math, struct, wave
rate=44100
with wave.open('.build/kick.wav','wb') as f:
    f.setparams((2,2,rate,0,'NONE','NONE'))
    for i in range(rate*6):
        t=i/rate
        k=t%0.5
        x=t%1
        freq=[55,55,49,65,55,49][int(t)]
        bass=math.sin(2*math.pi*freq*x)+0.28*math.sin(4*math.pi*freq*x)
        strike=math.sin(2*math.pi*(66*k+2.8*(1-math.exp(-k*48))))*math.exp(-k*20)
        y=0.125*bass*min(1,x*40)*max(0,min(1,5-6*x))+0.23*strike
        v=int(y*32767)
        f.writeframesraw(struct.pack('<hh',v,v))
