"""Arrange the controller performance in 4-beat phrases over the 152 BPM hook."""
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
s[bars(22.5,23.5),1]=4
# End the phrase on a single eighth-note pickup, lift into the drop, then
# leave one full bar untouched before the low-pass release of the old master.
s[bars(27.5,28),1]=512
s[568:995,8:10]=0
s[568:995,9]=(.50*np.sin(np.pi*progress(30.5,32))**2)[568:995]
s[858:990,5]=np.fromfile(Path('.build/show/original.bin'),'<f4').reshape(1200,16)[858:990,5]
s.tofile(score)
