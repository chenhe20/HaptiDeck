"""Rejoin the 20 s master at the common dry beat, before encoding either cut."""
from pathlib import Path
import numpy as np
import shutil,sys
a,b=map(Path,sys.argv[1:])
out=Path('.build/chorus/session/.build/show')
out.mkdir(parents=True,exist_ok=True)
join=545
def read(root,name):
    return np.fromfile(root/name,'<f4').reshape(1200,-1)
# The two masters must agree sample for sample across the cut. No time stretch.
assert np.array_equal(read(a,'input.f32')[:join],read(b,'input.f32')[:join])
assert np.array_equal(read(a,'output.f32')[543:join],read(b,'output.f32')[543:join])
for name in ['panel0.png','panel474.png','panel758.png','DualSense.blend','Joy-Con.blend','Switch-Pro.blend']:
    shutil.copyfile(a/name,out/name)
for name in ['input.f32','output.f32','controls.bin','actions.bin']:
    head,tail=read(a,name),read(b,name)
    if name=='controls.bin':
        tail[:,8]+=head[join-1,8]-tail[join-1,8] # keep the vortex rotating through the edit
    head[join:]=tail[join:]
    head.tofile(out/name)
# Preserve SwiftUI's actual scope and gesture labels for each sound.
with open(out/'meter.bin','wb') as dst:
    stride=1248*380*4
    for src,i,j in [(a,0,join),(b,join,1200)]:
        with open(src/'meter.bin','rb') as inp:
            inp.seek(stride*i)
            for _ in range(i,j):
                pixels=inp.read(stride)
                assert len(pixels)==stride
                dst.write(pixels)
score=read(a,'score.bin')
score[join:]=0
score[join:758,0]=1
score[758:995,0]=2
score[995:1042,0]=1
actions=read(b,'actions.bin')
controls=read(b,'controls.bin')
score[join:,1]=actions[join:,0]
score[join:,2:4]=controls[join:,4:6]
score[join:,5]=controls[join:,7]
score[join:,10:14]=100
# Map the return to full-band drums to the matching moving shells.
for at,ch in [(996,0),(1020,1),(1044,2),(1067,0),(1091,1),(1115,2)]:
    for lane in ([0,1] if ch==2 else [ch]):
        x=np.arange(1200)-at
        if at<1042:
            score[:,8+lane]+=.85*(np.exp(-(x/2.8)**2)-.66*np.exp(-((x+5)/3.6)**2)-.32*np.exp(-((x-5)/3.4)**2))
            col=10+lane
        else:
            score[at,14+lane]=1
            col=12+lane
        score[at:,col]=x[at:]
score.tofile(out/'score.bin')
