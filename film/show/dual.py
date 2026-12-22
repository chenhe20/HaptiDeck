"""Run on the fitted model from v0.10.0. Locked product camera, relit for the software spot."""
import bpy as b
from mathutils import Vector
from pathlib import Path
from bpy_extras.object_utils import world_to_camera_view
import json
s=b.context.scene
s.frame_set(406)
out=Path('.build/show').resolve()
for o in s.objects:
    if o.animation_data:o.animation_data_clear()
for data in (*b.data.lights,*b.data.cameras):
    if data.animation_data:data.animation_data_clear()
for a in b.data.materials:
    if a.node_tree:a.node_tree.animation_data_clear()
cam=s.camera
cam.location=(-.33,-12.2,1.42)
cam.rotation_euler=(Vector((0,-.2,-.018))-cam.location).to_track_quat('-Z','Y').to_euler()
cam.data.lens=64
cam.data.dof.use_dof=False
s.render.resolution_x=1800;s.render.resolution_y=1200
s.render.resolution_percentage=100;s.cycles.samples=28
s.cycles.max_bounces=6;s.cycles.transmission_bounces=5
s.view_settings.exposure=.28
s.render.film_transparent=True
for a in b.data.materials:
    if not a.use_nodes:continue
    p=a.node_tree.nodes.get('Principled BSDF')
    if p is None:continue
    if a.name=='Clear polycarbonate':
        p.inputs['Coat Weight'].default_value=.68
        p.inputs['Roughness'].default_value=.13
    if a.name=='Textured rubber':
        p.inputs['Roughness'].default_value=.64
        for n in a.node_tree.nodes:
            if n.type=='BUMP':n.inputs['Distance'].default_value=.006
    if a.name=='Edge diffuser':
        p.inputs['Emission Color'].default_value=(.005,.075,1.,1.)
        p.inputs['Emission Strength'].default_value=2.8
b.ops.object.light_add(type='AREA',location=(-2.3,-4,-1.6))
light=b.context.object;light.data.shape='RECTANGLE';light.data.size=2.3;light.data.size_y=.12
light.rotation_euler=(Vector((0,0,0))-light.location).to_track_quat('-Z','Y').to_euler()
light.data.energy=50
b.context.view_layer.update()
def project(v):
    c=world_to_camera_view(s,cam,Vector(v));return round(c.x*1800),round(1200*(1-c.y))
pts={'touch':project((0,-.812,1.046)),'left':project((-2.12,-.22,-1.1)),'right':project((2.12,-.22,-1.1))}
(out/'dual.json').write_text(json.dumps(pts))
s.render.filepath=str(out/'dual.png')
b.ops.wm.save_as_mainfile(filepath=str(out/'DualSense.blend'),compress=True)
b.ops.render.render(write_still=True)
