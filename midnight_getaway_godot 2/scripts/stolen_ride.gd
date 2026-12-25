extends Node3D
class_name StolenRide

## Makes the player's car look and drive like whatever was stolen. The convertible is the
## player's own model; anything else is a traffic car's body worn over it.

const CONVERTIBLE: String = "convertible"
## Top speed (m/s), engine push, and how much each crash hurts.
const CARS: Dictionary = {
	"convertible": { "speed": 36.0, "accel": 30.0, "frailty": 1.0 },
	"sports": { "speed": 39.0, "accel": 34.0, "frailty": 1.2 },
	"sedan": { "speed": 34.0, "accel": 28.0, "frailty": 1.0 },
	"taxi": { "speed": 34.0, "accel": 28.0, "frailty": 1.0 },
	"hatchback": { "speed": 33.0, "accel": 32.0, "frailty": 1.1 },
	"suv": { "speed": 33.0, "accel": 26.0, "frailty": 0.7 },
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
	_drive_as(new_kind)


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
	var car: Dictionary = CARS[kind]
	_car.max_speed = car["speed"]
	_car.engine_accel = car["accel"]
	_damage.frailty = car["frailty"]
