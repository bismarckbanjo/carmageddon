extends Node3D
class_name CarTheft

## The player on foot: walking up to a car, stealing it, getting out again, and the cars left
## standing around the city. While on foot the empty car node goes along with the player.

signal drove_off(first: bool) ## Behind the wheel. `first`: nothing had been stolen before.

const PARKED_AT := Vector3(-2.0, 0.0, -41.4) ## The convertible, by the curb
const PARKED_YAW: float = -PI * 0.5
const START_AT := Vector3(10.5, 0.0, -44.6) ## On the sidewalk behind it
const STEAL_REACH: float = 3.2 ## A driver stops about 2.5 m short of you
const MAX_LEFT_CARS: int = 4
const PARKED_CIRCLES: Array[float] = [-1.6, 0.0, 1.6]
const PARKED_RADIUS: float = 1.05
const CONVERTIBLE_SEAT := Vector3(0.41, 0.66, -0.1) ## The driver's hips
const CAR_SEAT := Vector3(0.38, 0.6, 0.0)
const BUS_SEAT := Vector3(0.6, 1.1, 0.0) ## The bus driver sits this far up, right behind the front.
const BUS_NOSE: float = 1.6

var on_foot: bool = true
var walker: OnFoot
var ride: StolenRide
var left_cars: Array[Dictionary] = [] ## Standing where the player left them, the convertible first
var target: Variant = null ## What the player is getting into: a TrafficCar, one of left_cars or null
var getting_in: bool = false
var crime: bool = false ## Something has been stolen, so the clock is running
var car_known: bool = false ## The police have chased the player in this car

var _player: CarController
var _damage: CarDamage
var _body_damage: BodyDamage
var _traffic: Traffic
var _police: PoliceManager
var _peds: PedestrianManager


func setup(player: CarController, damage: CarDamage, body_damage: BodyDamage, traffic: Traffic, police: PoliceManager, peds: PedestrianManager) -> void:
	_player = player
	_damage = damage
	_body_damage = body_damage
	_traffic = traffic
	_police = police
	_peds = peds
	ride = StolenRide.new()
	add_child(ride)
	ride.setup(player, damage)
	walker = OnFoot.new()
	add_child(walker)
	walker.setup(peds.nav)
	walker.climbing.connect(_on_climbing)


## Start of a run: no car, and nobody after you.
func reset() -> void:
	getting_in = false
	target = null
	crime = false
	while not left_cars.is_empty():
		_remove_left_car(left_cars[0])
	if walker.get_parent() != self:
		walker.reparent(self)
	ride.reset()
	_damage.top_level = false
	_damage.transform = Transform3D.IDENTITY
	_damage.reset()
	_body_damage.reset()
	_player.reset_pose(PARKED_AT, PARKED_YAW)
	_leave_car()
	walker.place(START_AT, PARKED_YAW)
	_walk_player()


func where() -> Vector3:
	return walker.global_position if on_foot else _player.global_position


## One tick on foot. `view_yaw` is the way the camera faces.
func step(delta: float, view_yaw: float, running: bool, interact: bool) -> void:
	if walker.phase == OnFoot.Phase.LEAVING:
		walker.step_exit(delta)
	elif getting_in:
		if target is TrafficCar:
			target.hold()
		if walker.step_entry(delta, _clear_of_cars):
			_drive_off()
	else:
		var side: float = Input.get_action_strength("steer_right") - Input.get_action_strength("steer_left")
		var ahead: float = maxf(Input.get_action_strength("move_forward"), Input.get_action_strength("walk_forward")) \
				- maxf(Input.get_action_strength("move_back"), Input.get_action_strength("walk_back"))
		var fwd := Vector3(sin(view_yaw), 0.0, cos(view_yaw))
		var move: Vector3 = (fwd * ahead + TrafficCar.right_of(fwd) * side).limit_length(1.0)
		walker.walk(delta, move, running, _clear_of_cars, _peds.positions())
		_find_target()
		if target != null and interact:
			get_in()
	if on_foot:
		_walk_player()


func get_in() -> void:
	getting_in = true
	if target is TrafficCar:
		walker.get_in(_car_transform(target.global_position, target.yaw), target.radius, _seat_in(target.kind, target.half_length))
	else:
		walker.get_in(target["at"], target["radius"], _seat_in(target["kind"], target["half"].y))


## Where the driver of a `kind` sits. `half_length` is only needed for a bus.
func _seat_in(kind: String, half_length: float) -> Vector3:
	if kind == "bus":
		return BUS_SEAT + Vector3(0.0, 0.0, half_length - BUS_NOSE)
	return CONVERTIBLE_SEAT if kind == StolenRide.CONVERTIBLE else CAR_SEAT


## Returns the way the car faces.
func get_out() -> float:
	var at: Transform3D = _car_transform(_player.global_position, _player.yaw)
	var width: float = _player.hit_radius
	walker.reparent(self) # So it isn't copied along with the car.
	_leave_car()
	walker.get_out(self, at, width, _clear_of_cars)
	_walk_player()
	return at.basis.get_euler().y


## Behind the wheel of `target`, whichever car that is.
func _drive_off() -> void:
	on_foot = false
	getting_in = false
	ride.reset()
	_damage.top_level = false
	_damage.transform = Transform3D.IDENTITY
	car_known = false
	if target is TrafficCar:
		var car: TrafficCar = target
		_player.reset_pose(car.global_position, car.yaw)
		_damage.restore(CarDamage.MAX_HEALTH)
		_body_damage.restore({})
		ride.wear(car.kind, car.paint, _traffic.copy_body(car.kind, car.paint))
		_traffic.replace(car)
	else:
		var left: Dictionary = target
		car_known = left["known"]
		_player.reset_pose(left["at"].origin, left["at"].basis.get_euler().y)
		_damage.restore(left["health"])
		if left["kind"] == StolenRide.CONVERTIBLE:
			_body_damage.restore(left["state"])
		else:
			_body_damage.restore({})
			ride.wear(left["kind"], left["paint"], _traffic.copy_body(left["kind"], left["paint"]), left["state"]["dents"])
		_remove_left_car(left)
	target = null
	_player.model_root.visible = true
	_player.reset_physics_interpolation()
	_peds.player_car = _player
	_peds.walker = null
	_traffic.walker = null
	_police.on_foot = false
	walker.ride_in(_player.chassis_node, _player.chassis_node.position, ride.is_convertible())
	var first: bool = not crime
	crime = true
	drove_off.emit(first)


## The driver is out before the player is in, on whichever side is free.
func _on_climbing() -> void:
	if not target is TrafficCar:
		return
	var car: TrafficCar = target
	var left: Vector3 = -TrafficCar.right_of(car.forward())
	if (walker.global_position - car.global_position).dot(left) > 0.0:
		left = -left
	var door: Vector3 = car.forward() * (car.half_length - BUS_NOSE if car.kind == "bus" else 0.0)
	_peds.eject_driver(car.global_position + door + left * (car.radius + 0.9), left)
	_traffic.honk(car)


## The empty car node goes along with the player, so the police and traffic know where they are.
func _walk_player() -> void:
	_player.global_position = Vector3(walker.global_position.x, 0.0, walker.global_position.z)
	_player.yaw = walker.yaw
	_player.forward_speed = 0.0
	_player.velocity = Vector3(sin(walker.yaw), 0.0, cos(walker.yaw)) * walker.speed
	_player.last_hit_strength = 0.0


## Whichever car is in reach. A driver with someone at the door stays put.
func _find_target() -> void:
	target = null
	var best: float = STEAL_REACH
	for car in left_cars:
		var local: Vector3 = car["at"].affine_inverse() * walker.global_position
		var gap: float = Vector2(maxf(0.0, absf(local.x) - car["half"].x), maxf(0.0, absf(local.z) - car["half"].y)).length()
		if car["kind"] == "bus" and local.z < car["half"].y * 0.4:
			continue # The door is at the front.
		if gap < best:
			best = gap
			target = car
	var driven: TrafficCar = _traffic.car_to_steal(walker.global_position, best)
	if driven != null:
		target = driven
		driven.hold()


func _car_transform(pos: Vector3, yaw: float) -> Transform3D:
	return Transform3D(Basis(Vector3.UP, yaw), Vector3(pos.x, 0.0, pos.z))


## Leaves a copy of the player's car standing where it is, and hides the real one.
func _leave_car() -> void:
	on_foot = true
	target = null
	var at: Transform3D = _car_transform(_player.global_position, _player.yaw)
	var copy: Node3D = _copy_car()
	add_child(copy)
	copy.global_transform = at * _player.model_root.transform
	var boxes: Array[AABB] = []
	var circles: Array[float] = PARKED_CIRCLES
	if _player.extra_length > 0.0:
		circles = _player.hit_circles.duplicate()
	for along in circles:
		var half: Vector3 = Vector3(0.9, 0.0, 0.9) * _player.hit_radius
		boxes.append(AABB(at * Vector3(0.0, 0.0, along) - half, half * 2.0 + Vector3.UP * 1.5))
	_player.colliders.append_array(boxes)
	left_cars.append({
		"node": copy, "at": at, "boxes": boxes, "kind": ride.kind, "paint": ride.paint, "health": _damage.health,
		"state": _body_damage.save_state() if ride.is_convertible() else { "dents": ride.save_dents() },
		"known": crime and (car_known or not _police.calm), "driven": crime,
		"circles": circles, "radius": _player.hit_radius, "half": ride.half_size(),
	})
	# Tow the oldest one away once there are too many, but not from under the player's nose.
	if left_cars.size() > MAX_LEFT_CARS:
		for car in left_cars:
			if car["at"].origin.distance_to(at.origin) > 40.0:
				_remove_left_car(car)
				break
	_tell_traffic()
	_damage.top_level = true # Any smoke stays with the car.
	_damage.global_transform = at
	_player.model_root.visible = false
	_player.reset_pose(at.origin, _player.yaw)
	_peds.player_car = null
	_peds.walker = walker
	_traffic.walker = walker
	_police.on_foot = true


func _remove_left_car(car: Dictionary) -> void:
	car["node"].queue_free()
	for box: AABB in car["boxes"]:
		_player.colliders.erase(box)
	for i in left_cars.size():
		if left_cars[i]["node"] == car["node"]:
			left_cars.remove_at(i)
			break
	_tell_traffic()


func _tell_traffic() -> void:
	_traffic.parked.clear()
	for car in left_cars:
		if car["kind"] != "bus":
			_traffic.parked.append(car["at"].origin)
			continue
		for along: float in car["circles"]:
			_traffic.parked.append(car["at"] * Vector3(0.0, 0.0, along))


## The car as it looks now, damage and all, with the lights off.
func _copy_car() -> Node3D:
	var copy: Node3D = _player.model_root.duplicate(0)
	copy.visible = true
	for node: Node in copy.find_children("*", "", true, false):
		if node is Light3D or node is CPUParticles3D or node is MeshInstance3D and node.layers == 0:
			node.free()
			continue
		if not node is MeshInstance3D:
			continue
		if node.name in ["Headlight_L", "Headlight_R", "Taillight_L", "Taillight_R"]:
			node.visible = false
		for i in node.mesh.get_surface_count():
			var mat := node.get_surface_override_material(i) as ShaderMaterial
			if mat == null:
				continue
			mat = mat.duplicate() # The dents are in the material.
			mat.set_shader_parameter("emission_energy", 0.0)
			if mat.get_shader_parameter("vertex_glow") == 1.0:
				mat.set_shader_parameter("vertex_glow", 0.1)
			node.set_surface_override_material(i, mat)
	return copy


func _clear_of_cars(pos: Vector3) -> Vector3:
	pos = _traffic.push_out(pos, PedNav.BODY_RADIUS)
	for car in left_cars:
		pos = _clear_of(pos, car["at"], car["circles"], car["radius"])
	for unit in _police.units:
		pos = _clear_of(pos, _car_transform(unit.global_position, unit.yaw))
	return pos


func _clear_of(pos: Vector3, car: Transform3D, circles: Array[float] = PARKED_CIRCLES, radius: float = PARKED_RADIUS) -> Vector3:
	for along in circles:
		var out: Vector3 = pos - car * Vector3(0.0, 0.0, along)
		out.y = 0.0
		var dist: float = out.length()
		var room: float = radius + PedNav.BODY_RADIUS
		if dist > 0.001 and dist < room:
			pos += out / dist * (room - dist)
	return pos
