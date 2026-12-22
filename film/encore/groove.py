"""Arrange the controller performance in 4-beat phrases over the 152 BPM hook."""
import os
import numpy as np
from pathlib import Path
score=Path('.build/show/score.bin')
s=np.fromfile(score,'<f4').reshape(1200,16)
f=np.arange(1200)
def at(beat):return round(beat*3600/152)
def bars(a,b):return (f>=at(a))&(f<at(b))
def progress(a,b):return np.clip((f-at(a))/(at(b)-at(a)),0,1)
s[:995,:12]=0
s[284:568,0]=1
s[568:995,0]=2
# One short scratch just before the answer. Clear space for the melody at beat 8.
u=progress(3,5)
s[:,2]=np.cos(u*2*np.pi)*progress(2.5,3)*(1-progress(5,5.5))
s[:,3]=-.40*np.sin(2*np.pi*u)
s[:,4]=.54*np.sin(np.pi*progress(6.8,7.98))**2
# Kick on the downbeats, rim on the backbeats. Leave beat 17 unanswered.
for hand,notes in enumerate([[(12,.76),(14,.63),(16,.84),(18,.63),(20,.76)],[(13,.66),(15.5,.48),(16,.62),(19,.60),(21,.66)]]):
    s[:,10+hand]=100
    for beat,power in notes:
        i=at(beat)
        x=f-i
        s[i,6+hand]=power
        s[:,8+hand]+=power*(np.exp(-(x/2.8)**2)-.66*np.exp(-((x+5)/3.6)**2)-.32*np.exp(-((x-5)/3.4)**2))
        s[i:,10+hand]=f[i:]-i
punch=os.getenv('PUNCH')=='1'
if punch:
    # Grab the downbeat attack and repeat it six times before switching pads.
    s[bars(10+1/6,11+1/6),1]=8
    s[:,4]*=1.14
    s[bars(22,23.75),1]=4
    s[bars(27.25,28.25),1]=512
else:
    s[bars(22.5,23.5),1]=4
    s[bars(27.5,28),1]=512
# Lift into the drop and leave one full bar untouched before the filter.
s[568:995,8:10]=0
s[568:995,9]=((7/12 if punch else .50)*np.sin(np.pi*progress(30.5,32))**2)[568:995]
s[858:990,5]=np.fromfile(Path('.build/show/original.bin'),'<f4').reshape(1200,16)[858:990,5]
if punch and os.getenv('GRIP')=='1':
    # Hand the same right-stick sweep to the mounted pair on beat 39.
    s[at(39):995,0]=1
if os.getenv('FIELD')=='1':
    # Three strikes, then two identical openings with contrasting returns.
    def ease(a,b):
        x=progress(a,b)
        return x*x*(3-2*x)
    s[at(15):568,1]=0
    s[at(15):568,6:10]=0
    for j in range(2):
        s[at(15):568,10+j]=f[at(15):568]-at(14-j)
    angle=.90*(ease(15,16.25)-progress(16.55,19.30)+ease(19.65,20.75)-ease(21.49,21.98))
    s[284:568,12]=angle[284:568]
    s[284:568,13]=-1
s.tofile(score)
