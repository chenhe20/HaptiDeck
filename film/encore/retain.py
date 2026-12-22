"""Use the original chorus master except for the two re-performed phrases."""
from pathlib import Path
import numpy as np
import sys

old=Path(sys.argv[1])
show=Path('.build/show')
def frames(p):
    return np.fromfile(p,'<f4').reshape(1200,-1)
assert np.array_equal(frames(show/'input.f32'),frames(old/'input.f32'))
master=frames(old/'output.f32').reshape(-1,2)
take=frames(show/'output.f32').reshape(-1,2)
for start,stop in [(591,635),(758,858)]:
    region=slice(start*800,stop*800)
    fade=np.ones((stop-start)*800,dtype='f')
    fade[:800]=np.sin(np.linspace(0,np.pi/2,800))**2
    fade[-1600:]=np.cos(np.linspace(0,np.pi/2,1600))**2
    master[region]+=(take[region]-master[region])*fade[:,None]
assert np.max(np.abs(master))<=1 and np.isfinite(master).all()
master.tofile(show/'output.f32')
