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
pulse=os.getenv("PULSE")=="1"
if pulse:
    # Keep the player's click intact. Body time zero is the first downbeat.
    master=np.fromfile(score.with_name("master.f32"),"<f4").reshape(-1,2)
    assert len(master)==960000 and np.isfinite(master).all()
    lead=18*800
    master[:lead].tofile(score.with_name("intro.f32"))
    np.pad(master[lead:],((0,lead),(0,0))).tofile(score.with_name("input.f32"))
    s[995:]=0
    for i,hand in [(996,2),(1020,0),(1043,1)]:
        for side in ([0,1] if hand==2 else [hand]):
            s[i,14+side]=1
    s[:,5]=.93*np.sin(np.pi*progress(36,41.8))**2
else:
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
if os.getenv('RUSH')=='1':
    # Short responses between phrases; clear all additional gestures before the final sweep.
    def arch(a,b):return np.sin(np.pi*progress(a,b))**2
    s[bars(1.4,2.22),1]=4
    s[:,4]+=.44*arch(5.75,6.6)
    s[bars(8.35,9.8),1]=16384
    s[:,13]=.78*arch(8.35,9.8)
    i=at(13.5)
    s[i,7]=.51
    x=f-i
    s[284:350,9]+=(.50*np.exp(-(x/2.2)**2)-.21*np.exp(-((x+4)/2.5)**2))[284:350]
    s[i:568,11]=f[i:568]-i
    s[bars(22.55,23.15),1]=32
    s[:,5]+=.65*arch(24.5,26.15)
    s[:,8]+=.71*arch(29.65,30.65)-.68*arch(33.0,34.05)
    s[:,9]+=.35*arch(34.2,35.25)
    for i,hand in [(1.4,1),(5.95,1),(8.4,0),(10.2,1),(42.1,0),(42.55,1)]:
        s[at(i),14+hand]=.84
if os.getenv('VARIETY')=='1':
    # Trade repeats for different physical controls on the same subdivisions.
    s[:at(6.7),4]=0
    s[bars(5.75,6.54),1]=16
    s[at(5.95),14:16]=(.84,0)
    s[at(13.5),7]=0
    s[284:350,9]-=(.50*np.exp(-(x/2.2)**2)-.21*np.exp(-((x+4)/2.5)**2))[284:350]
    s[at(13):568,11]=f[at(13):568]-at(13)
    s[bars(13.5,13.98),1]=32
    s[bars(22.55,23.4),1]=4
    # Pitch flick, Y scratch, then a short R-stick echo before the long filter.
    s[at(33):858,8:10]=0
    s[bars(33,33.78),1]=1
    s[bars(34.2,35.1),1]=32768
if pulse:
    # Squeeze left, add right, hold both for two beats, then let go together.
    s[at(32):858,1]=0
    s[bars(32,35),1]=1024
    s[bars(33,35),1]=3072
s.tofile(score)
