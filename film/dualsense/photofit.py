"""Landmark fit in 1100px-wide image space. Run inside Blender after loading the unmodified GLB."""
import bpy as b
import numpy as np
from mathutils import Vector

def points(name):
    q=next(o for o in b.context.scene.objects if o.name.startswith(name+'__'))
    return np.array([list(q.matrix_world@v.co) for v in q.data.vertices])

def fit():
    labels='triangle square cross circle up down left right options create right-stick left-stick ps mute'.split()
    v=np.array([(points(n).min(0)+points(n).max(0))*.5 for n in labels])
    v[10:12,1:]=-1.06,0
    marks=np.array([[851,152],[779,224],[849,297],[920,225],[233,168],[232,265],[185,218],[281,218],[775,115],[311,108],[704,359],[376,352],[541,347],[541,409]])
    body=np.concatenate([points(n) for n in ('back-shell','white-shell-right','white-shell-left','black-front-shell','r1','l1')])
    def project(v,x):
        a,b,c,xx,yy,f,r,w,l=x
        V=v.copy()
        V[:,0]*=1+w*np.clip((-v[:,2]-.1)/1.55,0,1)
        V[:,2]*=1+l
        from mathutils import Quaternion
        V=V@np.array(Quaternion(Vector((a,b,c))).to_matrix()).T
        return V[:,[0,2]]*[1,-1]*f/(1+V[:,1:2]*r)+[xx,yy]
    def errors(x):
        u=project(body,x)
        return np.r_[(project(v,x)-marks).ravel(),u.min(0)-[91,45],u.max(0)-[980,645],x[7:]*130]
    x=np.array([.005,.01,.02,539,354,174,.10,0,0])
    for _ in range(10):
        J=np.stack([(errors(x+d)-errors(x-d))/.0002 for d in np.eye(9)*.0001],axis=1)
        x+=np.linalg.lstsq(J,-errors(x),rcond=None)[0]
    print('REFIT',x,'RMS px',np.mean(errors(x)[:28]**2)**.5)
    return x
