"""Original 152 BPM dance cut. Optional local 20 s excerpt starts on a downbeat."""
from pathlib import Path
import argparse,subprocess
import numpy as np
args=argparse.ArgumentParser()
args.add_argument('--audio',type=Path,help='Local audio cleared for the target distribution')
args.add_argument('--start',type=float,default=0,help='First downbeat in seconds')
opt=args.parse_args()
out=Path('.build/show/input.f32')
out.parent.mkdir(parents=True,exist_ok=True)
sr=48000
if opt.audio:
    raw=subprocess.check_output(['ffmpeg','-v','error','-ss',str(opt.start),'-i',str(opt.audio),
        '-t','20','-vn','-ac','2','-ar',str(sr),'-f','f32le','-'])
    if len(raw)!=20*sr*8:raise SystemExit('Need 20 seconds after the start marker')
    signal=np.frombuffer(raw,dtype='<f4')
    if not np.isfinite(signal).all():raise SystemExit('Invalid audio')
    # Lossy source files can decode above full scale. Leave room for the mix.
    (signal*min(1,.84/max(.001,float(np.max(np.abs(signal)))))).astype('<f4').tofile(out)
    raise SystemExit
beat=60/152
rng=np.random.default_rng(211)
tau=2*np.pi
mix=np.zeros((20*sr,2))
def put(b,y,pan=0):
    i=round(sr*beat*b);n=min(len(y),len(mix)-i)
    if n>0:mix[i:i+n]+=y[:n,None]*np.sqrt([1-pan,1+pan])
def time(sec):return np.arange(round(sr*sec))/sr
def envelope(t,attack,decay):
    return np.minimum(1,t/attack)*np.minimum(1,(t[-1]-t)/.015)*np.exp(-decay*t)
def high(t):
    x=rng.normal(0,1,len(t))
    return np.diff(x,prepend=x[0])*.68
def freq(note):return 440*2**((note-69)/12)
# Off-beat sub, tuned kick and short stereo handclaps.
for b in range(44):
    if b in [15,31,39,43]:continue
    side=(-1)**(b+1)*(.93 if 20<=b<32 else .31)
    hits=[0,.75] if b in [0,6,13,18,24,34,42] else [0]
    for off in hits:
        t=time(.33)
        kick=.83*np.sin(tau*(49*t+2.65*(1-np.exp(-61*t))))*envelope(t,.0007,13)
        kick+=.09*high(t)*np.exp(-410*t)
        put(b+off,kick*(.72 if off else 1),side)
    if b%2:
        for j in range(3):
            t=time(.21)
            noise=rng.normal(size=len(t))
            noise=np.convolve(noise,[.24,.5,.26],'same')-.22*np.roll(noise,4)
            put(b+j*.017,(noise*.166+.119*np.sin(tau*205*t))*envelope(t,.001,21+j*17),(j-1)*.55)
    for at in ([.25,.5,.667,.833] if b%4==3 else [.5]):
        t=time(.125)
        put(b+at,.079*high(t)*envelope(t,.0003,37 if at==.5 else 86),.52*(-1)**b)
    note=[30,30,26,28,30,30,33,28,30,26,28][b//4]
    t=time(.366);p=tau*np.cumsum(freq(note)*(1+.49*(b%4==3)*np.clip((t-.144)*7,0,1)))/sr
    sub=.47*np.tanh(1.21*np.sin(p)+.29*np.sin(2*p)+.17*np.sin(3*p))*envelope(t,.026,3.4)
    put(b+.16,sub,side*.79)
# Syncopated FM brass calls over a short, wide chord stab.
for bar,root in enumerate([54,54,50,52,54,54,57,52,54,50,52]):
    base=bar*4
    for n in [0,7,12,15 if root==54 else 16]:
        t=time(.37);p=tau*t*freq(root+n)
        for side in [-1,1]:
            y=sum(np.sin(p*j*(1+side*.003))/j for j in range(1,7))
            put(base+.04,.052*y*envelope(t,.009,8),side*.8)
    call=[(0,12),(.75,19),(1.5,17),(2.25,12),(2.75,15),(3.5,7)] if bar%2==0 else [(0,12),(.5,7),(1,12),(1.75,24),(2.5,19)]
    for n,(at,semitone) in enumerate(call):
        t=time(.35)
        p=tau*freq(root+semitone)*(t+.0017*(1-np.exp(-85*t)))
        y=(np.sin(p+1.4*np.sin(p*2)*np.exp(-20*t))+.31*np.sin(2*p)+.23*np.sin(p*.5))*envelope(t,.004,10)
        for j in range(3):
            put(base+at+j*.75,y*.207*.32**j,(-1)**(n+j)*(.28+j*.22))
for mark in [4,10,16,20,26,32,40,44]:
    t=time(beat*1.6);a=(t/t[-1])**2
    woosh=np.convolve(rng.normal(size=len(t)),np.ones(8)/8,'same')*a*.148
    put(mark-1.6,woosh,-.76);put(mark-1.57,woosh,.76)
    t=time(.47)
    put(mark,.11*high(t)*envelope(t,.003,12))
# Two closing impacts become a chord as the repository card resolves.
for at in [44,44.75]:
    t=time(1.85)
    put(at,.62*np.sin(tau*(46.25*t+2*(1-np.exp(-51*t))))*envelope(t,.001,4))
    for j,n in enumerate([54,61,66,69,76]):
        put(at,.073*np.sin(tau*freq(n)*t)*envelope(t,.005,2.7),.37*(j-2))
mix=np.tanh(mix*1.36)*.91
mix[:180]*=np.linspace(0,1,180)[:,None]
mix[-sr:]*=np.linspace(1,0,sr)[:,None]
mix.astype('<f4').tofile(out)
