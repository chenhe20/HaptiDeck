"""Studio photography / DualSense. See SOURCES.md for attribution and photographic references."""
import bpy as B
import math,sys,os,numpy as np
from math import sin,cos,pi
from mathutils import Vector,Matrix,Quaternion
from mathutils.bvhtree import BVHTree
from pathlib import Path
sys.path.insert(0,str(Path(__file__).resolve().parent))
import photofit
P=Path('.build/ds').resolve()
B.ops.wm.read_factory_settings(use_empty=True)
s=B.context.scene
B.ops.import_scene.gltf(filepath=str(P/'a.glb'))
pose=photofit.fit()
meshes=[o for o in s.objects if o.type=='MESH']
by={q.name:q for q in meshes}
s.render.engine='CYCLES'
s.cycles.samples=int(os.getenv('SAMPLES','4'));s.cycles.max_bounces=4
s.cycles.diffuse_bounces=1;s.cycles.glossy_bounces=2;s.cycles.transmission_bounces=3
s.cycles.use_denoising=True;s.render.use_persistent_data=True
s.render.resolution_x=int(os.getenv('WIDTH','1280'));s.render.resolution_y=s.render.resolution_x*9//16
s.render.resolution_percentage=100;s.render.fps=24;s.render.film_transparent=True
s.render.image_settings.color_mode='RGBA';s.render.image_settings.compression=12
s.world=B.data.worlds.new('Neutral surround');s.world.color=(.27,.30,.36)
s.view_settings.view_transform='AgX';s.view_settings.look='AgX - Medium High Contrast'
s.unit_settings.system='METRIC';s.unit_settings.scale_length=.0303
s.frame_start=1;s.frame_end=480
def mat(name,c,r=.36,grain=0,coat=0):
    a=B.data.materials.new(name);a.use_nodes=True
    a.diffuse_color=(*c,1)
    p=a.node_tree.nodes.get('Principled BSDF').inputs
    p['Base Color'].default_value=(*c,1);p['Roughness'].default_value=r
    p['Coat Weight'].default_value=coat;p['Coat Roughness'].default_value=.115
    if grain:
        t=a.node_tree;xyz=t.nodes.new('ShaderNodeTexCoord');xyz.location=(-850,0)
        noise=t.nodes.new('ShaderNodeTexNoise');noise.location=(-640,0)
        noise.inputs['Scale'].default_value=grain;noise.inputs['Detail'].default_value=1.7
        bump=t.nodes.new('ShaderNodeBump');bump.location=(-375,0)
        bump.inputs['Strength'].default_value=.35 if grain<130 else .19
        bump.inputs['Distance'].default_value=.003 if grain<130 else .0014
        t.links.new(xyz.outputs['Object'],noise.inputs[0]);t.links.new(noise.outputs[0],bump.inputs['Height'])
        t.links.new(bump.outputs[0],p['Normal'])
    return a
white=mat('Cool white PC / ABS',(.73,.76,.81),.36,252)
touch=mat('Ceramic touch surface',(.79,.81,.845),.33,312)
black=mat('Black satin surround',(.011,.013,.018),.39,230)
dark=mat('Seams',(.002,.0025,.004),.55)
poly=mat('Graphite triggers',(.019,.021,.028),.275,262,.14)
stick=mat('Textured rubber',(.021,.024,.028),.54,88)
logo=mat('Black polished emblem',(.005,.006,.009),.145,0,.38)
cap=mat('Clear polycarbonate',(.91,.951,.97),.18,0,.42)
bs=cap.node_tree.nodes.get('Principled BSDF').inputs
bs['Transmission Weight'].default_value=.58;bs['IOR'].default_value=1.475
base=mat('Key insert',(.81,.84,.855),.305,0,.28)
symbol=mat('Grey transfer',(.108,.136,.15),.35,0,.32)
printmat=mat('Laser etch',(.24,.27,.31),.38)
led=mat('Edge diffuser',(.018,.09,.35),.26)
em=led.node_tree.nodes.get('Principled BSDF').inputs
dot=mat('Player indicator',(.20,.23,.26))
dot.node_tree.nodes.get('Principled BSDF').inputs['Emission Strength'].default_value=.25
dot.node_tree.nodes.get('Principled BSDF').inputs['Emission Color'].default_value=(.6,.7,1,1)
def color(o,a):
    o.data.materials.clear();o.data.materials.append(a)
def obj(name):return next(o for o in meshes if o.name.startswith(name+'__'))
def empty(n,p):
    q=B.data.objects.new(n,None);s.collection.objects.link(q);q.location=p;q.empty_display_size=.12;return q
def attach(q,p):
    q.parent=p;q.matrix_parent_inverse=Matrix.Translation(-p.location)
def center(q):
    return sum((q.matrix_world@Vector(c) for c in q.bound_box),Vector())/8
faces='triangle square cross circle'.split()
arrows='up down left right'.split()
groups={n:empty('Actuator · '+n,(0,0,0)) for n in faces+arrows}
triggers=[];sticks=[]
for q in meshes:
    n=q.name.split('__')[0]
    M=q.matrix_world.copy();q.parent=None;q.matrix_world=Matrix.Identity(4)
    q.data.transform(M)
    for v in q.data.vertices:
        p=v.co;p.x*=1+pose[7]*min(1,max(0,(-p.z-.1)/1.55));p.z*=1+pose[8]
    a=dark
    if n in ['white-shell-left','white-shell-right','back-shell','options','create','Object_42-detail-0']:a=white
    if n=='touchpad':a=touch
    if n=='black-front-shell':a=black
    if n=='ps' and 'logo' in q.name:a=logo
    if n in ['mute','mute-mount']:a=printmat
    if n.startswith('lights'):a=led if 'surround' in q.name else dot
    if n in ('l1','r1','l2','r2'):
        a=poly
        if n.endswith('2'):
            pivot=empty(n.upper()+' hinge',(-1.62 if n=='l2' else 1.62,.025,1.385))
            attach(q,pivot);triggers.append(pivot)
    if n.endswith('-stick'):
        a=stick
        pivot=empty(n+' pivot',(-.834 if n.startswith('l') else .836,-.65,-.003))
        attach(q,pivot);sticks.append(pivot)
        q.data.materials.clear();q.data.materials.append(stick);q.data.materials.append(poly)
        for f in q.data.polygons:
            if f.center.y>-.93:f.material_index=1
        continue
    if 'ring-decal' in n:q.hide_render=True;q.hide_viewport=True
    if n in groups:
        attach(q,groups[n])
        if '__cap' in q.name:a=cap
        elif '__stem' in q.name:a=base
        elif 'overlay' in q.name or n=='left' and 'symbol' in q.name:q.hide_render=True;q.hide_viewport=True
        else:a=base
    if n.startswith('Object_') and n.split('_')[1].split('-')[0] in ['32','34','36','38','40']:a=poly
    color(q,a)
B.context.view_layer.update()
# Thin inlaid transfers follow the compound curvature of the moulded button face.
def strip(q,name,paths,a,axis=1,offset=.002,parent=None):
    tree=BVHTree.FromPolygons([v.co[:] for v in q.data.vertices],[p.vertices[:] for p in q.data.polygons])
    verts=[];polys=[]
    for pts,w,loop in paths:
        pts=[Vector(p) for p in pts]
        start=len(verts)
        for i,p in enumerate(pts):
            prev=pts[i-1] if i or loop else p
            nxt=pts[(i+1)%len(pts)] if loop or i+1<len(pts) else p
            vec=(nxt-prev).normalized()
            normal=Vector((-vec.y,vec.x))*w/2
            for xx,yy in (p-normal,p+normal):
                origin=(xx,-3,yy) if axis==1 else (xx,yy,3)
                ray=(0,1,0) if axis==1 else (0,0,-1)
                loc,_,_,_=tree.ray_cast(origin,ray)
                if loc is None:
                    print("MISS",name,xx,yy);return
                verts.append(loc-Vector(ray)*offset)
            if i or loop:
                k=start+2*i;l=start+2*((i-1)%len(pts));polys.append((l,l+1,k+1,k))
    mesh=B.data.meshes.new(name);mesh.from_pydata(verts,[],polys)
    o=B.data.objects.new(name,mesh);s.collection.objects.link(o);color(o,a)
    if parent:attach(o,parent)
    return o
def loop(r,n,phase=0):return [(r*cos(phase+i*2*pi/n),r*sin(phase+i*2*pi/n)) for i in range(n)]
for n in faces+arrows:
    q=obj(n+'__cap');x,y,z=center(q);parent=groups[n]
    if n in faces:
        # Narrow dark seating gasket below the translucent edge.
        B.ops.mesh.primitive_torus_add(major_radius=.1655,minor_radius=.0065,location=(x,y+.019,z),major_segments=72,minor_segments=10)
        ring=B.context.object;ring.name='Key seal '+n
        normal=np.array([v.co[:] for v in q.data.vertices])
        ax,az,_=np.linalg.lstsq(np.c_[normal[:,0],normal[:,2],np.ones(len(normal))],normal[:,1],rcond=None)[0]
        ring.rotation_euler=Vector((ax,-1,az)).to_track_quat('Z','Y').to_euler()
        color(ring,dark)
        a={'circle':[loop(.100,64)],'square':[loop(.111,4,pi/4)],'cross':[[(-.082,-.082),(.082,.082)],[(-.082,.082),(.082,-.082)]],'triangle':[loop(.119,3,pi/2)]}[n]
        paths=[]
        for points in a:
            closed=len(points)>2
            if len(points)<=4:
                exp=[]
                for i in range(len(points) if closed else len(points)-1):
                    u=Vector(points[i]);v=Vector(points[(i+1)%len(points)])
                    exp.extend([u.lerp(v,j/12) for j in range(12)])
                if not closed:exp.append(points[-1])
                points=exp
            paths.append(([(x+u,z+v) for u,v in points],.018 if n!='cross' else .021,closed))
        strip(q,'Transfer · '+n,paths,symbol,parent=parent)
    else:
        angle={'up':0,'down':pi,'left':pi/2,'right':-pi/2}[n]
        strip(q,'Direction · '+n,[([(x+.093*-sin(angle)+u,z+.093*cos(angle)+v) for u,v in loop(.023,3,angle+pi/2)],.016,True)],symbol,parent=parent)
strip(obj('black-front-shell'),'Microphone mark',[
    ([(x,-.375+y) for x,y in loop(.024,22)],.006,True),
    ([(-.036,-.354),(.03,-.4)],.008,False),
    ([(0,-.39),(0,-.412)],.007,False),([(-.017,-.413),(.017,-.413)],.006,False)
],printmat)
for side in (-1,1):
    shell=obj('white-shell-left' if side==-1 else 'white-shell-right')
    lines=[]
    for i in [-1,0,1]:
        if side==1:xy=[(1.20,1.484+.023*i),(1.269,1.484+.023*i)]
        else:xy=[(-1.24+.025*i,1.46),(-1.24+.043*i,1.506)]
        lines.append((xy,.009,False))
    strip(shell,'Function marks',lines,printmat)
    prefix='r' if side>0 else 'l'
    for j in (1,2):
        q=obj(prefix+str(j));c=1.58*side;y=-.19 if j==1 else .13
        paths=[[(0,.078),(0,0),(.046,0)]] if side<0 else [[(0,0),(0,.078),(.034,.078),(.048,.066),(.048,.048),(.033,.037),(0,.037)],[(.026,.037),(.052,0)]]
        paths+=[[(.07,.063),(.084,.078),(.084,0)]] if j==1 else [[(.069,.062),(.08,.077),(.108,.077),(.12,.062),(.118,.046),(.07,.003),(.12,.003)]]
        strip(q,prefix.upper()+str(j)+' relief',[([(c+.06-u,y-v+.04) for u,v in path],.010,False) for path in paths],logo,2,parent=triggers[0 if side<0 else 1] if j==2 else None)
def aim(q,p):q.rotation_euler=(Vector(p)-q.location).to_track_quat('-Z','Y').to_euler()
def light(p,col,power,w,h):
    B.ops.object.light_add(type='AREA',location=p);q=B.context.object
    q.data.shape='RECTANGLE';q.data.size=w;q.data.size_y=h;q.data.energy=power;q.data.color=col;aim(q,(0,0,0));return q
light((-3,-4,5),(1,.96,.9),430,4.4,3)
light((3,-4,1),(.83,.9,1),168,3,1.1)
light((0,2,4),(.7,.84,1),470,4,.7)
light((-4,.56,-1),(.73,.8,1),126,2.6,.55)
rim=light((4,.4,-1),(.28,.48,1),60,2,.5)
B.ops.object.camera_add();cam=B.context.object;s.camera=cam;cam.data.lens=61
cam.data.dof.use_dof=True;cam.data.dof.aperture_fstop=1.6
shots=[(40,100,(0,-.28,.02),(-3.9,-5.3,3.4),(.8,-12.2,1.77),-.125),
(100,140,(-.84,-.99,-.006),(-1.8,-1.06,-1.31),(-.16,-2.86,.88),-.22),
(140,190,(.01,-.68,.01),(-3.58,-3.29,-2.45),(3,-4.34,-1.7),.07),
(190,230,(1.62,-.02,1.51),(1.79,-.9,2.4),(-1.41,.64,2.98),-.21),
(230,270,(1.64,-.82,.73),(1.53,-2.67,.66),(-.46,-3.03,-.87),.36),
(270,310,(.05,-.77,.84),(-2.02,-1.16,-1.58),(.76,-4.9,-1.98),-.15),
(340,420,(0,-.25,0),(-5,-5.5,5.7),(.74,-14.25,2.3),-.14)]
def setup(f):
    for begin,end,p,u,v,roll in shots:
        if begin<=f<end:break
    else:return False
    t=(f-begin)/(end-begin);k=1-(1-t)**2 if begin in (40,340) else t
    if begin==340:k=1-(1-t)**3.2
    hit=math.exp(-.41*(f%10));d=Vector(u).lerp(Vector(v),k)
    if begin==340:
        e=min(1,max(0,(f-342)/36));e=e*e*(3-2*e)
        p=Vector((-1.34*e,-.32,-.064))
    cam.location=Vector(p)+d*(1-.004*hit);aim(cam,p)
    if begin==340:cam.rotation_euler.rotate_axis('Z',roll*(1-t*.66))
    else:cam.rotation_euler.z+=roll*(1-t*.66)
    cam.data.dof.focus_distance=d.length
    colors=[(.006,.115,1,1),(.004,.98,.62,1),(.83,.02,.13,1),(.32,.023,1,1)]
    col=colors[(f//20)%4]
    em['Emission Color'].default_value=col;em['Emission Strength'].default_value=2.1+hit*7
    rim.data.color=col[:3];rim.data.energy=46+hit*82
    for j,q in enumerate(sticks):
        amp=.24 if begin==100 else .023
        q.rotation_euler.x=amp*cos(f*.158+j)
        q.rotation_euler.z=amp*sin(f*.158+j)
    for q in triggers:q.rotation_euler.x=-.146*hit
    for i,n in enumerate(faces):groups[n].location.y=.034*hit if i==f//10%4 else 0
    return True
args=sys.argv[sys.argv.index('--')+1:]
if args[0]=='portrait':
    setup(405)
    cam.location=(2.38,-12.95,2.55)
    aim(cam,(0,-.05,-.12))
    cam.rotation_euler.rotate_axis("Z",-.105)
    cam.data.dof.focus_distance=(cam.location-Vector((0,-.6,.1))).length
    cam.data.dof.aperture_fstop=3
    s.render.filepath=str(P/'DualSense.png')
    B.ops.render.render(write_still=True)
elif args[0]=='save':
    for f in range(480):
        if not setup(f):continue
        for q in [cam,*groups.values(),*triggers,*sticks]:
            for key in ['location','rotation_euler']:q.keyframe_insert(data_path=key,frame=f+1)
        cam.data.dof.keyframe_insert(data_path='focus_distance',frame=f+1)
        for key in ['Emission Color','Emission Strength']:em[key].keyframe_insert(data_path='default_value',frame=f+1)
        for key in ['energy','color']:rim.data.keyframe_insert(data_path=key,frame=f+1)
    s.frame_set(90)
    B.data.texts.new('CREDITS').write(Path('film/dualsense/SOURCES.md').read_text())
    B.ops.file.pack_all()
    B.ops.wm.save_as_mainfile(filepath=str(P/'Undertone-DualSense.blend'),compress=True)
else:
    frames=range(*map(int,args)) if len(args)==2 else map(int,args)
    for f in frames:
        path=P/('f%03d.png'%f if f<340 else 'final%03d.png'%f)
        if path.exists() or not setup(f):continue
        s.render.filepath=str(path)
        B.ops.render.render(write_still=True)
