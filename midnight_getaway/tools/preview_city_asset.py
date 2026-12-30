"""Blender: render four sides of a prepared asset for inspection before admission."""
import math
from pathlib import Path
import sys
import bpy
from mathutils import Vector

source, output = sys.argv[sys.argv.index('--') + 1:]
bpy.ops.wm.read_factory_settings(use_empty=True)
bpy.ops.import_scene.gltf(filepath=source)
meshes = [o for o in bpy.context.scene.objects if o.type == 'MESH']
points = [o.matrix_world @ Vector(p) for o in meshes for p in o.bound_box]
lo = Vector([min(p[i] for p in points) for i in range(3)])
hi = Vector([max(p[i] for p in points) for i in range(3)])
center = (lo + hi) / 2
span = max(hi - lo)
scene = bpy.context.scene
scene.render.engine = 'CYCLES'
scene.cycles.samples = 12
scene.render.resolution_x = 600
scene.render.resolution_y = 600
scene.render.resolution_percentage = 100
scene.world = bpy.data.worlds.new('World')
scene.world.use_nodes = True
scene.world.node_tree.nodes['Background'].inputs[0].default_value = (0.18, 0.20, 0.24, 1)
scene.world.node_tree.nodes['Background'].inputs[1].default_value = 0.8
scene.view_settings.view_transform = 'Standard'
for loc, power, size in [((2,-3,4), 180, 3), ((-3,1,2), 100, 2)]:
    bpy.ops.object.light_add(type='AREA', location=center + Vector(loc)*span)
    lamp = bpy.context.object
    lamp.data.energy = power*span*span
    lamp.data.shape = 'DISK'
    lamp.data.size = size*span
    lamp.rotation_euler = (center - lamp.location).to_track_quat('-Z','Y').to_euler()
bpy.ops.object.camera_add()
camera = bpy.context.object
camera.data.type = 'ORTHO'
camera.data.ortho_scale = span * 1.55
camera.data.clip_end = span * 30
scene.camera = camera
Path(output).parent.mkdir(parents=True, exist_ok=True)
for i in range(4):
    angle = math.radians(45 + i*90)
    camera.location = center + Vector((math.cos(angle)*2, math.sin(angle)*2, 1))*span
    camera.rotation_euler = (center - camera.location).to_track_quat('-Z','Y').to_euler()
    scene.render.filepath = output + '-%d.png' % i
    bpy.ops.render.render(write_still=True)
