"""Re-open each delivered Blender scene and verify it against the exported rig."""
import bpy as b, numpy as np
from pathlib import Path
s=b.context.scene
s.camera.data.dof.use_dof=False
obj=[q for q in s.objects if not q.hide_render and q.type in ('MESH','CURVE','FONT')]
poses=np.fromfile(Path(b.data.filepath).with_suffix('.pose'),'<f4').reshape(-1,len(obj),4,4).transpose(0,1,3,2)
assert s.frame_end+1-s.frame_start==len(poses)
assert np.isfinite(poses).all()
for i in range(0,len(poses),11):
    s.frame_set(s.frame_start+i)
    current=np.asarray([q.matrix_world for q in obj])
    np.testing.assert_allclose(current,poses[i],atol=1e-5)
assert (np.abs(np.diff(poses,axis=0)).max(axis=(1,2,3))>1e-5).all()
print('verified',Path(b.data.filepath).name,len(poses),'moving frames')
