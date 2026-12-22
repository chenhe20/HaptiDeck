"""Run with blender -b --factory-startup -P film/studio.py -- first last."""
import bpy as b, math as m, sys, os
from mathutils import Vector
from math import sin,cos,pi
P=os.path.abspath('.build/film');os.makedirs(P,exist_ok=True)
b.ops.wm.read_factory_settings(use_empty=True)
s=b.context.scene
s.render.engine='CYCLES'; s.cycles.samples=3;s.cycles.max_bounces=3
s.cycles.use_denoising=True;s.render.use_persistent_data=True
prefs=b.context.preferences.addons['cycles'].preferences
if sys.platform=='darwin' and os.getenv('GPU'):
    prefs.compute_device_type='METAL';prefs.refresh_devices()
    for dev in prefs.devices:dev.use=dev.type=='METAL'
    s.cycles.device='GPU'
s.render.resolution_x=1600;s.render.resolution_y=900;s.render.resolution_percentage=80
s.render.film_transparent=True;s.render.fps=24;s.render.image_settings.color_mode='RGBA'
s.world=b.data.worlds.new("Cyclorama");s.world.color=(.38,.4,.52)
s.view_settings.view_transform='AgX'
s.view_settings.look='AgX - Medium High Contrast'
def mat(name,col,metal=0,r=.33):
    a=b.data.materials.new(name); a.use_nodes=True;a.diffuse_color=(*col,1)
    p=a.node_tree.nodes.get('Principled BSDF').inputs
    for k,v in [('Base Color',(*col,1)),('Metallic',metal),('Roughness',r)]:p[k].default_value=v
    return a
ivory=mat("Porcelain",(.78,.81,.87),.12,.26)
grey=mat("Satin titanium",(.26,.30,.38),.84,.22)
char=mat("Graphite",(.026,.033,.052),.62,.3)
blk=mat("Elastomer",(.009,.012,.021),.05,.44)
gloss=mat("Obsidian",(.014,.016,.025),.29,.12)
gold=mat("Copper",(.85,.29,.079),.87,.21)
led=mat("Pulse",(.09,.38,.5),.2,.2); emission=led.node_tree.nodes.get('Principled BSDF').inputs
def finish(name,a,bev=0):
    q=b.context.object;q.name=name;q.data.materials.append(a)
    for p in q.data.polygons:p.use_smooth=True
    if bev:
        w=q.modifiers.new("Radius","BEVEL");w.width=bev;w.segments=5
        q.modifiers.new("Normals","WEIGHTED_NORMAL")
    return q
def box(n,p,wh,a,r):
    b.ops.mesh.primitive_cube_add(size=1,location=p)
    q=b.context.object;q.dimensions=wh;b.ops.object.transform_apply(location=False,rotation=False,scale=True)
    return finish(n,a,r)
def cyl(n,p,r,d,a,v=.025):
    b.ops.mesh.primitive_cylinder_add(vertices=64,radius=r,depth=d,location=p)
    return finish(n,a,v)
def ring(p,r,d,a):
    b.ops.mesh.primitive_torus_add(location=p,major_radius=r,minor_radius=d,major_segments=80,minor_segments=10)
    return finish('Annulus',a)
def mesh(n,V,F,a,sub=2):
    g=b.data.meshes.new(n);g.from_pydata(V,[],F);q=b.data.objects.new(n,g);s.collection.objects.link(q)
    b.context.view_layer.objects.active=q;finish(n,a)
    w=q.modifiers.new('Continuous curvature','SUBSURF');w.render_levels=sub;w.levels=sub
    return q
# Swept shell, rounded upper deck with a concave rebate between grips.
edge=[(0,1.52),(1.55,1.51),(2.25,1.45),(2.82,1.07),(3.09,.39),(3.36,-.96),(3.33,-1.75),(3.12,-2.09),(2.78,-2.16),(2.4,-1.96),(1.8,-1.12),(1.5,-.99),(.8,-1.04),(0,-.97)]
edge=edge+[(-x,y) for x,y in reversed(edge[1:-1])]
def shell(n,profile,a,shape=edge):
    N=len(shape);V=[];F=[]
    for scale,z in profile:
        for x,y in shape: V.append((x*scale,y*scale,z-.13*max(0,-y-.9)**2))
    for j in range(len(profile)-1):
        for k in range(N):
            i=j*N+k;l=j*N+(k+1)%N;F.append((l,i,i+N,l+N))
    F.extend([tuple(range(N)),tuple(reversed(range(len(V)-N,len(V))))])
    return mesh(n,V,F,a)
shell('Chassis',[(.72,-.78),(.86,-.77),(.96,-.58),(1,-.11),(1,.02),(.99,.08),(.90,.08)],char)
shell('Light seam',[(.92,.057),(.994,.07),(.993,.135),(.90,.15)],led)
shell('Enclosure',[(.91,.128),(1,.133),(1,.23),(.98,.44),(.94,.53),(.86,.535),(.64,.54)],ivory)
for a,z,w in [(gloss,.532,1.06),(led,.58,1.025),(char,.61,1)]:
    box('Touch surface',(0,.824,z),(2.38*w,1.10*w,.145),a,.072)
for i in range(-4,5):
    box('Signal',(i*.048,.81,.69),(.023,.07+.24*abs(cos(i*1.7))*(1-abs(i)/6),.016),led,.008)
for j in range(3):
    for i in range(-5+j,6-j):cyl('Port',(i*.084,.097-j*.074,.541),.022,.012,blk,.005)
cyl('Mode',(0,-.44,.55),.184,.063,gloss);ring((0,-.44,.585),.102,.012,led)
caps=[];trigs=[];sticks=[]
for side in [-1,1]:
    x=side*1.04;y=-.518
    cyl('Well',(x,y,.53),.589,.14,char,.059)
    ring((x,y,.61),.49,.043,grey);ring((x,y,.627),.445,.022,led)
    cyl('Gimbal',(x,y,.61),.42,.066,blk)
    b.ops.object.empty_add(type='PLAIN_AXES',location=(x,y,.62));parent=b.context.object;sticks.append(parent)
    for o in [cyl('Stem',(0,0,.153),.227,.32,grey),cyl('Stick',(0,0,.36),.404,.183,blk,.06),ring((0,0,.443),.351,.042,blk),cyl('Top',(0,0,.447),.301,.032,char,.014)]+[ring((0,0,.466),.15+i*.017,.005,blk) for i in range(9)]:o.parent=parent
    for j in range(2):box('Menu',(side*1.435,.77-j*.326,.578),(.147,.235,.106),grey,.05)
    trigs.append(box('Trigger',(side*2.113,1.44,-.24),(1.16,.65,.72),gloss,.235))
    box('Shoulder',(side*2.11,1.411,.227),(1.135,.45,.244),char,.113)
    box('Rail',(side*2.11,1.62,.24),(.78,.04,.044),led,.016)
    for j in range(4):
        a=pi*j/2; u,v=cos(a),sin(a);x=side*2.206;y=.31
        if side<0:
            o=box('Direction',(x+.337*u,y+.337*v,.62),(.49,.35,.247),gloss,.079);o.rotation_euler.z=a
            o=box('Index',(x+.427*u,y+.427*v,.747),(.035,.138,.009),ivory,.004);o.rotation_euler.z=a
        else:
            x+=.48*u;y+=.48*v
            cyl('Sleeve',(x,y,.528),.245,.078,grey)
            o=cyl('Key',(x,y,.653),.213,.254,gloss,.056);caps.append(o)
            for k in range(j+1):
                q=box('Bars',((k-j/2)*.052,0,.127),(.022,.151-.024*abs(k-j/2),.009),led,.004);q.parent=o
# Linear actuator cutaway
motor=[]
for i,(r,h,a) in enumerate([(.59,.18,char),(.52,.08,grey),(.43,.21,gold),(.468,.085,gloss),(.35,.16,grey),(.27,.05,led)]):
    motor.append((cyl('Voice coil '+str(i),(2.65,-1.156,.55),r,h,a,.023),i))
for i in range(12): motor.append((ring((2.65,-1.156,.55),.435,.012,gold),2+(i-6)*.031))
def aim(q,p):q.rotation_euler=(Vector(p)-q.location).to_track_quat('-Z','Y').to_euler()
def light(p,col,power,w,h):
    b.ops.object.light_add(type='AREA',location=p);q=b.context.object
    q.data.shape='RECTANGLE';q.data.size=w;q.data.size_y=h;q.data.energy=power;q.data.color=col;aim(q,(0,0,0));return q
light((-4,-3,6),(.78,.88,1),530,5,2)
light((0,4,3),(1,.92,.84),630,6,1)
light((-5,2,0),(.18,.36,1),388,4,.62)
rim=light((4,-2,1),(.24,.83,1),240,3,1)
b.ops.object.camera_add();cam=b.context.object;s.camera=cam;cam.data.lens=54
cam.data.dof.use_dof=True;cam.data.dof.aperture_fstop=.65
# frame, exclusive end, focus, camera offset start and end, roll
shots=[(40,100,(-.1,-.17,.12),(-5,-4,6),(2,-5,10.6),-.16),
(100,140,(-1,-.52,.89),(-2,-1.45,1.41),(-.5,-1.3,2.7),.27),
(140,190,(2.65,-1.156,1.43),(3.7,-3.8,1.55),(4.9,.1,2.06),-.41),
(190,230,(2.14,1.45,-.17),(-1.32,2.75,-1.3),(1.64,2.38,.34),-.25),
(230,270,(2.16,.27,.67),(1.18,2,2),(2.1,-.92,2.12),.4),
(270,310,(0,.5,.66),(-1,-2.8,1.32),(-.25,-5,4.5),-.18),
(340,420,(-1.65,-.06,0),(-5,-3,7),(1,-3,14.55),-.13)]
s.frame_start=1;s.frame_end=480
def configure(f):
    for begin,end,p,u,v,roll in shots:
        if begin<=f<end:break
    else:return False
    t=(f-begin)/(end-begin); k=1-(1-t)**2 if begin in (40,340) else t
    hit=m.exp(-((f%10)*.44)); d=Vector(u).lerp(Vector(v),k)
    if begin==340:
        # Settle into the lock-up with both grips inside the safe area.
        e=min(1,max(0,(f-360)/35));e=e*e*(3-2*e)
        d*=1+.21*e
        p=Vector(p)+Vector((-.13*e,-.33*e,0))
    cam.location=Vector(p)+d*(1-.012*hit);aim(cam,p);cam.rotation_euler.z+=roll*(1-t*.65)
    cam.data.dof.focus_distance=d.length
    col=[(.04,1,.71,1),(.21,.21,1,1),(1,.15,.24,1),(.8,.35,1,1)][(f//20)%4]
    emission['Emission Color'].default_value=col;emission['Emission Strength'].default_value=1+hit*5
    rim.data.color=col[:3];rim.data.energy=90+hit*170
    for q,i in motor:
        q.hide_render=begin!=140;q.hide_viewport=q.hide_render
        q.location.z=.66+(.17+.124*sin(pi*t))*i+.067*hit
    for j,q in enumerate(caps):q.location.z=.653-(.098*hit if f//10%4==j else 0)
    for q in sticks:q.rotation_euler.y=.25*sin(f*.2);q.rotation_euler.x=.22*cos(f*.2)
    for q in trigs:q.rotation_euler.x=.35*hit;q.location.y=1.44-.23*hit
    return True
args=sys.argv[sys.argv.index('--')+1:]
if args[0]=='save':
    configure(394)
    for q,i in motor:q.hide_viewport=False;q.hide_render=False
    for f in range(480):
        ok=configure(f)
        if not ok:continue
        for q in [cam,*caps,*sticks,*trigs,*[a for a,i in motor]]:
            for key in ['location','rotation_euler']+(['hide_render','hide_viewport'] if q.name.startswith(('Voice coil','Annulus')) else []):q.keyframe_insert(data_path=key,frame=f+1)
        cam.data.dof.keyframe_insert(data_path='focus_distance',frame=f+1)
        for key in ['Emission Color','Emission Strength']:emission[key].keyframe_insert(data_path='default_value',frame=f+1)
        for key in ['energy','color']:rim.data.keyframe_insert(data_path=key,frame=f+1)
    s.frame_set(395)
    b.ops.wm.save_as_mainfile(filepath=P+'/Undertone.blend',compress=True)
else:
    frames=range(*map(int,args)) if len(args)==2 else map(int,args)
    for f in frames:
        path=P+'/f%03d.png'%f
        if os.path.exists(path) or not configure(f):continue
        s.render.filepath=path
        b.ops.render.render(write_still=True)
