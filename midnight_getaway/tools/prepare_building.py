"""Turns a full-size Meshy building into one light enough for the game.

Closes cracks along the texture seams before cutting the triangle count (skipping that is
what tears walls open) and keeps hard edges crisp. Cutting triangles also drags the painted
windows out of place, so the small model gets a new texture, painted from the full-size one.

    blender -b -P tools/prepare_building.py -- in.glb out.glb [triangles] [texture size] [--no-figures] [--reskin]

--no-figures removes small free-standing things at street level, such as model people.
--reskin wraps the model in one closed skin first. Use it when the result comes out crumpled,
which happens to models made of many thin overlapping pieces.
Always look at the result.
"""
import json
import hashlib
import math
import os
import sys

import bmesh
import bpy

SHARP = math.radians(25)
FIGURE_WIDTH = 0.05  # Shares of the building's height.
FIGURE_TOP = 0.13
SKIN_DETAIL = 300  # Steps along the longest side.

args = sys.argv[sys.argv.index("--") + 1:]
no_figures = "--no-figures" in args
reskin = "--reskin" in args
args = [a for a in args if not a.startswith("--")]
source, target = os.path.abspath(args[0]), os.path.abspath(args[1])
triangles = int(args[2]) if len(args) > 2 else 20000
texture = int(args[3]) if len(args) > 3 else 2048


def load():
    bpy.ops.wm.read_factory_settings(use_empty=True)
    if source.endswith((".usdz", ".usdc")):
        bpy.ops.wm.usd_import(filepath=source)
    else:
        bpy.ops.import_scene.gltf(filepath=source)
    parts = [o for o in bpy.data.objects if o.type == "MESH"]
    for item in bpy.data.objects:
        item.select_set(item in parts)
    bpy.context.view_layer.objects.active = parts[0]
    if len(parts) > 1:
        bpy.ops.object.join()
    body = bpy.context.view_layer.objects.active
    bpy.ops.object.parent_clear(type="CLEAR_KEEP_TRANSFORM")
    bpy.ops.object.transform_apply(location=True, rotation=True, scale=True)
    for item in list(bpy.data.objects):
        if item != body:
            bpy.data.objects.remove(item)
    return body


def islands(mesh):
    left = set(mesh.verts)
    while left:
        found, queue = set(), [left.pop()]
        while queue:
            vert = queue.pop()
            found.add(vert)
            for edge in vert.link_edges:
                other = edge.other_vert(vert)
                if other in left:
                    left.remove(other)
                    queue.append(other)
        yield found


def clean(body):
    mesh = bmesh.new()
    mesh.from_mesh(body.data)
    size = max(body.dimensions)
    bmesh.ops.remove_doubles(mesh, verts=mesh.verts, dist=size * 1e-5)
    if no_figures:
        floor = min(v.co.z for v in mesh.verts)
        height = max(v.co.z for v in mesh.verts) - floor
        gone = []
        for part in islands(mesh):
            spans = [max(v.co[i] for v in part) - min(v.co[i] for v in part) for i in range(3)]
            top = max(v.co.z for v in part) - floor
            if len(part) > 40 and max(spans[:2]) < FIGURE_WIDTH * height and top < FIGURE_TOP * height:
                gone.extend(part)
        bmesh.ops.delete(mesh, geom=gone, context="VERTS")
        print("removed figures:", len(gone), "vertices")
    # Weld split UV seams before simplification; only seal tiny accidental holes.
    bmesh.ops.dissolve_degenerate(mesh, edges=list(mesh.edges), dist=size * 1e-7)
    boundary = {e for e in mesh.edges if e.is_boundary}
    repaired = 0
    while boundary:
        edge = boundary.pop()
        group, queue = [edge], [edge]
        while queue:
            for vertex in queue.pop().verts:
                for other in vertex.link_edges:
                    if other in boundary:
                        boundary.remove(other)
                        group.append(other)
                        queue.append(other)
        verts = {v for e in group for v in e.verts}
        span = max(max(v.co[i] for v in verts) - min(v.co[i] for v in verts) for i in range(3))
        if span < size * 0.012 and all(sum(e in group for e in v.link_edges) == 2 for v in verts):
            repaired += len(bmesh.ops.holes_fill(mesh, edges=group, sides=0)['faces'])
    bmesh.ops.recalc_face_normals(mesh, faces=list(mesh.faces))
    print("small holes sealed:", repaired)
    mesh.to_mesh(body.data)
    mesh.free()
    if body.data.has_custom_normals:
        bpy.ops.mesh.customdata_custom_splitnormals_clear()


def count(body):
    return sum(len(p.vertices) - 2 for p in body.data.polygons)


def wrap(body):
    skin = body.modifiers.new("skin", "REMESH")
    skin.mode = "VOXEL"
    skin.voxel_size = max(body.dimensions) / SKIN_DETAIL
    bpy.ops.object.modifier_apply(modifier="skin")
    print("reskinned:", count(body), "triangles")


def slim(body):
    body.modifiers.new("slim", "DECIMATE").ratio = triangles / count(body)
    bpy.ops.object.modifier_apply(modifier="slim")


def repaint(body, original):
    """Gives `body` a fresh texture layout and copies the original's colours onto it."""
    for slot in original.material_slots:
        tree = slot.material.node_tree
        shader = next(n for n in tree.nodes if n.type == "BSDF_PRINCIPLED")
        glow = tree.nodes.new("ShaderNodeEmission")
        if shader.inputs["Base Color"].links:
            tree.links.new(shader.inputs["Base Color"].links[0].from_socket, glow.inputs["Color"])
        else:
            glow.inputs["Color"].default_value = shader.inputs["Base Color"].default_value
        output = next(n for n in tree.nodes if n.type == "OUTPUT_MATERIAL")
        tree.links.new(glow.outputs[0], output.inputs["Surface"])

    material = bpy.data.materials.new("Building")
    material.use_nodes = True
    tree = material.node_tree
    paint = tree.nodes.new("ShaderNodeTexImage")
    paint.image = bpy.data.images.new("paint", texture, texture)
    shader = next(n for n in tree.nodes if n.type == "BSDF_PRINCIPLED")
    tree.links.new(paint.outputs["Color"], shader.inputs["Base Color"])
    tree.nodes.active = paint
    body.data.materials.clear()
    body.data.materials.append(material)

    while body.data.uv_layers:
        body.data.uv_layers.remove(body.data.uv_layers[0])
    body.data.uv_layers.new(name="UVMap")
    bpy.ops.object.mode_set(mode="EDIT")
    bpy.ops.mesh.select_all(action="SELECT")
    bpy.ops.uv.smart_project(angle_limit=math.radians(60), island_margin=0.001)
    bpy.ops.object.mode_set(mode="OBJECT")

    scene = bpy.context.scene
    scene.render.engine = "CYCLES"
    scene.cycles.samples = 4
    size = max(body.dimensions)
    original.select_set(True)
    body.select_set(True)
    bpy.context.view_layer.objects.active = body
    bpy.ops.object.bake(type="EMIT", use_selected_to_active=True, cage_extrusion=size * 0.01,
            max_ray_distance=size * 0.03, margin=8)
    bpy.data.objects.remove(original)


def simplify_material(material):
    tree = material.node_tree
    shader = next(n for n in tree.nodes if n.type == "BSDF_PRINCIPLED")
    for name in ("Metallic", "Roughness", "Normal", "Emission Color"):
        for link in list(shader.inputs[name].links):
            tree.links.remove(link)
    shader.inputs["Metallic"].default_value = 0.0
    shader.inputs["Roughness"].default_value = 0.85
    shader.inputs["Emission Strength"].default_value = 0.0
    for link in shader.inputs["Base Color"].links:
        image = link.from_node.image
        if max(image.size) > texture:
            image.scale(texture, texture)
        image.pixels[0] = image.pixels[0]  # Marks it changed, so it is always saved again as a JPEG.


body = load()
input_triangles = count(body)
original = None
if reskin or count(body) > triangles * 2:
    original = body.copy()
    original.data = body.data.copy()
    original.data.materials.clear()
    for slot in body.material_slots:
        original.data.materials.append(slot.material.copy())
    bpy.context.collection.objects.link(original)
    original.select_set(False)
clean(body)
if reskin:
    wrap(body)
if count(body) > triangles:
    slim(body)
bpy.ops.object.shade_smooth()
body.data.set_sharp_from_angle(angle=SHARP)
if original:
    repaint(body, original)
for slot in body.material_slots:
    simplify_material(slot.material)
# Decimation can leave zero-area polygons; validate the final mesh before export.
body.data.validate(verbose=True)
body.data.update()
bpy.ops.export_scene.gltf(filepath=target, export_format="GLB", export_image_format="JPEG",
        export_image_quality=85, export_animations=False)
print("DONE %s: %d triangles, %s, %.0f KB" % (os.path.basename(target), count(body),
        " x ".join("%.2f" % d for d in body.dimensions), os.path.getsize(target) / 1024))

# Sidecar records exact source and output, not an artistic approval.
mesh = bmesh.new()
mesh.from_mesh(body.data)
bmesh.ops.remove_doubles(mesh, verts=list(mesh.verts), dist=max(body.dimensions) * 1e-6)
report = dict(source=source, source_sha256=hashlib.sha256(open(source, "rb").read()).hexdigest(),
    output_sha256=hashlib.sha256(open(target, "rb").read()).hexdigest(),
    source_triangles=input_triangles, triangles=count(body), texture_limit=texture,
    bytes=os.path.getsize(target), boundary_edges=sum(e.is_boundary for e in mesh.edges),
    nonmanifold_edges=sum(not e.is_manifold and not e.is_boundary for e in mesh.edges),
    reskin=reskin, dimensions=list(body.dimensions))
mesh.free()
with open(target + ".json", "w") as f:
    json.dump(report, f, indent=2)
