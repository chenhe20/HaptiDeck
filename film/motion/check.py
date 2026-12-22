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
if 'Joy-Con Grip' in s.objects:
    # Verify a locked pair for the entire shot and a moving right stick.
    score=np.fromfile(Path(b.data.filepath).parents[1]/'show/score.bin','<f4').reshape(-1,16)
    grip=s.objects['Joy-Con Grip']
    stick=s.objects['Gimbal.001']
    mounts=[]
    for f in range(round(39*3600/152),995):
        s.frame_set(f)
        assert score[f,0]==1 and abs(grip.location.z)<1e-6
        assert abs(stick.rotation_euler.x-.57*score[f,5])<1e-5
        mounts.append([np.asarray(grip.matrix_world.inverted() @ s.objects['Joy-Con '+hand].matrix_world)
                       for hand in ('L','R')])
    assert np.max(np.abs(np.diff(mounts,axis=0)))<1e-5
    print('verified mounted pair and filter tracking',len(mounts),'frames')
print('verified',Path(b.data.filepath).name,len(poses),'moving frames')
