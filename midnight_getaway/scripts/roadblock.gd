extends Node3D
class_name Roadblock

## Two patrol cars parked across a road with barricades between them. The cars are solid;
## the barricades can be smashed through at the cost of some speed.

const CAR_OFFSET: float = 10.0
const CAR_BOX := Vector3(5.2, 1.6, 2.1) ## Length across the road, height, width along it.
const BARRICADE := Vector3(3.2, 1.0, 0.3)
const BARRICADE_OFFSETS: Array[float] = [-5.4, -1.8, 1.8, 5.4]
const SMASH_SPEED_KEPT: float = 0.7

var active: bool = false
var age: float = 0.0

var _cars: Array = []
var _barricades: Array[RigidBody3D] = []
var _standing: Array[bool] = []
var _colliders: Array[AABB] = []
var _boxes: Array[AABB] = []
var _smashed_by: Array[CarController] = []

static var _stripe_mats: Array[StandardMaterial3D] = []


func setup(cars: Array, colliders: Array[AABB]) -> void:
	_cars = cars
	_colliders = colliders
	for _i in BARRICADE_OFFSETS.size():
		var barricade: RigidBody3D = _make_barricade()
		add_child(barricade)
		_barricades.append(barricade)
		_standing.append(false)
	visible = false
	_freeze_barricades()


## `along_x`: the blocked road runs along X.
func deploy(pos: Vector3, along_x: bool) -> void:
	active = true
	age = 0.0
	visible = true
	_smashed_by.clear()
	global_position = pos
	rotation.y = PI * 0.5 if along_x else 0.0
	for i in _barricades.size():
		_barricades[i].transform = Transform3D(Basis.IDENTITY, Vector3(BARRICADE_OFFSETS[i], BARRICADE.y * 0.5, 0.0))
		_barricades[i].reset_physics_interpolation()
		_barricades[i].collision_layer = 1
		_barricades[i].collision_mask = 1
		_standing[i] = true
	for i in 2:
		var side: float = -1.0 if i == 0 else 1.0
		var car: PatrolAI = _cars[i]
		car.reset_pose(to_global(Vector3(side * CAR_OFFSET, 0.0, 0.0)), rotation.y - side * PI * 0.5)
		car.visible = true
		var size: Vector3 = Vector3(CAR_BOX.z, CAR_BOX.y, CAR_BOX.x) if along_x else CAR_BOX
		var box := AABB(car.global_position - Vector3(size.x * 0.5, 0.0, size.z * 0.5), size)
		_boxes.append(box)
		_colliders.append(box)


func clear() -> void:
	if not active:
		return
	active = false
	visible = false
	for box in _boxes:
		_colliders.erase(box)
	_boxes.clear()
	for car: PatrolAI in _cars:
		car.visible = false
	_freeze_barricades()


## Knocks over any barricade the car is touching. True the first time this car does so.
func hit_by(car: CarController) -> bool:
	# The part of the car closest to the barricades.
	var local := Vector3.INF
	for along in car.wall_circles:
		var spot: Vector3 = to_local(car.global_position + car.nose() * along)
		if absf(spot.z) < absf(local.z):
			local = spot
	if absf(local.z) > car.collision_radius + 0.6:
		return false
	var hit: bool = false
	for i in _barricades.size():
		if not _standing[i] or absf(local.x - BARRICADE_OFFSETS[i]) > BARRICADE.x * 0.5 + 0.9:
			continue
		_standing[i] = false
		hit = true
		var body: RigidBody3D = _barricades[i]
		body.freeze = false
		var push: Vector3 = car.velocity * randf_range(0.8, 1.15)
		body.linear_velocity = push + Vector3(randf_range(-2.0, 2.0), 2.5 + push.length() * 0.14, randf_range(-2.0, 2.0))
		body.angular_velocity = Vector3(randf_range(-7.0, 7.0), randf_range(-5.0, 5.0), randf_range(-7.0, 7.0))
	if not hit or _smashed_by.has(car):
		return false
	_smashed_by.append(car)
	return true


func update_lights(delta: float) -> void:
	if active:
		for car: PatrolAI in _cars:
			car.update_lightbar(delta, 30.0)


func _freeze_barricades() -> void:
	for body in _barricades:
		body.freeze = true
		body.linear_velocity = Vector3.ZERO
		body.angular_velocity = Vector3.ZERO
		body.collision_layer = 0
		body.collision_mask = 0


func _make_barricade() -> RigidBody3D:
	if _stripe_mats.is_empty():
		for color: Color in [Color(0.95, 0.42, 0.06), Color(0.92, 0.92, 0.9)]:
			var mat := StandardMaterial3D.new()
			mat.albedo_color = color
			mat.emission_enabled = true
			mat.emission = color
			mat.emission_energy_multiplier = 0.45
			_stripe_mats.append(mat)
	var body := RigidBody3D.new()
	body.mass = 12.0
	body.freeze_mode = RigidBody3D.FREEZE_MODE_KINEMATIC
	var shape := CollisionShape3D.new()
	var box := BoxShape3D.new()
	box.size = BARRICADE
	shape.shape = box
	body.add_child(shape)
	# Striped board on two legs.
	const STRIPES: int = 8
	for i in STRIPES:
		var width: float = BARRICADE.x / STRIPES
		_add_box(body, Vector3(width, 0.36, 0.08), Vector3((i + 0.5) * width - BARRICADE.x * 0.5, 0.3, 0.0), _stripe_mats[i % 2])
	for side: float in [-1.0, 1.0]:
		_add_box(body, Vector3(0.1, BARRICADE.y, 0.3), Vector3(side * 1.3, 0.0, 0.0), _stripe_mats[1])
	return body


func _add_box(parent: Node3D, size: Vector3, pos: Vector3, mat: Material) -> void:
	var mesh := BoxMesh.new()
	mesh.size = size
	mesh.material = mat
	var instance := MeshInstance3D.new()
	instance.mesh = mesh
	instance.position = pos
	parent.add_child(instance)
