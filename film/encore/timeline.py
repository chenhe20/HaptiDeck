"""15 s edit. All cues share the 60 Hz clock used by the app and Blender."""
import numpy as np
from pathlib import Path
root=Path('.build/show')
F=3600/152
f=np.arange(1200)
b=f/F
def frame(beat): return round(beat*F)
def span(a,z): return (f>=frame(a)) & (f<frame(z))
def arch(a,z): return np.sin(np.pi*np.clip((b-a)/(z-a),0,1))*span(a,z)
# Models overlap on the timeline for the three match cuts at the drop.
kind=np.select([span(12,20)|span(28,30),span(20,28)|span(30,32)],[1,2],default=0)
left=np.zeros(1200)
right=left.copy()
for beat in [12.5,14.5,16.5,18,19,28.5,29.5]: left[frame(beat)]=.98
for beat in [13.5,15.5,16.5,18.5,19.5,29,29.5]: right[frame(beat)]=.97 if beat==15.5 else .76
# A single backspin and release. Stay inside the mixer's recorded history.
u=np.clip((f-frame(2))/(frame(5)-frame(2)),0,1)
pos=np.cos(u*2*np.pi)*np.clip((f-35)/8,0,1)*np.clip((129-f)/8,0,1)
touch=-np.sin(2*np.pi*u)*.38
# Repeat a syllable then allow one dry beat before the next gesture.
key=span(8.3,9.25)*8+span(21.3,22.8)*512
cut=.965*arch(24,27.97)**1.55
trigger=.68*arch(10,11.67)
# A damped physical response for each half. Start the backswing before contact.
def strokes(sequence):
    rebound=np.zeros(len(f))
    age=np.full(len(f),100.)
    for i in np.flatnonzero(sequence):
        x=f-i
        attack=np.exp(-((x+5)/3.6)**2)
        rebound+=sequence[i]*(np.exp(-(x/2.8)**2)-.66*attack-.32*np.exp(-((x-5)/3.4)**2))
        age[i:]=x[i:]
    return rebound,age
sl,al=strokes(left)
sr,ar=strokes(right)
# Opening, scratch release and closing chord. Drive the shell in Blender and
# use the same anchors to release the dust and pressure fronts in Metal.
impulses=np.zeros((1200,2))
for at,side in [(0,2),(.5,0),(1,1),(1.5,2),(5,2),(6,0),(6.5,1),(7,2),(32,2),(32.5,0),(33,1),(34,2)]:
    impulses[frame(at)]=[side!=1,side!=0]
hl=strokes(impulses[:,0])[1]
hr=strokes(impulses[:,1])[1]
data=np.column_stack([kind,key,pos,touch,trigger,cut,left,right,sl,sr,al,ar,hl,hr,impulses])
assert data.shape==(1200,16) and np.isfinite(data).all()
data.astype('<f4').tofile(root/'score.bin')
