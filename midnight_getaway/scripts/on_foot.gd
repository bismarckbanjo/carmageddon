extends Node3D
class_name OnFoot

## The player's character: walks and runs before the theft, then climbs into the car.
## Uses the same skeleton and animation as the pedestrians.

signal climbing ## At the door: whoever is inside has to go.

const MODEL: String = "res://assets/pedestrians/ped_player.glb"
const WALK_SPEED: float = 3.4
const RUN_SPEED: float = 6.4
const ACCEL: float = 18.0
const TURN: float = 11.0
const DOOR_GAP: float = 0.45
const DOOR_TIME: float = 1.4 ## Longest walk to the door before climbing in regardless.
const CLIMB_TIME: float = 0.5
const CLIMB_HOP: float = 0.45
const ELBOW_ROOM: float = 0.65 ## Between the player and other pedestrians.

enum Phase { WALKING, TO_DOOR, CLIMBING, SEATED, LEAVING }

var phase: Phase = Phase.WALKING
var yaw: float = 0.0
var speed: float = 0.0

var _nav: PedNav
var _skeleton: Skeleton3D
var _animator: PedAnimator
var _hips := Vector3.ZERO
var _turn_rate: float = 0.0
var _time: float = 0.0
var _car_at := Transform3D.IDENTITY
var _door := Vector3.ZERO
var _seat := Vector3.ZERO
var _climb_from := Vector3.ZERO
var _climb_yaw: float = 0.0


func setup(nav: PedNav) -> void:
	_nav = nav
	var rig: PedRig = PedRig.build(load(MODEL) as PackedScene)
	_hips = rig.joints[PedRig.Bone.HIPS]
	_skeleton = rig.create_skeleton()
	add_child(_skeleton)
	_animator = PedAnimator.new(rig, _skeleton)


func place(pos: Vector3, new_yaw: float) -> void:
	phase = Phase.WALKING
	visible = true
	yaw = new_yaw
	speed = 0.0
	_turn_rate = 0.0
	global_transform = Transform3D(Basis(Vector3.UP, yaw), Vector3(pos.x, _nav.ground_height(pos), pos.z))
	reset_physics_interpolation()
	idle(0.0)


func idle(delta: float) -> void:
	if phase == Phase.WALKING:
		speed = 0.0
		_animator.locomote(delta, 0.0, 0.0, 0.0)


## `move` is the way to go in world space, length 0..1. `clear` moves a point out of any car.
func walk(delta: float, move: Vector3, running: bool, clear: Callable, people: Array[Vector3]) -> void:
	_go(delta, move, RUN_SPEED if running else WALK_SPEED)
	for person in people:
		var gap := Vector3(global_position.x - person.x, 0.0, global_position.z - person.z)
		var dist: float = gap.length()
		if dist > 0.001 and dist < ELBOW_ROOM:
			global_position += gap / dist * (ELBOW_ROOM - dist)
	_settle(delta, clear)


## Heads for the nearer door. `seat` is where the hips end up, in car space.
func get_in(car: Transform3D, radius: float, seat: Vector3) -> void:
	phase = Phase.TO_DOOR
	_time = 0.0
	_car_at = car
	_seat = seat
	var side: float = 1.0 if (car.affine_inverse() * global_position).x >= 0.0 else -1.0
	_door = car * Vector3(side * (radius + DOOR_GAP), 0.0, seat.z + 0.2)


## Returns true once in the seat.
func step_entry(delta: float, clear: Callable) -> bool:
	_time += delta
	if phase == Phase.TO_DOOR:
		var to := Vector3(_door.x - global_position.x, 0.0, _door.z - global_position.z)
		if to.length() > 0.25 and _time < DOOR_TIME:
			_go(delta, to.normalized(), WALK_SPEED * 1.3)
			_settle(delta, clear)
			return false
		phase = Phase.CLIMBING
		_time = 0.0
		_climb_from = global_position
		_climb_yaw = yaw
		_animator.begin_sit()
		climbing.emit()
	var part: float = clampf(_time / CLIMB_TIME, 0.0, 1.0)
	var ease: float = smoothstep(0.0, 1.0, part)
	var car_yaw: float = _car_at.basis.get_euler().y
	yaw = lerp_angle(_climb_yaw, car_yaw, ease)
	rotation = Vector3(0.0, yaw, 0.0)
	global_position = _climb_from.lerp(_car_at * (_seat - _hips), ease) + Vector3.UP * sin(PI * part) * CLIMB_HOP
	_animator.sit(delta, 0.0)
	return part >= 1.0


## Rides along inside `chassis`. Hidden when the car has a roof and dark windows.
func ride_in(chassis: Node3D, chassis_rest: Vector3, shown: bool) -> void:
	phase = Phase.SEATED
	visible = shown
	reparent(chassis)
	transform = Transform3D(Basis.IDENTITY, _seat - _hips - chassis_rest)
	reset_physics_interpolation()


## Out of the left door, or the right one if something is in the way. Call while still seated.
func get_out(home: Node3D, car: Transform3D, radius: float, clear: Callable) -> void:
	reparent(home)
	visible = true
	phase = Phase.LEAVING
	_time = 0.0
	speed = 0.0
	_turn_rate = 0.0
	yaw = car.basis.get_euler().y
	_climb_from = global_position
	var least: float = INF
	for side: float in [1.0, -1.0]:
		var spot: Vector3 = car * Vector3(side * (radius + DOOR_GAP + 0.1), 0.0, _seat.z)
		var free: Vector3 = _nav.push_out(clear.call(spot))
		var moved: float = free.distance_to(spot)
		if moved < least - 0.3:
			least = moved
			_door = free
	_door.y = _nav.ground_height(_door)
	_animator.begin_sit()


## Returns true once standing beside the car.
func step_exit(delta: float) -> bool:
	_time += delta
	var part: float = clampf(_time / CLIMB_TIME, 0.0, 1.0)
	global_position = _climb_from.lerp(_door, smoothstep(0.0, 1.0, part)) + Vector3.UP * sin(PI * part) * CLIMB_HOP
	rotation = Vector3(0.0, yaw, 0.0)
	_animator.stand_up(delta, part)
	if part >= 1.0:
		phase = Phase.WALKING
	return part >= 1.0


func drive(delta: float, steer: float) -> void:
	if phase == Phase.SEATED and visible:
		_animator.sit(delta, steer)


func _go(delta: float, move: Vector3, top_speed: float) -> void:
	var push: float = minf(1.0, move.length())
	var wanted: float = top_speed * push
	var turn: float = 0.0
	if push > 0.05:
		var error: float = angle_difference(yaw, atan2(move.x, move.z))
		turn = clampf(error * TURN, -TURN, TURN)
		# Slow for a sharp turn, so the feet never skate sideways.
		wanted *= lerpf(0.15, 1.0, smoothstep(-0.2, 0.8, cos(error)))
	_turn_rate = lerpf(_turn_rate, turn, 1.0 - exp(-20.0 * delta))
	yaw += _turn_rate * delta
	rotation = Vector3(0.0, yaw, 0.0)
	speed = move_toward(speed, wanted, ACCEL * delta)
	global_position += Vector3(sin(yaw), 0.0, cos(yaw)) * speed * delta
	_animator.locomote(delta, speed, _turn_rate, 0.0)


func _settle(delta: float, clear: Callable) -> void:
	var pos: Vector3 = _nav.push_out(clear.call(global_position))
	var limit: float = CityBuilder.ARENA_HALF - 0.6
	pos.x = clampf(pos.x, -limit, limit)
	pos.z = clampf(pos.z, -limit, limit)
	pos.y = move_toward(global_position.y, _nav.ground_height(pos), Pedestrian.STEP_SPEED * 1.6 * delta)
	global_position = pos
