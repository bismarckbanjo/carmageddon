"""Turns a rigged Meshy character into a person the game can animate.

Raises the arms into a T-pose using the model's own skeleton, closes cracks, cuts the
triangle count, shrinks the texture and scales to game height. The game adds its own
skeleton (scripts/ped_rig.gd), so the original one is dropped.

    blender -b -P tools/prepare_person.py -- in.glb out.glb [triangles] [texture size]

Works best when the arms start clear of the body: hands touching the hips tear.
"""
import os
import sys

import bmesh
import bpy
from mathutils import Matrix, Vector

HEIGHT = 1.78

args = sys.argv[sys.argv.index("--") + 1:]
source, target = os.path.abspath(args[0]), os.path.abspath(args[1])
triangles = int(args[2]) if len(args) > 2 else 8000
texture = int(args[3]) if len(args) > 3 else 1024


def raise_arms(rig):
    world = rig.matrix_world
    root = next(b for b in rig.pose.bones if not b.parent)
    # The chest is the first bone up the spine that both arms and the neck hang from.
    chest = root
    while chest == root or len(chest.children) < 3:
        chest = max(chest.children, key=lambda b: b.head.z)
    across = sorted(chest.children, key=lambda b: (world @ b.head).x)
    for collar, side in ((across[0], -1), (across[-1], 1)):
        arm = [collar]  # Then upper arm, forearm and hand.
        while len(arm) < 4 and arm[-1].children:
            arm.append(max(arm[-1].children, key=lambda b: len(b.children_recursive)))
        for bone, following in zip(arm[1:], arm[2:]):
            bpy.context.view_layer.update()
            start, end = world @ bone.head, world @ following.head
            turn = (end - start).normalized().rotation_difference(Vector((side, 0, 0)))
            about = Matrix.Translation(start) @ turn.to_matrix().to_4x4() @ Matrix.Translation(-start)
            bone.matrix = world.inverted() @ about @ world @ bone.matrix
    bpy.context.view_layer.update()
    return world @ root.head


def slim(body, ratio):
    bpy.context.view_layer.objects.active = body
    for modifier in list(body.modifiers):
        bpy.ops.object.modifier_apply(modifier=modifier.name)
    placed = body.matrix_world.copy()
    body.parent = None
    body.matrix_world = placed
    # Corners split along texture seams would drift apart and leave cracks.
    mesh = bmesh.new()
    mesh.from_mesh(body.data)
    bmesh.ops.remove_doubles(mesh, verts=mesh.verts, dist=1e-5)
    mesh.to_mesh(body.data)
    mesh.free()
    if body.data.has_custom_normals:
        bpy.ops.mesh.customdata_custom_splitnormals_clear()
    if ratio < 1.0:
        body.modifiers.new("slim", "DECIMATE").ratio = ratio
        bpy.ops.object.modifier_apply(modifier="slim")
    for face in body.data.polygons:
        face.use_smooth = True
    body.vertex_groups.clear()


def simplify_material(material):
    tree = material.node_tree
    shader = next(n for n in tree.nodes if n.type == "BSDF_PRINCIPLED")
    for name in ("Metallic", "Roughness", "Normal", "Emission Color"):
        for link in list(shader.inputs[name].links):
            tree.links.remove(link)
    shader.inputs["Metallic"].default_value = 0.0
    shader.inputs["Roughness"].default_value = 0.85
    shader.inputs["Emission Strength"].default_value = 0.0
    for node in tree.nodes:
        if node.type == "TEX_IMAGE" and node.image and node.outputs[0].links and node.image.size[0] > texture:
            node.image.scale(texture, texture)


bpy.ops.wm.read_factory_settings(use_empty=True)
bpy.ops.import_scene.gltf(filepath=source, merge_vertices=True)
objects = bpy.context.scene.objects
rig = next(o for o in objects if o.type == "ARMATURE")
bodies = [o for o in objects if o.type == "MESH" and o.vertex_groups]
for extra in [o for o in objects if o.type == "MESH" and o not in bodies]:
    bpy.data.objects.remove(extra)

hips = raise_arms(rig)
before = sum(len(f.vertices) - 2 for b in bodies for f in b.data.polygons)
for body in bodies:
    bpy.ops.object.select_all(action="DESELECT")
    body.select_set(True)
    slim(body, triangles / before)
for material in {slot.material for b in bodies for slot in b.material_slots}:
    simplify_material(material)
bpy.data.objects.remove(rig)

heights = [(b.matrix_world @ v.co).z for b in bodies for v in b.data.vertices]
floor = min(heights)
fit = Matrix.Scale(HEIGHT / (max(heights) - floor), 4) @ Matrix.Translation((-hips.x, -hips.y, -floor))
for body in bodies:
    body.matrix_world = fit @ body.matrix_world
bpy.ops.export_scene.gltf(filepath=target, export_image_format="JPEG", export_animations=False, export_skins=False)
print("PREPARED %s: %d -> %d triangles" % (os.path.basename(target), before, min(before, triangles)))
