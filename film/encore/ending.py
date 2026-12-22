"""Resolve the drop on two opening hits instead of cutting into a new vocal."""
import numpy as np
from pathlib import Path
root=Path('.build/show')
sr=48000
beat=sr*60/152
x=np.fromfile(root/'input.f32','<f4').reshape(-1,2)
assert len(x)==20*sr
# Reprise the hook on the last DualSense cut, with a stereo throw into the logo.
start=round(beat*32)
n=round(beat*2)
w=round(sr*.105)
hook=x[:n].copy()
hook[-w:]*=np.linspace(1,0,w)[:,None]
tail=np.zeros_like(x[start:])
tail[:n]=hook
# Short decorrelated room tails carry the final transient across the cut.
rng=np.random.default_rng(152)
length=sr
t=np.arange(length)/sr
for ch in (0,1):
    ir=rng.normal(size=length)*np.exp(-5.8*t)*np.minimum(t/.028,1)
    ir=np.convolve(ir,np.hanning(11),'same')
    ir*=.26/np.linalg.norm(ir)
    wet=np.fft.irfft(np.fft.rfft(hook[round(beat):,ch],131072)*np.fft.rfft(ir,131072),131072)
    tail[round(beat):round(beat)+72000,ch]+=wet[:72000]
for i,gain in enumerate((.30,.18,.09,.045),1):
    a=round(beat*(1+.50*i))
    hit=hook[round(beat):]
    tap=np.cumsum(np.pad(hit,((19,0),(0,0))),axis=0,dtype=np.float64)
    echo=(tap[19:]-tap[:-19])/19
    tail[a:a+len(hit)]+=gain*echo*([1,.48] if i%2 else [.48,1])
# Preserve the downbeat transient, crossfade at the zero boundary for 3 ms.
w=144
fade=np.linspace(0,1,w)[:,None]
tail[:w]=x[start:start+w]*(1-fade)+tail[:w]*fade
x[start:]=tail
np.clip(x,-.96,.96).astype('<f4').tofile(root/'input.f32')
