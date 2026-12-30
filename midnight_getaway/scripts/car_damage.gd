extends Node3D
class_name CarDamage

## Health of the player's car: crashes and rams wear it down, which hurts handling and
## makes the hood smoke. Attached to the car it tracks.

const MAX_HEALTH: float = 100.0
const WALL_MIN_SPEED: float = 6.0 ## Gentler contact does no harm.
const WALL_DAMAGE: float = 0.5 ## Per m/s into the wall above that.
const WALL_COOLDOWN: float = 0.3 ## So one crash isn't counted over several ticks.
const RAM_BASE: float = 2.0
const RAM_DAMAGE: float = 0.2 ## Per m/s of closing speed.
const BARRICADE_DAMAGE: float = 5.0
const WEAR_BELOW: float = 60.0 ## Handling and smoke start here.
const FIRE_BELOW: float = 25.0
const HOOD := Vector3(0.0, 0.85, 1.7)

var health: float = MAX_HEALTH
var frailty: float = 1.0 ## Some cars take crashes better than others.

var _car: CarController
var _smoke: CPUParticles3D
var _smoke_mat: StandardMaterial3D
var _fire: CPUParticles3D
var _wall_timer: float = 0.0


func setup(car: CarController) -> void:
	_car = car
	var texture: GradientTexture2D = soft_dot()
	_smoke_mat = _puff_material(texture)
	_smoke = _make_puffs(_smoke_mat, 80, 1.3, 1.3, 2.4)
	var fire_mat: StandardMaterial3D = _puff_material(texture)
	fire_mat.blend_mode = BaseMaterial3D.BLEND_MODE_ADD
	fire_mat.albedo_color = Color(1.0, 0.45, 0.1, 0.8)
	_fire = _make_puffs(fire_mat, 36, 0.35, 0.8, 1.4)
	reset()


func reset() -> void:
	health = MAX_HEALTH
	_wall_timer = 0.0
	_refresh()
	_smoke.restart()
	_fire.restart()
	_smoke.emitting = false
	_fire.emitting = false


## Call once per tick after the car has moved. Uses the car's hardest wall contact.
func step(delta: float) -> void:
	_wall_timer -= delta
	var hit: float = _car.last_hit_strength
	if hit > WALL_MIN_SPEED and _wall_timer <= 0.0:
		_wall_timer = WALL_COOLDOWN
		hurt((hit - WALL_MIN_SPEED) * WALL_DAMAGE)


func rammed(closing_speed: float) -> void:
	hurt(RAM_BASE + closing_speed * RAM_DAMAGE)


func hurt(amount: float) -> void:
	health = maxf(0.0, health - amount * frailty)
	_refresh()


func repair(amount: float) -> void:
	health = minf(MAX_HEALTH, health + amount)
	_refresh()


## Takes on the health of whichever car the player got into.
func restore(value: float) -> void:
	health = value
	_wall_timer = 0.0
	_refresh()


func is_wrecked() -> bool:
	return health <= 0.0


## Smoke comes from the front, which is further forward on a bus.
func move_hood(extra: float) -> void:
	for puffs: CPUParticles3D in [_smoke, _fire]:
		puffs.position.z = HOOD.z + extra


func _refresh() -> void:
	var wear: float = clampf((WEAR_BELOW - health) / WEAR_BELOW, 0.0, 1.0)
	_car.wear = wear
	_smoke.emitting = wear > 0.0
	_fire.emitting = health < FIRE_BELOW
	# Light wisps turn to thick grey smoke, kept pale enough to show at night.
	var shade: float = lerpf(0.75, 0.38, wear)
	_smoke_mat.albedo_color = Color(shade, shade, shade, lerpf(0.2, 0.75, wear))


func _make_puffs(mat: StandardMaterial3D, amount: int, lifetime: float, size: float, rise: float) -> CPUParticles3D:
	var puffs := CPUParticles3D.new()
	puffs.position = HOOD
	puffs.local_coords = false
	puffs.amount = amount
	puffs.lifetime = lifetime
	puffs.emission_shape = CPUParticles3D.EMISSION_SHAPE_SPHERE
	puffs.emission_sphere_radius = 0.35
	puffs.direction = Vector3.UP
	puffs.spread = 18.0
	puffs.gravity = Vector3(0.0, 0.8, 0.0)
	puffs.initial_velocity_min = rise * 0.7
	puffs.initial_velocity_max = rise * 1.3
	puffs.scale_amount_min = 0.7
	puffs.scale_amount_max = 1.3
	var growth := Curve.new()
	growth.max_value = 2.5
	growth.add_point(Vector2(0.0, 0.5))
	growth.add_point(Vector2(1.0, 2.2))
	puffs.scale_amount_curve = growth
	var fade := Gradient.new()
	fade.set_color(0, Color.WHITE)
	fade.set_color(1, Color(1, 1, 1, 0))
	puffs.color_ramp = fade
	var quad := QuadMesh.new()
	quad.size = Vector2(size, size)
	quad.material = mat
	puffs.mesh = quad
	puffs.emitting = false
	add_child(puffs)
	return puffs


func _puff_material(texture: Texture2D) -> StandardMaterial3D:
	var mat := StandardMaterial3D.new()
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	mat.billboard_mode = BaseMaterial3D.BILLBOARD_PARTICLES
	mat.billboard_keep_scale = true
	mat.vertex_color_use_as_albedo = true
	mat.albedo_texture = texture
	return mat


static func soft_dot() -> GradientTexture2D:
	var gradient := Gradient.new()
	gradient.set_color(0, Color.WHITE)
	gradient.set_color(1, Color(1, 1, 1, 0))
	var texture := GradientTexture2D.new()
	texture.gradient = gradient
	texture.width = 64
	texture.height = 64
	texture.fill = GradientTexture2D.FILL_RADIAL
	texture.fill_from = Vector2(0.5, 0.5)
	texture.fill_to = Vector2(1.0, 0.5)
	return texture
