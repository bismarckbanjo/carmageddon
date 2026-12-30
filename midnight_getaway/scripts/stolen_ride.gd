extends Node3D
class_name StolenRide

## Makes the player's car look and drive like whatever was stolen. The convertible is the
## player's own model; anything else is a traffic car's body worn over it.

const CONVERTIBLE: String = "convertible"
## What each vehicle is like. Anything left out is as on the convertible.
## speed: top speed, m/s. accel, reverse, brake: how hard it pushes and stops. frailty: how much each crash hurts.
## The rest are explained at the top of car_controller.gd.
const CARS: Dictionary = {
	"convertible": {
		"title": "CONVERTIBLE  -  BORN TO DRIFT",
		"speed": 36.0, "accel": 30.0, "brake": 42.0, "reverse": 14.0, "frailty": 1.0, "mass": 1.0,
		"launch": 1.0, "turn": 2.05, "lag": 0.0, "loose": 0.0, "lean": 1.0,
		"can_drift": true, "drift_turn": 3.2, "drift_kept": 0.58, "pitch": 1.0,
	},
	"sports": {
		"title": "SPORTS CAR  -  FAST BUT FRAGILE",
		"speed": 43.0, "accel": 41.0, "brake": 50.0, "frailty": 1.5, "mass": 0.8,
		"turn": 2.25, "lean": 0.5, "drift_turn": 3.0, "drift_kept": 0.62, "pitch": 1.22,
	},
	"hatchback": {
		"title": "HATCHBACK  -  SMALL AND NIMBLE",
		"speed": 32.0, "accel": 35.0, "brake": 45.0, "frailty": 1.3, "mass": 0.7,
		"turn": 2.6, "lean": 1.2, "drift_turn": 3.4, "drift_kept": 0.5, "pitch": 1.12,
	},
	"sedan": {
		"title": "SEDAN  -  STEADY",
		"speed": 35.0, "accel": 28.0,
		"turn": 1.95, "lag": 0.04, "drift_turn": 2.5, "drift_kept": 0.55, "pitch": 0.93,
	},
	"taxi": {
		"title": "TAXI  -  QUICK OFF THE LINE",
		"speed": 33.0, "accel": 34.0, "brake": 38.0, "frailty": 0.8, "mass": 1.15,
		"turn": 1.95, "lag": 0.09, "loose": 0.35, "lean": 1.9, "drift_turn": 2.7, "drift_kept": 0.54, "pitch": 0.88,
	},
	"suv": {
		"title": "SUV  -  HEAVY AND TOUGH",
		"speed": 31.0, "accel": 25.0, "brake": 28.0, "reverse": 12.0, "frailty": 0.6, "mass": 1.5, "launch": 0.6,
		"turn": 1.7, "lag": 0.14, "loose": 0.75, "lean": 2.0, "drift_turn": 2.4, "drift_kept": 0.48, "pitch": 0.8,
	},
	"bus": {
		"title": "BUS  -  NOTHING STOPS IT",
		"speed": 24.0, "accel": 19.0, "brake": 10.0, "reverse": 8.0, "frailty": 0.25, "mass": 4.0, "launch": 0.3,
		"turn": 1.15, "lag": 0.35, "loose": 0.3, "lean": 1.1, "can_drift": false, "pitch": 0.58,
	},
}

var kind: String = CONVERTIBLE
var paint := Color.WHITE

var _car: CarController
var _damage: CarDamage
var _body: Node3D
var _wheels: Array[Node3D] = []
var _dents: Dents
var _half := Vector2.ONE
var _health: float = 0.0
var _wait: float = 0.0
var _hidden: Dictionary = {} ## The convertible's meshes -> their render layers


func setup(car: CarController, damage: CarDamage) -> void:
	_car = car
	_damage = damage


## Back to the convertible.
func reset() -> void:
	if _body != null:
		_body.free()
		_body = null
	_dents = null
	_wheels.clear()
	for mesh: MeshInstance3D in _hidden:
		mesh.layers = _hidden[mesh]
	_hidden.clear()
	_car.fit(BodyDamage.HALF)
	_drive_as(CONVERTIBLE)


## `made` comes from Traffic.copy_body(). `dents` is what save_dents() gave, for a car driven before.
func wear(new_kind: String, new_paint: Color, made: Dictionary, dents: Array = []) -> void:
	paint = new_paint
	# Hidden by layer, because the body damage code switches `visible` on and off.
	for mesh: MeshInstance3D in _car.model_root.find_children("*", "MeshInstance3D", true, false):
		_hidden[mesh] = mesh.layers
		mesh.layers = 0
	_body = made["body"]
	_wheels = made["wheels"]
	_half = Vector2(made["size"].x, made["size"].z) * 0.5
	var chassis: Node3D = _car.chassis_node
	chassis.add_child(_body)
	_body.position -= chassis.position
	_dents = Dents.new()
	for node: MeshInstance3D in _body.find_children("*", "MeshInstance3D", true, false):
		if not node in _wheels:
			_dents.add_mesh(node, _car.global_transform.affine_inverse() * node.global_transform)
	_dents.restore(dents)
	_health = _damage.health
	_wait = 0.0
	_car.fit(_half, made["size"].y)
	_drive_as(new_kind)


func title() -> String:
	return CARS[kind]["title"]


## Half its width and length.
func half_size() -> Vector2:
	return BodyDamage.HALF if is_convertible() else _half


func is_convertible() -> bool:
	return kind == CONVERTIBLE


## Bodywork for one tick. The convertible has BodyDamage for this instead.
func step(delta: float, bumped: bool, bump_speed: float, bump_from: Vector3) -> void:
	for wheel in _wheels:
		wheel.rotation = Vector3(_car.wheel_rot, _car.steer_angle if wheel.position.z > 0.0 else 0.0, 0.0)
	_wait -= delta
	if _damage.health > _health + 0.01:
		_dents.ease_out((CarDamage.MAX_HEALTH - _damage.health) / maxf(1.0, CarDamage.MAX_HEALTH - _health))
	_health = _damage.health
	if _wait > 0.0:
		return
	if bumped:
		_dent(bump_speed + 4.0, bump_from)
	elif _car.last_hit_strength > BodyDamage.MIN_HIT:
		_dent(_car.last_hit_strength, _car.last_hit_from)


func save_dents() -> Array:
	return _dents.save()


func dent_count() -> int:
	return _dents.count() if _dents != null else 0


func _dent(speed: float, from: Vector3) -> void:
	_wait = BodyDamage.COOLDOWN
	_dents.crash(from.rotated(Vector3.UP, -_car.yaw), _half, speed)


func _drive_as(new_kind: String) -> void:
	kind = new_kind
	var car: Dictionary = CARS[CONVERTIBLE].merged(CARS[kind], true)
	_car.max_speed = car["speed"]
	_car.engine_accel = car["accel"]
	_car.brake_decel = car["brake"]
	_car.reverse_speed = car["reverse"]
	_car.mass = car["mass"]
	_car.launch = car["launch"]
	_car.turn = car["turn"]
	_car.lag = car["lag"]
	_car.loose = car["loose"]
	_car.lean = car["lean"]
	_car.can_drift = car["can_drift"]
	_car.drift_turn = car["drift_turn"]
	_car.drift_kept = car["drift_kept"]
	_car.engine_pitch = car["pitch"]
	_damage.move_hood(_car.extra_length)
	_damage.frailty = car["frailty"]
