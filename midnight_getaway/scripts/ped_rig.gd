extends RefCounted
class_name PedRig

## Auto-rigger for the pre-sliced pedestrian GLBs.
##
## The source models ship as 6 static mesh slices in a T-pose (one has its hands in
## its pockets) with no skeleton. This merges the slices into a single mesh, locates the
## joints from the geometry, generates smooth bone weights, and re-cuts clean debris
## pieces along the new bone boundaries. Build once per model and share between peds.
##
## Conventions: models face +Z, +Y up, +X is the character's left. Every bone rests with
## an identity basis. `align[b]` turns the rest limb into the canonical stance (arms and
## legs hanging straight down), so animation is authored in one space for all models.

enum Bone {
	HIPS, SPINE, CHEST, NECK, HEAD,
	CLAV_L, UPPER_ARM_L, FOREARM_L, HAND_L,
	CLAV_R, UPPER_ARM_R, FOREARM_R, HAND_R,
	THIGH_L, SHIN_L, FOOT_L, TOE_L,
	THIGH_R, SHIN_R, FOOT_R, TOE_R,
}

const BONE_COUNT: int = 21
const PARENTS: Array[int] = [
	-1, Bone.HIPS, Bone.SPINE, Bone.CHEST, Bone.NECK,
	Bone.CHEST, Bone.CLAV_L, Bone.UPPER_ARM_L, Bone.FOREARM_L,
	Bone.CHEST, Bone.CLAV_R, Bone.UPPER_ARM_R, Bone.FOREARM_R,
	Bone.HIPS, Bone.THIGH_L, Bone.SHIN_L, Bone.FOOT_L,
	Bone.HIPS, Bone.THIGH_R, Bone.SHIN_R, Bone.FOOT_R,
]

## Debris pieces: the bone each one follows, in the order HEAD, TORSO, ARMS, LEGS.
const PIECE_ANCHORS: Array[int] = [
	Bone.HEAD, Bone.CHEST, Bone.UPPER_ARM_L, Bone.UPPER_ARM_R, Bone.THIGH_L, Bone.THIGH_R,
]
const TORSO_PIECE: int = 1
const _PIECE_OF_BONE: Array[int] = [
	1, 1, 1, 0, 0,
	1, 2, 2, 2,
	1, 3, 3, 3,
	4, 4, 4, 4,
	5, 5, 5, 5,
]

const BALL_OFFSET: float = 0.12 ## Ankle to ball of the foot.

var mesh: ArrayMesh
var skin: Skin
var joints := PackedVector3Array()
var align: Array[Quaternion] = []
var aabb: AABB
## Debris: { mesh: skinned ArrayMesh, anchor: int, is_torso: bool, offset: Vector3, size: Vector3 }.
## Offset (from the anchor joint) and size are measured in the canonical stance.
var pieces: Array[Dictionary] = []

var hands_in_pockets: bool = false
var is_skirt: bool = false
## How far the arms must hang outwards (radians) to clear the hips / jacket.
var arm_clearance: float = 0.14

var _tip_x: float = 0.0
var _hem_y: float = 0.0
var _verts := PackedVector3Array()


## Returns null when the scene holds no usable mesh.
static func build(scene: PackedScene) -> PedRig:
	var rig := PedRig.new()
	var root: Node = scene.instantiate()
	var normals := PackedVector3Array()
	var uvs := PackedVector2Array()
	var indices := PackedInt32Array()
	var material: Material = rig._merge(root, Transform3D.IDENTITY, normals, uvs, indices, null)
	root.free()
	if rig._verts.is_empty() or indices.is_empty():
		return null

	rig._locate_joints()
	rig._build_skinned_mesh(normals, uvs, indices, material)
	rig._verts = PackedVector3Array()
	return rig


## Skinned body, or a single debris piece when its mesh is given.
func create_skeleton(body_mesh: ArrayMesh = mesh) -> Skeleton3D:
	var skel := Skeleton3D.new()
	for b in BONE_COUNT:
		skel.add_bone(Bone.keys()[b])
	for b in BONE_COUNT:
		var parent: int = PARENTS[b]
		var offset: Vector3 = joints[b]
		if parent >= 0:
			skel.set_bone_parent(b, parent)
			offset -= joints[parent]
		skel.set_bone_rest(b, Transform3D(Basis.IDENTITY, offset))
	skel.reset_bone_poses()

	var mi := MeshInstance3D.new()
	mi.name = "Body"
	mi.mesh = body_mesh
	mi.skin = skin
	mi.custom_aabb = AABB(Vector3(-1.2, -0.4, -1.2), Vector3(2.4, 2.8, 2.4))
	skel.add_child(mi)
	mi.skeleton = NodePath("..")
	return skel


func _merge(node: Node, parent_xf: Transform3D, normals: PackedVector3Array,
		uvs: PackedVector2Array, indices: PackedInt32Array, material: Material) -> Material:
	var xf: Transform3D = parent_xf
	if node is Node3D:
		xf = parent_xf * (node as Node3D).transform
	if node is MeshInstance3D and (node as MeshInstance3D).mesh != null:
		var mi := node as MeshInstance3D
		for s in mi.mesh.get_surface_count():
			if material == null:
				material = mi.get_active_material(s)
			var arrays: Array = mi.mesh.surface_get_arrays(s)
			var src_verts: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
			var src_normals: PackedVector3Array = arrays[Mesh.ARRAY_NORMAL]
			var base: int = _verts.size()
			for i in src_verts.size():
				_verts.append(xf * src_verts[i])
				normals.append((xf.basis * src_normals[i]).normalized())
			uvs.append_array(arrays[Mesh.ARRAY_TEX_UV])
			for idx: int in arrays[Mesh.ARRAY_INDEX]:
				indices.append(base + idx)
	for c in node.get_children():
		material = _merge(c, xf, normals, uvs, indices, material)
	return material


# --- Joint placement -------------------------------------------------------------------

func _locate_joints() -> void:
	aabb = AABB(_verts[0], Vector3.ZERO)
	for v in _verts:
		aabb = aabb.expand(v)
	_tip_x = minf(aabb.end.x, -aabb.position.x)
	hands_in_pockets = _tip_x < 0.5

	var ankle_width: float = _half_width(0.06, 0.16)
	is_skirt = _half_width(0.25, 0.38) > ankle_width * 1.5
	if is_skirt:
		# Lowest height at which the garment is still clearly wider than the ankles.
		_hem_y = 1.0
		for v in _verts:
			if absf(v.x) > ankle_width * 1.4 and v.y < _hem_y:
				_hem_y = v.y

	joints.resize(BONE_COUNT)
	var spine_z: float = _centroid(0.95, 1.3, 0.0, 0.14, 0).z
	joints[Bone.HIPS] = Vector3(0.0, 0.95, spine_z)
	joints[Bone.SPINE] = Vector3(0.0, 1.06, spine_z)
	joints[Bone.CHEST] = Vector3(0.0, 1.21, spine_z - 0.01)
	var neck_z: float = _centroid(1.46, 1.53, 0.0, 0.09, 0).z
	joints[Bone.NECK] = Vector3(0.0, 1.46, neck_z)
	joints[Bone.HEAD] = Vector3(0.0, 1.55, neck_z + 0.01)

	for side: int in [1, -1]:
		var arm: int = Bone.CLAV_L if side > 0 else Bone.CLAV_R
		var leg: int = Bone.THIGH_L if side > 0 else Bone.THIGH_R
		var sx := float(side)
		if hands_in_pockets:
			joints[arm] = Vector3(0.05 * sx, 1.40, -0.03)
			joints[arm + 1] = Vector3(0.175 * sx, 1.38, -0.04)
			joints[arm + 2] = Vector3(0.225 * sx, 1.12, -0.06)
			joints[arm + 3] = Vector3(0.19 * sx, 0.90, 0.07)
		else:
			var wrist_x: float = _tip_x - 0.18
			var wrist: Vector3 = _centroid(1.2, 1.55, wrist_x - 0.05, wrist_x + 0.05, side)
			var elbow_x: float = lerpf(0.175, wrist_x, 0.53)
			joints[arm] = Vector3(0.05 * sx, wrist.y - 0.01, wrist.z)
			joints[arm + 1] = Vector3(0.175 * sx, wrist.y - 0.01, wrist.z)
			joints[arm + 2] = Vector3(elbow_x * sx, wrist.y - 0.005, wrist.z - 0.01)
			joints[arm + 3] = Vector3(wrist_x * sx, wrist.y, wrist.z)

		var knee: Vector3 = _centroid(0.43, 0.55, 0.0, 9.0, side)
		var ankle: Vector3 = _centroid(0.09, 0.15, 0.0, 9.0, side)
		if is_skirt:
			knee.x = ankle.x
			knee.z = ankle.z + 0.01
		joints[leg] = Vector3(0.092 * sx, 0.90, spine_z)
		joints[leg + 1] = Vector3(knee.x, 0.49, knee.z)
		joints[leg + 2] = Vector3(ankle.x, 0.085, ankle.z)
		joints[leg + 3] = Vector3(ankle.x, 0.02, ankle.z + BALL_OFFSET)

	if not hands_in_pockets:
		var hip_width: float = 0.0
		for v in _verts:
			if v.y > 0.82 and v.y < 1.05:
				hip_width = maxf(hip_width, absf(v.x))
		arm_clearance = clampf(asin(clampf((hip_width + 0.02 - 0.175) / 0.5, 0.0, 1.0)), 0.1, 0.36)

	align.resize(BONE_COUNT)
	align.fill(Quaternion.IDENTITY)
	for leg: int in [Bone.THIGH_L, Bone.THIGH_R]:
		align[leg] = _to_down(leg, leg + 1)
		align[leg + 1] = _to_down(leg + 1, leg + 2)
	if not hands_in_pockets:
		for arm: int in [Bone.UPPER_ARM_L, Bone.UPPER_ARM_R]:
			align[arm] = _to_down(arm, arm + 1)
			align[arm + 1] = _to_down(arm + 1, arm + 2)
			align[arm + 2] = align[arm + 1]


func _to_down(from_bone: int, to_bone: int) -> Quaternion:
	return Quaternion((joints[to_bone] - joints[from_bone]).normalized(), Vector3.DOWN)


func _half_width(y0: float, y1: float) -> float:
	var w: float = 0.0
	for v in _verts:
		if v.y >= y0 and v.y <= y1:
			w = maxf(w, absf(v.x))
	return w


## Bounds centre of vertices in a height band and |x| range (side 0 = both sides).
func _centroid(y0: float, y1: float, x0: float, x1: float, side: int) -> Vector3:
	var lo := Vector3.INF
	var hi := -Vector3.INF
	for v in _verts:
		if v.y < y0 or v.y > y1 or absf(v.x) < x0 or absf(v.x) > x1:
			continue
		if side != 0 and v.x * side < 0.0:
			continue
		lo = lo.min(v)
		hi = hi.max(v)
	if lo.x > hi.x:
		return Vector3((x0 + minf(x1, 0.2)) * 0.5 * side, (y0 + y1) * 0.5, 0.0)
	return (lo + hi) * 0.5


# --- Skinning --------------------------------------------------------------------------

## Weights depend only on position, so vertices duplicated along the original slice
## seams and UV seams always move together and never open a crack.
func _weigh(v: Vector3, w: PackedFloat32Array) -> void:
	w.fill(0.0)
	var ax: float = absf(v.x)
	var left: bool = v.x >= 0.0
	var arm: int = Bone.CLAV_L if left else Bone.CLAV_R

	var in_arm: float
	if hands_in_pockets:
		in_arm = smoothstep(0.13, 0.20, ax) * smoothstep(0.80, 0.90, v.y) * (1.0 - smoothstep(1.46, 1.52, v.y))
	else:
		var arm_y: float = joints[arm + 1].y
		var band: float = smoothstep(arm_y - 0.20, arm_y - 0.09, v.y) * (1.0 - smoothstep(arm_y + 0.08, arm_y + 0.14, v.y))
		band = maxf(band, smoothstep(0.27, 0.33, ax) * smoothstep(1.02, 1.12, v.y))
		in_arm = smoothstep(0.09, 0.22, ax) * band

	if in_arm > 0.0:
		var to_fore: float
		var to_hand: float = 0.0
		var to_upper: float
		if hands_in_pockets:
			var elbow_y: float = joints[arm + 2].y
			to_fore = 1.0 - smoothstep(elbow_y - 0.08, elbow_y + 0.08, v.y)
			to_upper = smoothstep(0.14, 0.20, ax)
		else:
			to_upper = smoothstep(0.12, 0.23, ax)
			to_fore = smoothstep(absf(joints[arm + 2].x) - 0.06, absf(joints[arm + 2].x) + 0.06, ax)
			to_hand = smoothstep(absf(joints[arm + 3].x) - 0.03, absf(joints[arm + 3].x) + 0.03, ax)
		w[arm] = in_arm * (1.0 - to_upper)
		w[arm + 1] = in_arm * to_upper * (1.0 - to_fore)
		w[arm + 2] = in_arm * to_upper * to_fore * (1.0 - to_hand)
		w[arm + 3] = in_arm * to_upper * to_fore * to_hand

	var rest: float = 1.0 - in_arm
	var in_leg: float = rest * (1.0 - smoothstep(0.78, 0.98, v.y))
	if in_leg > 0.0:
		var garment: bool = is_skirt and v.y > _hem_y - 0.01
		var seam: float = lerpf(0.001, 0.07, smoothstep(0.66, 0.84, v.y))
		if garment:
			seam = 0.16
		var to_left: float = smoothstep(-seam, seam, v.x)
		if garment:
			# Cloth hangs from the hips and is only partly pushed around by the legs.
			w[Bone.HIPS] += in_leg * 0.35
			in_leg *= 0.65
		for leg: int in [Bone.THIGH_L, Bone.THIGH_R]:
			var share: float = in_leg * (to_left if leg == Bone.THIGH_L else 1.0 - to_left)
			if share <= 0.0:
				continue
			var knee_y: float = joints[leg + 1].y
			var to_shin: float = 1.0 - smoothstep(knee_y - 0.07, knee_y + 0.07, v.y)
			if garment:
				to_shin *= 0.45
			var ankle: Vector3 = joints[leg + 2]
			var to_foot: float = 1.0 - smoothstep(ankle.y - 0.02, ankle.y + 0.05, v.y)
			# The instep slopes forwards, so it belongs to the foot higher up.
			to_foot = maxf(to_foot, smoothstep(0.05, 0.10, v.z - ankle.z) * (1.0 - smoothstep(0.14, 0.2, v.y)))
			if garment:
				to_foot = 0.0
			var to_toe: float = smoothstep(BALL_OFFSET - 0.025, BALL_OFFSET + 0.025, v.z - ankle.z)
			w[leg] += share * (1.0 - to_shin)
			w[leg + 1] += share * to_shin * (1.0 - to_foot)
			w[leg + 2] += share * to_shin * to_foot * (1.0 - to_toe)
			w[leg + 3] += share * to_shin * to_foot * to_toe
		rest *= smoothstep(0.78, 0.98, v.y)

	if rest > 0.0:
		var a: float = smoothstep(1.0, 1.11, v.y)
		var b: float = smoothstep(1.12, 1.28, v.y)
		var c: float = smoothstep(1.42, 1.49, v.y)
		var d: float = smoothstep(1.50, 1.58, v.y)
		w[Bone.HIPS] += rest * (1.0 - a)
		w[Bone.SPINE] += rest * a * (1.0 - b)
		w[Bone.CHEST] += rest * b * (1.0 - c)
		w[Bone.NECK] += rest * c * (1.0 - d)
		w[Bone.HEAD] += rest * d


func _build_skinned_mesh(normals: PackedVector3Array, uvs: PackedVector2Array,
		indices: PackedInt32Array, material: Material) -> void:
	# Canonical-stance position of every joint, used to pose the debris pieces.
	var stance := PackedVector3Array()
	stance.resize(BONE_COUNT)
	stance[0] = joints[0]
	for b in range(1, BONE_COUNT):
		var p: int = PARENTS[b]
		stance[b] = stance[p] + align[p] * (joints[b] - joints[p])

	var count: int = _verts.size()
	var bones := PackedInt32Array()
	var weights := PackedFloat32Array()
	bones.resize(count * 4)
	weights.resize(count * 4)
	var stance_verts := PackedVector3Array()
	stance_verts.resize(count)
	var vert_piece := PackedInt32Array()
	vert_piece.resize(count)

	var w := PackedFloat32Array()
	w.resize(BONE_COUNT)
	for i in count:
		_weigh(_verts[i], w)
		var picked: Array[int] = [0, 0, 0, 0]
		var total: float = 0.0
		for k in 4:
			var best: int = 0
			for b in range(1, BONE_COUNT):
				if w[b] > w[best]:
					best = b
			picked[k] = best
			weights[i * 4 + k] = w[best]
			total += w[best]
			w[best] = 0.0
		vert_piece[i] = _PIECE_OF_BONE[picked[0]]
		var sv := Vector3.ZERO
		for k in 4:
			var b: int = picked[k]
			var bw: float = weights[i * 4 + k] / total
			bones[i * 4 + k] = b
			weights[i * 4 + k] = bw
			if bw > 0.0:
				sv += (stance[b] + align[b] * (_verts[i] - joints[b])) * bw
		stance_verts[i] = sv

	var arrays: Array = []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = _verts
	arrays[Mesh.ARRAY_NORMAL] = normals
	arrays[Mesh.ARRAY_TEX_UV] = uvs
	arrays[Mesh.ARRAY_INDEX] = indices
	arrays[Mesh.ARRAY_BONES] = bones
	arrays[Mesh.ARRAY_WEIGHTS] = weights
	mesh = ArrayMesh.new()
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
	mesh.surface_set_material(0, material)

	skin = Skin.new()
	for b in BONE_COUNT:
		skin.add_bind(b, Transform3D(Basis.IDENTITY, -joints[b]))

	_build_pieces(stance, stance_verts, arrays, vert_piece, material)


func _build_pieces(stance: PackedVector3Array, stance_verts: PackedVector3Array, body: Array,
		vert_piece: PackedInt32Array, material: Material) -> void:
	var normals: PackedVector3Array = body[Mesh.ARRAY_NORMAL]
	var uvs: PackedVector2Array = body[Mesh.ARRAY_TEX_UV]
	var indices: PackedInt32Array = body[Mesh.ARRAY_INDEX]
	var bones: PackedInt32Array = body[Mesh.ARRAY_BONES]
	var weights: PackedFloat32Array = body[Mesh.ARRAY_WEIGHTS]
	for piece in PIECE_ANCHORS.size():
		var remap: Dictionary = {}
		var pv := PackedVector3Array()
		var pn := PackedVector3Array()
		var pu := PackedVector2Array()
		var pi := PackedInt32Array()
		var pb := PackedInt32Array()
		var pw := PackedFloat32Array()
		var lo := Vector3.INF
		var hi := -Vector3.INF
		for t in range(0, indices.size(), 3):
			var a: int = vert_piece[indices[t]]
			var b: int = vert_piece[indices[t + 1]]
			var c: int = vert_piece[indices[t + 2]]
			# Majority vote; a three-way tie goes to the first corner.
			var owner_piece: int = b if b == c else a
			if owner_piece != piece:
				continue
			for k in 3:
				var src: int = indices[t + k]
				if not remap.has(src):
					remap[src] = pv.size()
					pv.append(_verts[src])
					pb.append_array(bones.slice(src * 4, src * 4 + 4))
					pw.append_array(weights.slice(src * 4, src * 4 + 4))
					lo = lo.min(stance_verts[src])
					hi = hi.max(stance_verts[src])
					pn.append(normals[src])
					pu.append(uvs[src])
				pi.append(remap[src])
		if pi.is_empty():
			continue
		var arrays: Array = []
		arrays.resize(Mesh.ARRAY_MAX)
		arrays[Mesh.ARRAY_VERTEX] = pv
		arrays[Mesh.ARRAY_NORMAL] = pn
		arrays[Mesh.ARRAY_TEX_UV] = pu
		arrays[Mesh.ARRAY_INDEX] = pi
		arrays[Mesh.ARRAY_BONES] = pb
		arrays[Mesh.ARRAY_WEIGHTS] = pw
		var piece_mesh := ArrayMesh.new()
		piece_mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
		piece_mesh.surface_set_material(0, material)
		var anchor: int = PIECE_ANCHORS[piece]
		pieces.append({
			"mesh": piece_mesh, "anchor": anchor, "is_torso": piece == TORSO_PIECE,
			"offset": (lo + hi) * 0.5 - stance[anchor], "size": hi - lo,
		})
