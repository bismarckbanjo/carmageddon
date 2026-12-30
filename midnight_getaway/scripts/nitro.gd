extends Node3D
class_name Nitro

## Boost meter for the player's car. Earned by drifting, near misses, combos and smashed
## barricades; burned while the button is held.

const CAPACITY: float = 100.0
const START: float = 35.0
const BURN_RATE: float = 32.0 ## Per second: about three seconds from full.
const MIN_TO_START: float = 8.0 ## Stops the boost stuttering on an empty tank.
const DRIFT_RATE: float = 14.0 ## Per second of cornering on the handbrake.
const DRIFT_MIN_SPEED: float = 10.0
const NEAR_MISS: float = 20.0
const TRAFFIC_MISS: float = 10.0
const BARRICADE: float = 15.0
const HIT: float = 6.0 ## Per combo step, up to COMBO_CAP.
const COMBO_CAP: int = 3

var amount: float = START
var burning: bool = false

var _car: CarController
var _flames: Array[CPUParticles3D] = []


func setup(car: CarController) -> void:
	_car = car
	for side: float in [-0.55, 0.55]:
		var flame: CPUParticles3D = _make_flame()
		flame.position = Vector3(side, 0.32, -2.75)
		add_child(flame)
		_flames.append(flame)
	reset()


func reset() -> void:
	amount = START
	stop()
	for flame in _flames:
		flame.restart()
		flame.emitting = false


## Call before the car moves.
func step(delta: float, wanted: bool, accelerating: bool, steer: float) -> void:
	var can_burn: bool = amount > 0.0 if burning else amount >= MIN_TO_START
	burning = wanted and accelerating and can_burn
	if burning:
		amount = maxf(0.0, amount - BURN_RATE * delta)
	elif _car.is_drifting and absf(steer) > 0.3 and _car.forward_speed > DRIFT_MIN_SPEED:
		earn(DRIFT_RATE * delta)
	_car.boosting = burning
	for flame in _flames:
		flame.position.z = -2.75 - _car.extra_length
		flame.emitting = burning


func stop() -> void:
	burning = false
	_car.boosting = false
	for flame in _flames:
		flame.emitting = false


func earn(value: float) -> void:
	amount = minf(CAPACITY, amount + value)


func earn_hit(combo: int) -> void:
	earn(HIT * clampi(combo, 1, COMBO_CAP))


func _make_flame() -> CPUParticles3D:
	var mat := StandardMaterial3D.new()
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	mat.blend_mode = BaseMaterial3D.BLEND_MODE_ADD
	mat.billboard_mode = BaseMaterial3D.BILLBOARD_PARTICLES
	mat.billboard_keep_scale = true
	mat.vertex_color_use_as_albedo = true
	mat.albedo_texture = CarDamage.soft_dot()
	var quad := QuadMesh.new()
	quad.size = Vector2(0.55, 0.55)
	quad.material = mat
	var flame := CPUParticles3D.new()
	flame.mesh = quad
	flame.local_coords = true # Stays a tight jet behind the car at any speed.
	flame.amount = 24
	flame.lifetime = 0.22
	flame.direction = Vector3(0.0, 0.05, -1.0)
	flame.spread = 5.0
	flame.gravity = Vector3.ZERO
	flame.initial_velocity_min = 7.0
	flame.initial_velocity_max = 10.0
	var colors := Gradient.new()
	colors.set_color(0, Color(0.45, 0.75, 1.0, 0.9))
	colors.set_color(1, Color(1.0, 0.4, 0.1, 0.0))
	flame.color_ramp = colors
	flame.emitting = false
	return flame
