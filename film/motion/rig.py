"""Animate the actual Blender assemblies and export their evaluated triangles for Metal."""
from pathlib import Path
import bpy as B, numpy as np, sys, math
from math import pi,sin,cos,exp
from mathutils import Vector,Matrix,Euler
import os
K=sys.argv[-1]
start,stop={'DualSense':(0,474),'Joy-Con':(474,758),'Switch-Pro':(758,1100)}[K]
encore=os.getenv("ENCORE")=="1"
if encore:
    start,stop={'DualSense':(0,840),'Joy-Con':(284,711),'Switch-Pro':(474,758)}[K]
    if os.getenv('CHORUS')=='1':
        start,stop={'DualSense':(0,1120),'Joy-Con':(284,1042),'Switch-Pro':(474,995)}[K]
    cues=np.fromfile('.build/show/score.bin','<f4').reshape(-1,16)
    bend_start=700 if os.getenv("GROOVE")=="1" else 758
    alternate=np.any(cues[bend_start:858,8:10])
fieldEdit=encore and os.getenv("FIELD")=="1"
if fieldEdit:
    field=np.fromfile('.build/show/field.bin','<f4').reshape(1200,2)
    resets=np.flatnonzero(field[:,1]>=0)
P=Path('.build/kine').resolve()
s=B.context.scene
s.render.fps=60;s.render.fps_base=1;s.frame_start=start;s.frame_end=stop-1
s.render.resolution_x=2048;s.render.resolution_y=1440
s.render.use_border=False
s.render.use_crop_to_border=False
lensDistance=34.0 if K=='Switch-Pro' else 11.8
s.camera.location=(0,0,lensDistance);s.camera.rotation_euler=(0,0,0)
s.camera.data.type='PERSP'
s.camera.data.lens=36*lensDistance*270/2048
s.camera.data.sensor_width=36
s.camera.data.sensor_fit='HORIZONTAL'
s.camera.data.shift_x=0;s.camera.data.shift_y=0
actions=np.fromfile('.build/show/actions.bin','<f4').reshape(1200,6)
controls=np.zeros((1200,14),'f')
controls[:,:12]=np.fromfile('.build/show/controls.bin','<f4').reshape(1200,12)
peaks=np.zeros(2)
for row in controls:
    peaks=np.maximum(peaks*.865,np.abs(row[:2]))
    row[12:14]=peaks
O=B.data.objects
def empty(name):
    o=B.data.objects.new(name,None);s.collection.objects.link(o);o.empty_display_size=.13
    return o
def part(name,p,size,mat,parent,fillet=0):
    B.ops.mesh.primitive_cube_add(size=1,location=p)
    q=B.context.object;q.name=name;q.dimensions=size
    B.ops.object.transform_apply(location=False,rotation=False,scale=True)
    q.data.materials.append(B.data.materials[mat]);q.parent=parent
    if fillet:
        mod=q.modifiers.new('Moulded edges','BEVEL');mod.width=fillet;mod.segments=5
        q.modifiers.new('Edge normals','WEIGHTED_NORMAL')
    return q
def screw(root,p,r,axis):
    B.ops.mesh.primitive_cylinder_add(vertices=32,radius=r,depth=.01,location=p)
    q=B.context.object;q.parent=root;q.name='Recessed fastener';q.data.materials.append(B.data.materials['Keyway'])
    q.rotation_euler.y=axis*pi/2
    for a in (0,pi/2):
        m=part('Screw slot',(p[0]+axis*.006,p[1],p[2]),(.004,r*1.24,r*.26),'Chamfer',root)
        m.rotation_euler.x=a
if K=='Joy-Con':
    hands=[O['Joy-Con L'],O['Joy-Con R']]
    for j,root in enumerate(hands):
        sign=1-2*j
        for y in [-1.61,-.51,.51,1.61]:
            screw(root,(.721*sign,y,.008),.041,sign)
        for k in range(10):
            part('Copper contact',(.71*sign,-1.7+.032*k,-.089),(.014,.016,.032),'Home ring',root,.004)
        part('SYNC housing',(.721*sign,.37,0),(.032,.136,.148),'Keyway',root,.015)
        part('SYNC',(.736*sign,.37,0),(.028,.097,.099),'Graphite keycaps',root,.013)
    for o in s.objects:
        if o.name.startswith('Thumb cup'):
            o.data.materials[0]=B.data.materials['Soft black · stick']
            o.location.z+=.011
        if o.name.startswith('Player LED'):o.location.x*=1.018
    # Group printed caps and bevels so they move together when pressed.
    joyKeys=[]
    for side,names in [(0,['Key -.001','Bevel.001','Arrow.001']),(1,['Key A','Bevel.004','A']),(0,['Key -','Bevel','Arrow'])]:
        actuator=empty(['D-pad up','A travel','D-pad right'][len(joyKeys)])
        actuator.parent=hands[side]
        for name in names:O[name].parent=actuator
        joyKeys.append(actuator)
    roots=hands+joyKeys
    grip=O.get('Joy-Con Grip')
    if grip:
        carrier=empty('Grip motion')
        for q in hands+[grip]:q.parent=carrier
        thumb=O['Gimbal.001']
        roots.extend([carrier,grip,thumb])
elif K=='DualSense':
    root=empty('Touch deck · inertia')
    for q in list(s.objects):
        if q!=root and q.parent is None and q.type not in ('CAMERA','LIGHT'):
            q.parent=root
    caps=[O['Actuator · triangle'],O['Actuator · circle'],O['Actuator · up']]
    l3=O['left-stick pivot'];neutral=l3.location.copy()
    roots=[root,O['L2 hinge'],O['R2 hinge'],*caps,l3]
    for q in s.objects:
        if q.name.startswith('Actuator'):q.location.y=0
        if q.name.endswith('stick pivot'):q.rotation_euler=(0,0,0)
    # The wings and central shell take light from the same world rig as the keys.
    for lamp in [o for o in s.objects if o.type=='LIGHT']:
        lamp.matrix_world=Matrix.Rotation(-pi/2,4,'X')@lamp.matrix_world
    led=B.data.materials['Edge diffuser'].node_tree.nodes['Principled BSDF'].inputs
else:
    root=O['Pro Controller'];shoulder=O['R'];stick=O['Gimbal.001']
    home=shoulder.location.copy()
    bend=O['Gimbal']
    ycap=empty('Y travel');ycap.parent=root
    for name in ['Key Y','Bevel.002','Y']:O[name].parent=ycap
    stickHome=stick.location.copy()
    roots=[root,shoulder,stick,bend,ycap]
    squeeze=os.getenv("PULSE")=="1"
    if squeeze:
        triggers=[O["ZL"],O["ZR"]]
        roots.extend(triggers)
        triggerHome=[q.location.copy() for q in triggers]
        force=np.fromfile('.build/show/shoulders.bin','<f4').reshape(1200,2)
        # Follow the two app motor envelopes with a short damped mass response.
        dt=np.arange(20)/60
        spring=np.sin(2*pi*13*dt)*np.exp(-dt*14)
        impulse=np.maximum(0,np.diff(force,axis=0,prepend=0))
        stroke=np.stack([np.convolve(arm,spring)[:1200] for arm in impulse.T],axis=1)
    part('USB-C bezel',(0,1.835,-.048),(.428,.049,.178),'Chamfer',root,.024)
    part('USB-C port',(0,1.858,-.048),(.375,.018,.129),'Keyway',root,.009)
    part('USB-C tongue',(0,1.867,-.048),(.284,.014,.022),'Graphite keycaps',root,.005)
    part('Link button',(-.464,1.84,-.04),(.122,.046,.12),'Graphite keycaps',root,.017)
    part('Charge indicator',(.393,1.84,-.041),(.049,.016,.042),'Home ring',root,.007)
    for side in [-1,1]:
        o=O['L' if side<0 else 'R']
        g=B.data.curves.new('Embossed shoulder','FONT');g.body=o.name;g.align_x='CENTER';g.align_y='CENTER';g.size=.166;g.extrude=.002
        q=B.data.objects.new('Shoulder legend',g);s.collection.objects.link(q);q.parent=o
        q.location=(0,.217,.036);q.rotation_euler=(-pi/2,0,-.17*side)
        g.materials.append(B.data.materials['Home ring'])
    lamp=B.data.materials["Home ring"].copy();lamp.name="Pair LED"
    lamp.node_tree.nodes["Principled BSDF"].inputs["Base Color"].default_value=(.1,.9,.06,1)
    for j in range(4):
        part('Player indicator',((j-1.5)*.139,-.783,.03),(.079,.009,.034),'Pair LED' if j==0 else 'Keyway',root,.004)
# Material descriptions for the metal pass, in linear RGB. Attribute codes encode
# the different microstructures of the plastic mould, print, rubber, and seals.
def surface(a):
    name=a.name
    bs=a.node_tree.nodes['Principled BSDF'].inputs
    rgb=list(bs['Base Color'].default_value[:3]);rough=bs['Roughness'].default_value
    m={
        'Soft black · stick':1,'Textured rubber':1,'Dimple grip':2,
        'Neon cyan':3,'Neon red':3,'Cool white PC / ABS':4,'Ceramic touch surface':5,
        'Edge diffuser':6,'Pair LED':7,'Player indicator':7,
        'Clear polycarbonate':8,'Smoke shell':9,'Black satin surround':10,
        'Screen print':11,'Grey transfer':11,'Underprint':11,'Seams':12,'Keyway':12,
        'Black polished emblem':13,'Home ring':14,'Subsurface ribs':15
    }.get(name,0)
    if name=='Neon cyan':rgb=[.001,.48,.79]
    if name=='Neon red':rgb=[.96,.043,.037]
    if name=='Clear polycarbonate':rgb=[.52,.56,.61]
    if name=='Dimple grip':rgb=[.022,.024,.029]
    if name=='Smoke shell':rgb=[.049,.056,.068]
    return [*rgb,rough,m]
B.context.view_layer.update()
objs=[q for q in s.objects if not q.hide_render and q.type in ('MESH','CURVE','FONT')]
dg=B.context.evaluated_depsgraph_get()
def fetch(group,key,n,dtype=np.float32):
    data=np.empty(len(group)*n,dtype)
    group.foreach_get(key,data);return data.reshape(len(group),n)
with open(P/(K+'.mesh'),'wb') as file:
    for i,q in enumerate(objs):
        obj=q.evaluated_get(dg);me=obj.to_mesh()
        me.calc_loop_triangles()
        if not me.loop_triangles:obj.to_mesh_clear();continue
        pts=fetch(me.vertices,'co',3)
        ids=fetch(me.loop_triangles,'vertices',3,np.int32).flatten()
        corners=fetch(me.loop_triangles,'loops',3,np.int32).flatten()
        norms=fetch(me.corner_normals,'vector',3)
        materials=np.array([surface(a) for a in me.materials])
        mat=materials[fetch(me.loop_triangles,'material_index',1,np.int32).flatten()].repeat(3,axis=0)
        data=np.column_stack([pts[ids],np.full(len(ids),i),norms[corners],mat[:,4],mat[:,:4]])
        data.astype('<f4').tofile(file)
        obj.to_mesh_clear()
def ramp(t):
    t=min(1,max(0,t));return t*t*(3-2*t)
def project(q,v):
    x,y,z=q.matrix_world@Vector(v);k=270*lensDistance/(lensDistance-z)
    return [1024+x*k,720-y*k]
# Damped response of the mass of the housing to a new motor impulse.
def response(i):
    x=np.abs(controls[:max(stop,1100),i]);rise=np.maximum(0,np.diff(x,prepend=0))
    t=np.arange(40)/60
    return np.convolve(rise,np.sin(t*38)*np.exp(-t*11))[:len(x)]
osc=[response(i) for i in (0,1)]
matrices=[];markers=[];targets=[];bursts=[]
for f in range(start,stop):
    row=controls[f]
    key,pitch,room,*rgb=actions[f]
    def travel(bit):
        return np.mean([int(mask)&(1<<bit)!=0 for mask in actions[max(0,f-2):f+3,0]])
    l,r=osc[0][f],osc[1][f]
    amp=max(row[12:14]);shock=(l+r)*.62
    t=(f-start)/60
    if K=='Joy-Con':
        mounted=grip and encore and 858<=f<995 and cues[f,0]==1
        if grip:
            # Park the grip outside the camera and shadow volumes during split play.
            grip.location.z=0 if mounted else -50
            carrier.location=(0,0,0);carrier.rotation_euler=(0,0,0)
            thumb.rotation_euler.x=0
        if mounted:
            pull=row[7]
            u=ramp(1-pull)
            carrier.rotation_euler=(-.175+.20*u+.077*shock,.26-.47*u,.065-.127*u+.039*(r-l))
            carrier.location=(.05*sin(t*3),.05+.12*shock,-.19+.27*pull+.19*shock)
            thumb.rotation_euler.x=.57*pull
        # Separate spin axes expose the recessed rails. Each side receives
        # only its own motor envelope, including the inertial return stroke.
        for j,q in enumerate(hands):
            if mounted:
                q.rotation_euler=(0,0,0)
                q.location=((2*j-1)*1.624,0,0)
                continue
            side=2*j-1;beat=osc[j][f];u=t*2.1+j*.80
            entry=1-ramp(t/.45);release=ramp((t-4.12)/.62)
            yaw=side*(.25+.49*cos(u)+.46*entry-.73*release+.25*beat)
            q.rotation_euler=(-.30+.27*sin(u*.84)+.32*beat,yaw,side*(.106+.098*sin(u)-.194*entry+.081*beat))
            q.location=(side*(1.427+.143*cos(t*2.8)+.265*beat-.247*entry),.22*sin(u+.42)+.24*beat-.03,.37*cos(u*1.24)+.58*beat-.92*entry)
            if encore:
                # Each wrist raises, strikes downward, then recoils along its own arc.
                swing=float(cues[f,8+j])
                q.rotation_euler=(-.16+.69*swing+.065*sin(u),side*(.18+.21*cos(u)+.19*swing),side*(.15+.048*sin(u)+.10*swing))
                q.location=(side*(1.43+.105*sin(u)-.09*swing),.055*sin(u)-.65*swing,.14*cos(u)+.41*swing)
            if fieldEdit and 345<=f<568:
                # Rotate about each long axis. The DJ envelope and these poses
                # are derived from the same roll angle, in radians.
                w=ramp((f-345)/11)
                roll=float(cues[f,12])
                recoil=0
                for i in resets:
                    dt=(f-i)/60
                    if 0<=dt<.47:
                        recoil+=(.09+.91*field[i,1])*sin(39*dt)*exp(-10*dt)
                turn=Euler((-.13+.044*sin(u)-.12*recoil,side*(.048+roll+.083*recoil),side*(.086-.045*roll+.027*sin(t*3))),"XYZ")
                q.rotation_euler=tuple(a+(b-a)*w for a,b in zip(q.rotation_euler,turn))
                x=side*(1.18+.61*roll-.18*recoil+.032*sin(u))
                y=.05*sin(3*t)-.16*recoil+.092*roll
                z=.11*cos(u)+.13*roll+.47*recoil
                q.location=q.location.lerp(Vector((x,y,z)),w)
            # Maintain a visible gap even on the strongest return stroke.
            inward=max(-side*(q.rotation_euler.to_matrix()@Vector((x,y,z))).x
                       for x in (-.75,.75) for y in (-1.94,1.94) for z in (-.29,.29))
            q.location.x=side*max(abs(q.location.x),inward+.095)
        for obj,bit in zip(joyKeys,(4,2,5)):obj.location.z=-.041*travel(bit)
    elif K=='DualSense':
        scratch=row[4];speed=row[5]
        # Two beats of amplified haptics. Alternate the points of impact,
        # then let both grips ring down. Animate one rigid housing in 3D.
        carriers=[0.,0.]
        levels=[0.,0.]
        hits=[(round((14+i*.5)*3600/152),a,b) for i,(a,b) in enumerate([(1,.12),(.12,1),(1,1),(.79,.79)])]
        if encore:
            hits=[(i,*cues[i,14:16]) for i in range(max(0,f-19),f+1) if cues[i,14:16].any()]
        for hit,a,b in hits:
            dt=(f-hit)/60
            if not 0<=dt<.32:continue
            for j,weight in enumerate((a,b)):
                drive=min(1.,.61+1.6*controls[hit:hit+12,j].max())
                level=drive*weight*exp(-7.8*dt)
                levels[j]+=level
                carriers[j]+=level*sin(2*pi*(13+2*j)*dt+.53)
        bursts.append([*levels,*carriers])
        roll=(carriers[0]-carriers[1])*.047
        bump=(carriers[0]+carriers[1])*.051
        # Rotate into the physical trigger, then flatten out for the scratch.
        ang=Euler((-.08+.1*sin(t*2.75)+.11*shock+.59*pitch+bump,
                   -.225*sin(1.64*t)+.19*scratch+.37*room-.16*pitch,
                   .054*sin(t*2.7)-.095*scratch-.21*room+roll))
        if encore:
            ang.x+=.027*(carriers[0]+carriers[1])
            ang.z+=.024*(carriers[0]-carriers[1])
        root.rotation_euler=(ang.to_matrix()@Matrix.Rotation(-pi/2,3,'X')).to_euler()
        root.location=(.065*scratch+.49*roll,.032+.084*shock+.051*sin(t*2.5)+bump,.17+.27*sin(t*2.8)+.23*amp+bump)
        roots[1].rotation_euler.x=-.26*row[12]
        roots[2].rotation_euler.x=-.26*row[13]-.39*pitch
        for cap,bit in zip(caps,(3,2,4)):cap.location.y=.055*travel(bit)
        l3.location=neutral+Vector((0,.05*travel(14),0))
        peak=max(.01,max(rgb))
        color=(*(float(x/peak)**2 for x in rgb),1.)
        led['Emission Color'].default_value=color;led['Emission Color'].keyframe_insert('default_value',frame=f)
        led['Emission Strength'].default_value=1+6*peak;led['Emission Strength'].keyframe_insert('default_value',frame=f)
    else:
        # Pitch forward to display R. The rotating gimbal and the shoulder are
        # separate moving assemblies; keep the shoulder depressed for the loop.
        hold=np.mean(controls[f-1:f+2,6]);pull=row[7];mix=ramp((t-1.55)/1.20);restore=ramp((t-3.25)/1.26)
        root.rotation_euler=(.07+.064*sin(t*2.7)-.178*mix+.116*restore+.058*shock+.052*hold,
                             -.199*sin(t*1.66)+.104*pull,.056*sin(1.64*t)-.065*hold+.049*pull+.05*shock)
        root.location=(.054*sin(t*2.93),.09+.064*cos(t*2)+.132*shock-.07*hold,-.12+.38*sin(t*2)+.43*pull)
        shoulder.location=home+Vector((0,-.065*hold,-.016*hold))
        stick.rotation_euler.x=.56*pull
        stick.location=stickHome-Vector((0,0,.065*travel(15)))
        ycap.location.z=-.054*travel(0)
        # Distinct gimbals: bend the note with the left, filter with the right.
        x,y=cues[f,8:10] if encore and cues[f,0]==2 else (0,0)
        bend.rotation_euler=(-.81*y,.81*x,0)
        root.rotation_euler.z+=.079*x
        root.rotation_euler.x-=.105*y
        if squeeze:
            for j,q in enumerate(triggers):
                depth=travel(10+j)
                q.location=triggerHome[j]+Vector((0,-.085*depth,.045*depth))
                q.rotation_euler.x=-.115*depth
            a,b=stroke[f]
            reveal=ramp((f-739)/19)*(1-ramp((f-839)/23))
            root.rotation_euler.x+=.56*reveal+.045*(a+b)
            root.rotation_euler.y+=.062*(a-b)
            root.location.y+=.10*(a+b)
            root.location.z+=.23*reveal
    for q in roots:
        for prop in ('rotation_euler','location'):q.keyframe_insert(data_path=prop,frame=f)
    B.context.view_layer.update()
    matrices.append(np.asarray([a.matrix_world for a in objs],dtype='<f4').transpose(0,2,1).copy())
    if K=='Joy-Con':
        points=[project(q,(0,-.81,.25)) for q in hands]
        if mounted:
            points.extend([project(O['Gimbal'],(0,0,.319)),project(thumb,(0,0,.319))])
        cap=project(joyKeys[2],(.255,-.101,.38)) if key==32 else project(joyKeys[0],(-.038,.192,.38))
        targets.append(cap+project(joyKeys[1],(.328,.956,.38)))
    elif K=='DualSense':
        points=[project(root,(side*2.14,-.026,-1.10)) for side in (-1,1)]
        points.extend(project(root,(i*.763,-.819,1.078)) for i in (-1,1))
        targets.append(sum([project(root,v) for v in [(-1.635,-.85,1.04) if key==16 else (1.64,-.842,1.11),(2.026,-.82,.725),
            (1.62,.06,1.695),(-.83,-1.08,0),(0,-.8,1.09)]],[]))
    else:
        points=[project(root,(side*2.19,-1.28,.22)) for side in (-1,1)]
        focus=project(bend,(0,0,.347)) if encore and alternate and bend_start<=f<858 else project(shoulder,(0,.189,.118))
        if key==1:focus=project(ycap,(1.03,.758,.665))
        points+=[focus,project(stick,(0,0,.347))]
        if squeeze:
            targets.append(sum([project(q,(0,.215,-.36)) for q in triggers],[]))
    line=np.array(points).flatten().tolist()
    markers.append(line+[0]*(8-len(line)))
np.array(matrices,dtype='<f4').tofile(P/(K+'.pose'))
if bursts:np.array(bursts,dtype='<f4').tofile(P/'DualSense.bursts')
if targets:np.array(targets,dtype='<f4').tofile(P/(K+'.targets'))
np.array(markers,dtype='<f4').tofile(P/(K+'.marks'))
s.frame_set(start+25)
s.render.filepath='//frames/'
B.ops.wm.save_as_mainfile(filepath=str(P/(K+'.blend')),compress=True)
print(K,len(objs),len(matrices),len(matrices[0]),'poses ready')
