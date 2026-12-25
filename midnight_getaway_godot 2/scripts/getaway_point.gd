extends Node3D
class_name GetawayPoint

## Glowing ring and beam on the road. Reaching it unseen ends the run as an escape.

const RADIUS: float = 7.0
const CLEAR_COLOR := Color(0.2, 1.0, 0.55)
const SEEN_COLOR := Color(1.0, 0.62, 0.15)

var active: bool = false

var _ring_mat: StandardMaterial3D
var _beam_mat: StandardMaterial3D
var _time: float = 0.0


func _ready() -> void:
	_ring_mat = _make_material(0.85)
	var torus := TorusMesh.new()
	torus.inner_radius = RADIUS - 0.5
	torus.outer_radius = RADIUS
	torus.material = _ring_mat
	_add_mesh(torus, 0.15)

	_beam_mat = _make_material(0.16)
	_beam_mat.cull_mode = BaseMaterial3D.CULL_DISABLED
	var beam := CylinderMesh.new()
	beam.top_radius = RADIUS * 0.8
	beam.bottom_radius = RADIUS * 0.8
	beam.height = 60.0
	beam.cap_top = false
	beam.cap_bottom = false
	beam.material = _beam_mat
	_add_mesh(beam, 30.0)
	visible = false


func open_at(pos: Vector3) -> void:
	global_position = pos
	active = true
	visible = true


func close() -> void:
	active = false
	visible = false


func contains(pos: Vector3) -> bool:
	return active and Vector2(pos.x - global_position.x, pos.z - global_position.z).length() < RADIUS


func update_look(delta: float, seen: bool) -> void:
	_time += delta
	var color: Color = SEEN_COLOR if seen else CLEAR_COLOR
	_ring_mat.albedo_color = Color(color, 0.85)
	_beam_mat.albedo_color = Color(color, 0.14 + 0.05 * sin(_time * 3.0))


func _make_material(alpha: float) -> StandardMaterial3D:
	var mat := StandardMaterial3D.new()
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	mat.albedo_color = Color(CLEAR_COLOR, alpha)
	mat.disable_fog = true
	return mat


func _add_mesh(mesh: Mesh, height: float) -> void:
	var instance := MeshInstance3D.new()
	instance.mesh = mesh
	instance.position.y = height
	instance.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(instance)
