import math, struct, wave
rate=44100
with wave.open('.build/beats.wav','wb') as f:
    f.setparams((2,2,rate,0,'NONE','NONE'))
    for i in range(4*rate):
        t=i/rate
        a=(t-.5)%0.5
        kick=math.sin(2*math.pi*(61*a+1.9*(1-math.exp(-a*62))))*math.exp(-a*25)
        v=int(4700*kick) if .5<=t<3.5 else 0
        f.writeframesraw(struct.pack('<hh',v,v))
