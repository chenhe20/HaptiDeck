"""20 s variation. Columns 8/9 hold wrist travel on Joy-Con and LX/LY on Pro."""
from pathlib import Path
import numpy as np

path=Path('.build/show/score.bin')
score=np.fromfile(path,'<f4').reshape(1200,16)
f=np.arange(len(score))
assert (score[593:608,0]==1).all() and (score[758:995,0]==2).all()
# Answer the octave with a fifth on the adjacent cap.
score[593:608,1]=32
# Keep the first R loop, then arc the left stick up and back on the return.
score[758:858,1]=0
def sweep(a,b):
    return np.sin(np.pi*np.clip((f-a)/(b-a),0,1))**1.6
score[758:995,9]=(.64*sweep(759,811))[758:995]
score[758:995,8]=(-.55*sweep(799,850))[758:995]
assert list(np.flatnonzero(np.diff((score[:,1]==512).astype(int))>0)+1)==[504]
score.tofile(path)
