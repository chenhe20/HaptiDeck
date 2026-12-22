"""Two Nintendo studio rigs. Surfaces and controls are procedural Blender geometry.
Measured front-view landmarks and material references are listed in README.md."""
from pathlib import Path
import math,sys,json,os
from math import pi,sin,cos,sqrt
import bpy as b
from mathutils import Vector,Matrix
from bpy_extras.object_utils import world_to_camera_view
P=Path('.build/show').resolve();P.mkdir(exist_ok=True,parents=True)
args=sys.argv[sys.argv.index('--')+1:]
joy=args[0]=='joy'
b.ops.wm.read_factory_settings(use_empty=True)
s=b.context.scene;s.render.engine='CYCLES';s.cycles.samples=int(os.environ.get('SAMPLES','20'))
s.cycles.max_bounces=5;s.cycles.diffuse_bounces=2;s.cycles.glossy_bounces=3
s.cycles.use_denoising=True;s.render.use_persistent_data=True
s.render.film_transparent=True;s.render.resolution_x=1800;s.render.resolution_y=1200
s.render.resolution_percentage=100;s.render.image_settings.color_mode='RGBA'
s.view_settings.view_transform='AgX';s.view_settings.look='AgX - Medium High Contrast'
s.world=b.data.worlds.new('Cyclorama');s.world.color=(.33,.37,.46)
s.unit_settings.system='METRIC';s.unit_settings.scale_length=.025
def polymer(n,c,rough=.36,grain=0,coat=0):
    a=b.data.materials.new(n);a.use_nodes=True;a.diffuse_color=(*c,1)
    t=a.node_tree;bs=t.nodes.get('Principled BSDF').inputs
    bs['Base Color'].default_value=(*c,1);bs['Roughness'].default_value=rough
    bs['Coat Weight'].default_value=coat;bs['Coat Roughness'].default_value=.21
    if grain:
        coord=t.nodes.new('ShaderNodeTexCoord');coord.location=(-850,0)
        noise=t.nodes.new('ShaderNodeTexNoise');noise.location=(-631,0);noise.inputs['Scale'].default_value=grain
        noise.inputs['Detail'].default_value=2.2
        bump=t.nodes.new('ShaderNodeBump');bump.location=(-367,0)
        bump.inputs['Strength'].default_value=.38 if grain<115 else .24
        bump.inputs['Distance'].default_value=.005 if grain<115 else .0027
        t.links.new(coord.outputs['Object'],noise.inputs[0]);t.links.new(noise.outputs[0],bump.inputs['Height'])
        t.links.new(bump.outputs[0],bs['Normal'])
    return a
char=polymer('Soft black · stick',(.022,.024,.028),.57,96)
black=polymer('Black PBT',(.014,.016,.019),.316,185,.18)
key=polymer('Graphite keycaps',(.035,.036,.046),.345,190,.21)
grip=polymer('Dimple grip',(.025,.028,.032),.45,120)
rim=polymer('Chamfer',(.047,.051,.06),.29,260,.2)
well=polymer('Keyway',(.002,.002,.003),.47)
silver=polymer('Home ring',(.285,.314,.376),.26,210,.4)
ink=polymer('Screen print',(.73,.77,.83),.38)
logo=polymer('Underprint',(.006,.007,.009),.38)
tint=polymer('Smoke shell',(.055,.06,.069),.345,219,.25)
rib=polymer('Subsurface ribs',(.042,.047,.053),.37)
blue=polymer('Neon cyan',(.001,.43,.68),.34,210,.16)
red=polymer('Neon red',(.96,.026,.014),.36,210,.16)
green=polymer('Pair LED',(.21,1,.13))
root=None
def parent(o):
    if root:o.parent=root
    return o
def null(n,p=(0,0,0)):
    q=b.data.objects.new(n,None);s.collection.objects.link(q);q.location=p;q.empty_display_size=.06
    return parent(q)
def finish(q,n,a,r=0):
    q.name=n;q.data.materials.append(a)
    for f in q.data.polygons:f.use_smooth=True
    if r:
        m=q.modifiers.new('Fillet','BEVEL');m.width=r;m.segments=5
        q.modifiers.new('Surface normals','WEIGHTED_NORMAL')
    return parent(q)
def box(n,p,d,a,r=.01):
    b.ops.mesh.primitive_cube_add(size=1,location=p)
    q=b.context.object;q.dimensions=d;b.ops.object.transform_apply(location=False,rotation=False,scale=True)
    return finish(q,n,a,r)
def cyl(n,p,r,h,a,fillet=.009):
    b.ops.mesh.primitive_cylinder_add(vertices=64,radius=r,depth=h,location=p)
    return finish(b.context.object,n,a,fillet)
def ring(p,r,d,a):
    b.ops.mesh.primitive_torus_add(location=p,major_radius=r,minor_radius=d,major_segments=80,minor_segments=10)
    return finish(b.context.object,'Rim',a)
def mesh(n,v,f,a,sub=0,r=0):
    g=b.data.meshes.new(n);g.from_pydata(v,[],f);g.update()
    q=b.data.objects.new(n,g);s.collection.objects.link(q);finish(q,n,a,r)
    if sub:
        mod=q.modifiers.new('Mould curvature','SUBSURF');mod.levels=sub;mod.render_levels=sub
    return q
def solid(n,poly,z,d,a,r):
    N=len(poly);F=[tuple(reversed(range(N))),tuple(range(N,2*N))]
    for i in range(N):j=(i+1)%N;F.append((i,j,j+N,i+N))
    if sum(x*v-y*u for (x,y),(u,v) in zip(poly,poly[1:]+poly[:1]))<0:F=[tuple(reversed(f)) for f in F]
    return mesh(n,[(x,y,k) for k in (z-d/2,z+d/2) for x,y in poly],F,a,0,r)
def lathe(n,x,y,z,profile,a):
    V=[];F=[];N=64
    for j,(radius,height) in enumerate(profile):
        for i in range(N):
            u=2*pi*i/N;V.append((x+radius*cos(u),y+radius*sin(u),z+height))
            if j:
                k=j*N+i;l=j*N+(i+1)%N;F.append((k-N,l-N,l,k))
    F.extend([tuple(reversed(range(N))),tuple(range(len(V)-N,len(V)))])
    return mesh(n,V,F,a,1)
def curve(n,points,w,a):
    g=b.data.curves.new(n,'CURVE');g.dimensions='3D';g.bevel_depth=w;g.bevel_resolution=3
    spline=g.splines.new('POLY');spline.points.add(len(points)-1)
    for v,p in zip(spline.points,points):v.co=(*p,1)
    q=b.data.objects.new(n,g);s.collection.objects.link(q);q.data.materials.append(a);return parent(q)
font=b.data.fonts.get('Bfont')
def label(string,p,h,a,wide=1):
    g=b.data.curves.new(string,'FONT');g.body=string;g.align_x='CENTER';g.align_y='CENTER'
    g.size=h;g.extrude=.001;g.bevel_depth=.0007;g.bevel_resolution=1
    q=b.data.objects.new(string,g);s.collection.objects.link(q);g.materials.append(a);q.location=p;q.scale.x=wide
    return parent(q)
def stick(x,y,z,r):
    global root
    parentRig=root;root=null('Stick assembly',(x,y,z));rig=root
    cyl('Socket',(0,0,0),r*1.53,.054,well,.02)
    lathe('Raised socket',0,0,0,[(r*1.60,-.018),(r*1.59,.013),(r*1.42,.09),(r*1.32,.092),(r*1.29,.07),(r*1.28,.01)],black)
    root=null('Gimbal',(0,0,0));knob=root
    lathe('Pivot',0,0,0,[(r*1.24,.02),(r*1.17,.064),(r*.9,.125),(r*.47,.155),(r*.47,.23)],black)
    def scaled(profile):return [(r*rr,.15+r*dz) for rr,dz in profile]
    lathe('Knurled edge',0,0,0,scaled([(.43,.18),(.78,.215),(.98,.28),(1.015,.37),(1,.52),(.98,.58),(.871,.644),(.766,.64),(.72,.587),(.67,.552),(.60,.55),(.16,.55)]),char)
    lathe('Thumb cup',0,0,0,scaled([(.69,.543),(.685,.604),(.636,.62),(.5,.57),(.13,.533)]),key if joy else char)
    ring((0,0,.15+.585*r),.702*r,.009,well)
    if not joy:
        for radius,height in [(.748,.619),(.79,.64),(.844,.643),(.927,.617)]:
            ring((0,0,.15+height*r),radius*r,.0032,char)
        lathe('Thumb pad',0,0,0,scaled([(.637,.585),(.627,.621),(.476,.633),(.2,.638),(.02,.638)]),char)
    root=parentRig
    return knob
def pad(cx,cy,z,r,d,letters):
    for j,ch in enumerate(letters):
        u=pi*j*.5;x=cx+d*cos(u);y=cy+d*sin(u)
        cyl('Keyway',(x,y,z),r+.019,.022,well,.01)
        cyl('Bevel',(x,y,z+.043),r,.108,black,.026)
        lathe('Key '+ch,x,y,z,[(r*.98,.06),(r*.99,.075),(r*.91,.111),(r*.76,.117),(r*.4,.122),(r*.17,.122)],key)
        if ch=='-':
            solid('Arrow',[(x+.063*cos(u+2*pi*i/3),y+.063*sin(u+2*pi*i/3)) for i in range(3)],z+.123,.006,well,.001)
        else:label(ch,(x,y,z+.124),r*1.135,ink,.92)
def extras(x,y,z,home,sc=1):
    if home:
        cyl('Home guard',(x,y,z),.162*sc,.045,well)
        cyl('Home halo',(x,y,z+.021),.144*sc,.045,silver)
        cyl('Home',(x,y,z+.041),.118*sc,.056,rim)
        solid('Home icon',[(x+u*sc,y+v*sc) for u,v in [(-.08,.011),(0,.075),(.08,.011),(.059,.011),(.059,-.054),(-.059,-.054),(-.059,.011)]],z+.071,.004,logo,.001)
        box('Window',(x,y-.018*sc,z+.075),(.035*sc,.035*sc,.003),rim,.001)
    else:
        box('Capture seat',(x,y,z),(.254*sc,.254*sc,.054),well,.029)
        box('Capture',(x,y,z+.026),(.216*sc,.216*sc,.06),key,.021)
        cyl('Capture inset',(x,y,z+.056),.082*sc,.01,black,.004)
def sign(x,y,z,plus,sc):
    if not joy:
        cyl('Guard',(x,y,z),.154,.024,well)
        cyl('Function key',(x,y,z+.047),.127,.098,key,.022)
    size=.171*sc;dep=.059 if joy else .026
    box('Minus',(x,y,z+.09),(size,dep,.105 if joy else .022),black if joy else well,.006)
    if plus:box('Plus',(x,y,z+.091),(dep,size,.106 if joy else .021),black if joy else well,.006)
def joybody(side):
    global root
    root=null('Joy-Con '+('R' if side==1 else 'L'),(1.155*side,0,.04))
    hand=root
    mat=red if side==1 else blue
    shape=[(-.613,1.918),(-.613,-1.918),(-.004,-1.918)]
    for j in range(1,23):
        u=pi*.5*(j/22-1)
        shape.append((-.004+.632*cos(u),-1.222+.696*sin(u)))
    for j in range(23):
        u=pi*.5*j/22
        shape.append((-.004+.632*cos(u),1.222+.696*sin(u)))
    shape=[(x*side,y) for x,y in shape]
    solid('Rear shell',shape,-.15,.28,mat,.085)
    solid('Gasket',[(x*.996,y*.997) for x,y in shape],-.012,.044,black,.02)
    solid('Unibody',shape,.127,.253,mat,.065)
    box('Rail',(-.636*side,0,0),(.127,3.59,.329),black,.032)
    box('Rail inset',(-.704*side,0,.016),(.031,3.38,.174),rim,.012)
    for j in range(4):
        cyl('Player LED',(-.711*side,-.206+.137*j,.042),.028,.014,green if j==0 else well).rotation_euler.y=pi/2
    for j in [-1,1]:
        box('SL / SR',(-.712*side,j*.976,.037),(.081,.325,.155),mat,.03)
        box('Alignment notch',(-.663*side,j*1.451,.17),(.064,.16,.018),dark,.005)
    box('Latch',(-.43*side,1.66,-.304),(.262,.328,.165),black,.07)
    box('Z bumper',(.035*side,1.566,-.284),(.87,.68,.49),black,.211)
    # Arced shoulder follows the rounded outer corner.
    arc=[(-.37*side,1.912,.008)]+[(side*(-.004+.64*sin(u)),1.222+.698*cos(u),.008) for u in np.linspace(0,1.18,27)]
    curve('Shoulder',arc,.069,black)
    for j in [-1,1]:ring((j*.315,.22,-.297),.045,.008,black)
    sign(-side*.394,1.552,.222,side>0,1.17)
    if side<0:
        stick(-.038,.955,.255,.286)
        pad(-.038,-.101,.256,.128,.293,'----')
        extras(.176,-.815,.258,False,.908)
    else:
        stick(.037,-.101,.255,.286)
        pad(.035,.956,.256,.128,.293,'AXYB')
        extras(-.181,-.815,.258,True,.98)
        box('Infrared',(-.21,-1.896,-.124),(.60,.057,.178),gloss,.022)
    root=None
    hand.rotation_euler=(.033,-side*.172,side*.105)
    return hand
def shell():
    # Each pair is an edge landmark and a point inset inside the rounded top.
    # Concentric loops trace the curved split along the handgrips.
    rows=[(0,1.815,0,1.55),(1.49,1.81,1.33,1.49),(1.91,1.725,1.747,1.413),
        (2.188,1.542,1.965,1.28),(2.347,1.225,2.062,1.111),(2.42,.702,2.144,.357),
        (2.581,-.046,2.304,-.151),(2.764,-1.018,2.464,-1.029),(2.736,-1.545,2.448,-1.403),
        (2.543,-1.842,2.357,-1.547),(2.273,-1.96,2.233,-1.594),(1.986,-1.907,2.104,-1.561),
        (1.795,-1.683,1.989,-1.418),(1.509,-1.034,1.798,-.932),(1.341,-.824,1.616,-.491),
        (1.175,-.802,1.161,-.51),(.706,-.798,.706,-.51),(0,-.804,0,-.51)]
    rows=rows+[(-x,y,-u,v) for x,y,u,v in reversed(rows[1:-1])]
    # Surface partition tracks the diagonal seam at the top of each grip.
    n=len(rows);V=[];F=[];idx=[]
    for j,(l,h) in enumerate([(1.24,-.57),(1,-.556),(.45,-.495),(.09,-.309),(0,-.152),(-.012,-.105),(-.014,-.071),(-.016,-.047),(-.024,-.013),(0,.21),(.21,.365),(.57,.474),(.89,.522),(1.15,.541),(1.24,.542)]):
        for i,(x,y,u,v) in enumerate(rows):
            X=x+(u-x)*l;Y=y+(v-y)*l
            V.append((X,Y,h-.104*max(0,-Y-.41)**1.65-.145*max(0,-h)*max(0,abs(X)-1.35)-.057*max(0,abs(X)-1.74)**2))
            if j:
                k=(j-1)*n+i;m=(j-1)*n+(i+1)%n
                F.append((m,k,k+n,m+n))
                idx.append(2 if j==7 else 1 if 5<=i<14 or n-14<=i<n-5 else 0)
    # Fill concave ends with quads along the mid-body, then a pair of grip caps.
    for offset,flip in [(0,False),(len(V)-n,True)]:
        def face(ids,mat):
            f=tuple(offset+i%n for i in ids);F.append(tuple(reversed(f)) if flip else f);idx.append(mat)
        for i in range(5):face([i,i+1,16-i,17-i],0) if i<3 else None
        face([3,4,5,14],0)
        face([5,6,13,14],1);face([6,7,12,13],1);face([7,8,11,12],1);face([8,9,10,11],1)
        for i in range(3):face([-(17-i),-(16-i),-(i+1),-i],0)
        for quad in [[3,4,5,14],[5,6,13,14],[6,7,12,13],[7,8,11,12],[8,9,10,11]]:
            face([-i for i in reversed(quad)],0 if quad[0]==3 else 1)
    obj=mesh('Controller shell',V,F,tint,3);obj.data.materials.append(grip);obj.data.materials.append(logo)
    for p,i in zip(obj.data.polygons,idx):p.material_index=i
    return obj
def bumper(side):
    # Loft through the shoulder, rounding the outer end into the grip.
    V=[];F=[];N=32
    for i,(x,y,h,a,c) in enumerate([(0.91,1.637,.04,.008,.006),(.967,1.655,.05,.144,.114),
            (1.05,1.668,.072,.221,.163),(1.14,1.67,.072,.235,.181),
            (1.44,1.654,.062,.236,.194),(1.77,1.595,.036,.239,.196),
            (1.986,1.493,.008,.231,.186),(2.157,1.331,-.016,.18,.162),
            (2.201,1.241,-.023,.078,.093),(2.205,1.234,-.023,.005,.007)]):
        for j in range(N):
            t=2*pi*j/N
            def fillet(k):return math.copysign(abs(k)**.71,k)
            V.append(((x-1.585)*side,y-1.55+a*fillet(cos(t)),h-.057+c*fillet(sin(t))))
            if i:
                k=i*N+j;l=i*N+(j+1)%N
                face=(k-N,l-N,l,k)
                F.append(face if side==1 else face[::-1])
    F.extend([tuple(range(N))[::-side],tuple(range(len(V)-N,len(V)))[::side]])
    obj=mesh('L' if side<0 else 'R',V,F,black,2)
    obj.location=(1.585*side,1.55,.057)
    return obj
def cross(x,y,z):
    for sc,depth,a in [(1.134,.021,well),(1.062,.049,black),(1,.138,key)]:
        verts=[]
        for i in range(4):
            u=i*pi/2
            for X,Y in [(-.129,.398),(.129,.398),(.129,.129)]:
                verts.append((x+sc*(X*cos(u)+Y*sin(u)),y+sc*(Y*cos(u)-X*sin(u))))
        solid('D-pad',verts,z+depth/2,depth,a,.032)
    for i in range(4):
        angle=i*pi/2
        solid('Direction',[(x+.275*cos(angle)+.034*cos(angle+2*pi*j/3),y+.275*sin(angle)+.034*sin(angle+2*pi*j/3)) for j in range(3)],z+.139,.005,silver,.001)
def branding():
    x=0;y=1.38;z=.555
    for a in [-1,1]:
        # Curved split emblem.
        outline=[(.02,.21),(.096,.21)]+[(.095+.115*cos(u),.095+.115*sin(u)) for u in np.linspace(pi/2,0,12)]
        shape=outline+[(x,-y) for x,y in reversed(outline)]
        solid('Switch mark',[(a*u,y+v) for u,v in shape],z,.005,logo,.001)
        if a<0:
            solid('Counter',[(a*(.019+u*.741),y+v*.803) for u,v in shape],z+.004,.004,tint,.001)
        cyl('Dot',(.108*a,y+(.077 if a<0 else -.022),z+.009),.039,.005,logo if a<0 else tint,.001)
    label('N I N T E N D O',(0,1.032,z),.088,logo,1.162)
    label('SWITCH',(0,.937,z),.149,logo,1.08)
def pro():
    global root
    root=null('Pro Controller')
    body=shell()
    for side in [-1,1]:
        box('ZL' if side<0 else 'ZR',(side*1.56,1.53,-.28),(1.09,.61,.55),black,.244).rotation_euler.z=-.17*side
        bumper(side)
        if side==1:box('Bridge',(0,1.70,-.005),(2.02,.324,.48),black,.149)
        sign(.682*side,1.163,.527,side>0,1.0)
        extras(.392*side,.739,.539,side>0,.98)
        for x,y in [(.85,1.381),(.55,-.054),(1.41,-.28),(1.208,.114),(.21,.356)]:
            cyl('Support boss',(x*side,y,.542),.063,.005,rib,.001)
            cyl('Fastener',(x*side,y,.545),.027,.004,tint,.001)
            for j in [-1,1]:
                box('Rib',((x+j*.074)*side,y,.542),(.065,.022,.004),rib,.001)
        for i in range(4):
            x=side*(.558+.091*i)
            box('Board trace',(x,1.33,.541),(.018,.16+.045*(i%2),.005),rib,.001)
    cross(-.859,-.033,.539)
    stick(-1.505,.733,.542,.312)
    right=stick(.725,-.036,.545,.317)
    pad(1.445,.734,.536,.196,.43,'AXYB')
    branding()
    hand=root;root=None
    return hand,right
import numpy as np
gloss=polymer('Optical window',(.004,.006,.012),.11)
dark=well
if joy:
    hands=[joybody(i) for i in [-1,1]]
else:
    hand,right=pro()
def aim(q,target):q.rotation_euler=(Vector(target)-q.location).to_track_quat('-Z','Y').to_euler()
def light(p,w,h,energy,tone):
    b.ops.object.light_add(type='AREA',location=p);q=b.context.object
    q.data.shape='RECTANGLE';q.data.size=w;q.data.size_y=h;q.data.energy=energy;q.data.color=tone;aim(q,(0,0,0))
light((-3,3,5),4.7,2.7,425,(.91,.966,1))
light((2.5,3,-.24),3.9,1.2,415,(.78,.87,1))
light((3.7,-3,3),4,1.2,222,(1,.91,.84))
light((-4,-2,.31),3.2,.75,175,(.64,.72,1))
light((0,2,5),5,.184,66,(1,1,1))
b.ops.object.camera_add(location=(.08,1.4 if not joy else -.43,14))
cam=b.context.object;s.camera=cam
aim(cam,(0,0,0));cam.data.lens=72 if joy else 68;cam.data.dof.use_dof=False
# Use the intended upright orientation even when looking from the shoulder side.
from mathutils import Euler
cam.rotation_euler=Euler((-math.atan(cam.location.y/14),0,0))
cam.location.x=0
s.view_settings.exposure=-.185 if joy else 0
b.context.view_layer.update()
def project(c):
    v=world_to_camera_view(s,cam,Vector(c));return [round(v.x*1800),round((1-v.y)*1200)]
pts={'left':project((-2.19,-1.225,.22)),'right':project((2.19,-1.225,.22)),
     'control':project((1.62,1.78,.35)),'stick':project((.725,-.072,1.01))}
if joy:
    for i,h in enumerate(hands):
        pts[['left','right'][i]]=project(h.matrix_world@Vector((0,-1,.25)))
name='Joy-Con' if joy else 'Switch-Pro'
(P/(args[0]+'.json')).write_text(json.dumps(pts))
b.ops.wm.save_as_mainfile(filepath=str(P/(name+'.blend')),compress=True)
s.render.filepath=str(P/(args[0]+'.png'))
b.ops.render.render(write_still=True)
