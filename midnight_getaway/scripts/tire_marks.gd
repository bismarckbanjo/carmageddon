extends Node3D
class_name TireMarks

## Rubber laid on the road by skidding cars, plus smoke from the player's rear tires.
## Every mark is one instance in a single MultiMesh; the oldest are reused when it fills up.

const CAPACITY: int = 3000
const SEGMENT: float = 0.6 ## Metres of road per mark.
const BREAK: float = 3.0 ## A longer jump than this is a teleport, not a skid.
const WIDTH: float = 0.24
const LIFT: float = 0.035 ## Just above the painted lines.
const LIFETIME: float = 25.0 ## Seconds before a mark has faded away.
const MARK_FROM: float = 0.2 ## Least skid that leaves a mark...
const SMOKE_FROM: float = 0.4 ## ...and that makes smoke.

const SHADER: String = "
shader_type spatial;
render_mode unshaded, cull_disabled, depth_draw_never, shadows_disabled;
uniform float now = 0.0;
uniform float lifetime = 25.0;
varying float strength;
void vertex() {
	float age = now - INSTANCE_CUSTOM.x;
	strength = INSTANCE_CUSTOM.y * (1.0 - smoothstep(lifetime * 0.5, lifetime, age));
}
void fragment() {
	ALBEDO = vec3(0.004, 0.004, 0.006);
	// Softer towards the sides of the tread.
	ALPHA = strength * smoothstep(0.0, 0.25, 0.5 - abs(UV.x - 0.5));
}
"

var _marks: MultiMesh
var _material: ShaderMaterial
var _next: int = 0
var _now: float = 0.0
var _last: Dictionary = {} ## Rear wheel -> where its current mark got to (Vector3)
var _pavements: Array[Rect2] = []
var _smoke: Array[CPUParticles3D] = []
var _smoke_car: CarController


func setup(player: CarController, pavements: Array[Rect2]) -> void:
	_pavements = pavements
	_smoke_car = player
	var shader := Shader.new()
	shader.code = SHADER
	_material = ShaderMaterial.new()
	_material.shader = shader
	_material.set_shader_parameter("lifetime", LIFETIME)
	var quad := PlaneMesh.new()
	quad.size = Vector2.ONE
	quad.material = _material
	_marks = MultiMesh.new()
	_marks.transform_format = MultiMesh.TRANSFORM_3D
	_marks.use_custom_data = true
	_marks.mesh = quad
	_marks.instance_count = CAPACITY
	_marks.visible_instance_count = 0
	var holder := MultiMeshInstance3D.new()
	holder.multimesh = _marks
	holder.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	var half: float = CityBuilder.ARENA_HALF
	holder.custom_aabb = AABB(Vector3(-half, -1.0, -half), Vector3(half * 2.0, 3.0, half * 2.0))
	add_child(holder)
	for wheel in player.rear_wheels():
		var puffs: CPUParticles3D = _make_smoke()
		add_child(puffs)
		_smoke.append(puffs)


func reset() -> void:
	_next = 0
	_now = 0.0
	_marks.visible_instance_count = 0
	_last.clear()
	for puffs in _smoke:
		puffs.restart()
		puffs.emitting = false


## Call once per tick after the cars have moved.
func step(delta: float, police: Array[PatrolAI]) -> void:
	_now += delta
	_material.set_shader_parameter("now", _now)
	_lay(_smoke_car)
	for unit in police:
		_lay(unit)
	var wheels: Array[Node3D] = _smoke_car.rear_wheels()
	for i in _smoke.size():
		# High enough that the puffs aren't cut off by the road.
		_smoke[i].global_position = _on_road(_smoke_car.wheel_spot(wheels[i])) + Vector3(0.0, 0.45, 0.0)
		_smoke[i].emitting = _smoke_car.skid > SMOKE_FROM


## Call instead of step() in the menus, so smoke doesn't keep pouring out.
func idle() -> void:
	_last.clear()
	for puffs in _smoke:
		puffs.emitting = false


func _lay(car: CarController) -> void:
	for wheel in car.rear_wheels():
		if car.skid < MARK_FROM:
			_last.erase(wheel)
			continue
		var here: Vector3 = _on_road(car.wheel_spot(wheel))
		if not _last.has(wheel):
			_last[wheel] = here
			continue
		var from: Vector3 = _last[wheel]
		var length: float = from.distance_to(here)
		if length < SEGMENT:
			continue
		_last[wheel] = here
		if length < BREAK:
			_add_mark(from, here, length, car.skid)


func _add_mark(from: Vector3, to: Vector3, length: float, skid: float) -> void:
	var along: Vector3 = (to - from) / length
	var side: Vector3 = Vector3.UP.cross(along).normalized()
	var shape := Basis(side * WIDTH, along.cross(side), along * length)
	_marks.set_instance_transform(_next, Transform3D(shape, (from + to) * 0.5))
	_marks.set_instance_custom_data(_next, Color(_now, 0.35 + 0.5 * skid, 0.0, 0.0))
	_marks.visible_instance_count = maxi(_marks.visible_instance_count, _next + 1)
	_next = (_next + 1) % CAPACITY


## The point on the road or pavement surface under `pos`.
func _on_road(pos: Vector3) -> Vector3:
	var height: float = LIFT
	for pad in _pavements:
		if pad.has_point(Vector2(pos.x, pos.z)):
			height += CityBuilder.CURB_HEIGHT
			break
	return Vector3(pos.x, height, pos.z)


func _make_smoke() -> CPUParticles3D:
	var mat := StandardMaterial3D.new()
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	mat.billboard_mode = BaseMaterial3D.BILLBOARD_PARTICLES
	mat.billboard_keep_scale = true
	mat.vertex_color_use_as_albedo = true
	mat.albedo_color = Color(0.72, 0.74, 0.8, 0.28)
	mat.albedo_texture = CarDamage.soft_dot()
	var quad := QuadMesh.new()
	quad.size = Vector2(0.8, 0.8)
	quad.material = mat
	var puffs := CPUParticles3D.new()
	puffs.mesh = quad
	puffs.local_coords = false
	puffs.amount = 70
	puffs.lifetime = 1.1
	puffs.emission_shape = CPUParticles3D.EMISSION_SHAPE_SPHERE
	puffs.emission_sphere_radius = 0.3
	puffs.direction = Vector3.UP
	puffs.spread = 40.0
	puffs.gravity = Vector3(0.0, 0.9, 0.0)
	puffs.initial_velocity_min = 0.6
	puffs.initial_velocity_max = 1.6
	puffs.scale_amount_min = 0.7
	puffs.scale_amount_max = 1.2
	var growth := Curve.new()
	growth.max_value = 3.5
	growth.add_point(Vector2(0.0, 0.6))
	growth.add_point(Vector2(1.0, 3.0))
	puffs.scale_amount_curve = growth
	var fade := Gradient.new()
	fade.set_color(0, Color.WHITE)
	fade.set_color(1, Color(1, 1, 1, 0))
	puffs.color_ramp = fade
	puffs.emitting = false
	return puffs
