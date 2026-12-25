extends RefCounted
class_name Dents

## Dents in one car's bodywork. The bending happens in assets/shaders/car_body.gdshader;
## this keeps the list of dents and hands it to every material on the car.

const SHADER: Shader = preload("res://assets/shaders/car_body.gdshader")
const MAX_DENTS: int = 12 ## Same as in the shader.
const MERGE_DIST: float = 0.55 ## A hit this close to an old dent deepens it.
const MAX_DEPTH: float = 0.36
const MAX_SIDE_DEPTH: float = 0.14 ## The wheels are right behind the sides.

var materials: Array[ShaderMaterial] = []
var _spots: Array[Vector4] = []
var _pushes: Array[Vector4] = []


## Gives a mesh dentable copies of its materials. `to_car` turns mesh space into car space.
## Returns the copies, one per surface.
func add_mesh(node: MeshInstance3D, to_car: Transform3D) -> Array[ShaderMaterial]:
	var made: Array[ShaderMaterial] = []
	for s in node.mesh.get_surface_count():
		var old := node.get_active_material(s) as StandardMaterial3D
		var mat := ShaderMaterial.new()
		mat.shader = SHADER
		mat.set_shader_parameter("to_car", to_car)
		mat.set_shader_parameter("from_car", to_car.affine_inverse())
		if old != null:
			_copy(old, mat)
		node.set_surface_override_material(s, mat)
		made.append(mat)
	materials.append_array(made)
	_send(made)
	return made


func _copy(old: StandardMaterial3D, mat: ShaderMaterial) -> void:
	mat.set_shader_parameter("albedo", old.albedo_color)
	mat.set_shader_parameter("roughness", old.roughness)
	mat.set_shader_parameter("metallic", old.metallic)
	if old.albedo_texture != null:
		mat.set_shader_parameter("albedo_map", old.albedo_texture)
	if old.roughness_texture != null:
		mat.set_shader_parameter("surface_map", old.roughness_texture)
	if old.normal_enabled and old.normal_texture != null:
		mat.set_shader_parameter("normal_map", old.normal_texture)
		mat.set_shader_parameter("normal_scale", old.normal_scale)
	if old.emission_enabled:
		mat.set_shader_parameter("emission", old.emission)
		mat.set_shader_parameter("emission_energy", old.emission_energy_multiplier)
	if old.vertex_color_use_as_albedo:
		mat.set_shader_parameter("vertex_paint", true)
		if old.shading_mode == BaseMaterial3D.SHADING_MODE_UNSHADED:
			mat.set_shader_parameter("vertex_glow", 1.0)


## Dents the car at `spot` (car space), pushing the metal along `dir`.
func hit(spot: Vector3, dir: Vector3, depth: float, radius: float) -> void:
	var limit: float = lerpf(MAX_DEPTH, MAX_SIDE_DEPTH, absf(dir.x))
	var push: Vector3 = dir * minf(depth, limit)
	for i in _spots.size():
		var old: Vector4 = _spots[i]
		var old_push := Vector3(_pushes[i].x, _pushes[i].y, _pushes[i].z)
		if Vector3(old.x, old.y, old.z).distance_to(spot) < MERGE_DIST and old_push.dot(push) > 0.0:
			var deeper: Vector3 = (old_push + push * 0.6).limit_length(limit)
			_pushes[i] = Vector4(deeper.x, deeper.y, deeper.z, 0.0)
			_spots[i].w = maxf(old.w, radius)
			_send(materials)
			return
	if _spots.size() >= MAX_DENTS:
		var least: int = 0
		for i in _pushes.size():
			if _pushes[i].length() < _pushes[least].length():
				least = i
		_spots.remove_at(least)
		_pushes.remove_at(least)
	_spots.append(Vector4(spot.x, spot.y, spot.z, radius))
	_pushes.append(Vector4(push.x, push.y, push.z, 0.0))
	_send(materials)


## Dents whichever part of a car `half` wide and long faces `from` (car space, pointing out).
## Returns where the blow landed.
func crash(from: Vector3, half: Vector2, speed: float) -> Vector3:
	var spot: Vector3 = outline_point(from, half, randf_range(-1.0, 1.0))
	var inwards := Vector3(0.0, 0.0, -signf(spot.z)) if absf(spot.z) > half.y - 0.01 else Vector3(-signf(spot.x), 0.0, 0.0)
	var power: float = clampf((speed - 3.0) / 30.0, 0.05, 1.0)
	hit(spot, inwards, 0.06 + 0.26 * power, 0.6 + 0.55 * power)
	return spot


## Beats the dents out: 0 leaves none, 1 leaves them all.
func ease_out(kept: float) -> void:
	if _spots.is_empty():
		return
	if kept < 0.02:
		_spots.clear()
		_pushes.clear()
	for i in _pushes.size():
		_pushes[i] *= kept
	_send(materials)


## Copy of the dents, for restore().
func save() -> Array:
	return [_spots.duplicate(), _pushes.duplicate()]


func restore(saved: Array) -> void:
	_spots.assign(saved[0] if not saved.is_empty() else [])
	_pushes.assign(saved[1] if not saved.is_empty() else [])
	_send(materials)


func count() -> int:
	return _spots.size()


func deepest() -> float:
	var best: float = 0.0
	for push in _pushes:
		best = maxf(best, push.length())
	return best


func set_all(param: StringName, value: Variant) -> void:
	for mat in materials:
		mat.set_shader_parameter(param, value)


func _send(targets: Array[ShaderMaterial]) -> void:
	var spots := PackedVector4Array(_spots)
	var pushes := PackedVector4Array(_pushes)
	spots.resize(MAX_DENTS)
	pushes.resize(MAX_DENTS)
	for mat in targets:
		mat.set_shader_parameter("dent_spot", spots)
		mat.set_shader_parameter("dent_push", pushes)
		mat.set_shader_parameter("dent_count", _spots.size())


## Where on a car's outline a hit from `from` (car space, pointing outwards) lands.
static func outline_point(from: Vector3, half: Vector2, along: float) -> Vector3:
	var spot := Vector3(0.0, 0.32, 0.0)
	if absf(from.z) * half.x > absf(from.x) * half.y * 0.55:
		spot.z = signf(from.z) * half.y
		spot.x = clampf(from.x / maxf(absf(from.z), 0.01) * half.y + along * 0.55, -half.x * 0.8, half.x * 0.8)
	else:
		spot.x = signf(from.x) * half.x
		spot.z = clampf(from.z / maxf(absf(from.x), 0.01) * half.x + along * 1.3, -half.y * 0.8, half.y * 0.8)
	return spot
