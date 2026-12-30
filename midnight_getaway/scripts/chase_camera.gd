extends Camera3D
class_name ChaseCamera

## Follows the player, driving or on foot, and stays out of walls.

const MODES: Array[Dictionary] = [
	{"name": "CHASE", "dist": 11.5, "height": 5.2, "look": 5.5},
	{"name": "CLOSE", "dist": 7.8,  "height": 3.4, "look": 4.5},
	{"name": "LOW",   "dist": 9.8,  "height": 2.3, "look": 7.5},
]
const FOOT := { "dist": 5.4, "height": 2.7, "look": 3.0 }
const CLEARANCE: float = 0.6 ## Gap kept between the camera and walls

var look := LookControl.new()
var shake: float = 0.0
var foot_yaw: float = 0.0 ## Which way is forwards for someone on foot.

var _player: CarController
var _walker: OnFoot
var _obstacles: Array[AABB] = []
var _mode: int = 0
var _pos: Vector3 = Vector3.ZERO ## Before it is pulled in by walls
var _arm: float = 1.0 ## 1 = full distance from the car
var _base_fov: float = 58.0
var _look_offset: Vector3 = Vector3.ZERO ## Eases the view over from walking to driving
var _last_look: Vector3 = Vector3.ZERO
var _was_behind: bool = false
var _orbit_time: float = 0.0


func setup(player: CarController, walker: OnFoot, walls: Array[AABB]) -> void:
	_player = player
	_walker = walker
	_base_fov = fov
	for box in walls:
		_obstacles.append(box.grow(CLEARANCE))
	add_child(look)


## Behind the player on foot, facing `yaw`.
func reset(yaw: float) -> void:
	look.reset()
	foot_yaw = yaw
	_pos = _foot_spot()
	_look_offset = Vector3.ZERO
	fov = _base_fov
	shake = 0.0


## Changes the driving view and returns its name.
func next_mode() -> String:
	_mode = (_mode + 1) % MODES.size()
	return MODES[_mode]["name"]


func add_shake(amount: float, most: float = 1.0) -> void:
	shake = minf(most, shake + amount)


## Call when the player has just got in, so the view eases over.
func ease_to_car() -> void:
	_look_offset = _last_look - (_player.global_position + _player.nose() * float(MODES[_mode]["look"]) + Vector3(0.0, 1.1, 0.0))


func ease_to_foot(yaw: float) -> void:
	foot_yaw = yaw
	_look_offset = _last_look - _foot_look()


## Direction from one place to another as an angle on screen (0 = straight ahead).
func screen_angle(from: Vector3, to: Vector3) -> float:
	var way: Vector3 = to - from
	var view: Vector3 = -global_basis.z
	return Vector2(view.x, view.z).angle_to(Vector2(way.x, way.z))


## The way the player is going, wherever they are looking.
func heading(on_foot: bool) -> float:
	# In a car, the direction of travel more than the nose, so a drift is seen side-on.
	return foot_yaw if on_foot else _player.yaw - _player.slide * 0.7


## Behind the menu: swings to and fro on the street side of the parked car.
func show_menu(delta: float) -> void:
	_orbit_time += delta * 0.28
	var focus: Vector3 = CarTheft.PARKED_AT.lerp(CarTheft.START_AT, 0.4) + Vector3.UP
	var swing: float = sin(_orbit_time) * 0.9
	_pos = focus + Vector3(sin(swing) * 13.0, 2.6 + sin(_orbit_time * 1.4) * 0.8, cos(swing) * 13.0)
	_place(focus, _pos, delta)
	look_at(focus, Vector3.UP)


func follow(delta: float, on_foot: bool) -> void:
	look.step(delta)
	var cut: bool = look.behind != _was_behind # Looking behind is a cut, not a swing round.
	_was_behind = look.behind
	if cut:
		_look_offset = Vector3.ZERO
	if on_foot:
		_follow_walker(delta, cut)
	else:
		_follow_car(delta, cut)


func _follow_car(delta: float, cut: bool) -> void:
	var mode: Dictionary = MODES[_mode]
	var cam_yaw: float = heading(false) + look.yaw + (PI if look.behind else 0.0)
	var fwd := Vector3(sin(cam_yaw), 0.0, cos(cam_yaw))
	var zoom: float = minf(2.6, absf(_player.forward_speed) * 0.075)
	var back: float = float(mode["dist"]) + zoom + _player.extra_length * 2.4
	var target_pos: Vector3 = _player.global_position - fwd * back * cos(look.pitch) + Vector3.UP * _height(float(mode["height"]) + zoom * 0.25 + _player.extra_length * 0.7, back)
	_pos = target_pos if cut else _pos.lerp(target_pos, minf(1.0, delta * 6.5))
	var wanted: Vector3 = _pos

	if shake > 0.0:
		wanted.x += randf_range(-0.4, 0.4) * shake
		wanted.y += randf_range(-0.25, 0.25) * shake
		shake = maxf(0.0, shake - delta * 2.8)

	_place(_player.global_position + Vector3(0.0, 1.6, 0.0), wanted, delta)

	var target_fov: float = _base_fov + (12.0 if _player.boosting else 0.0)
	fov = lerpf(fov, target_fov, minf(1.0, delta * 5.0))

	var look_tgt: Vector3 = _player.global_position + fwd * float(mode["look"]) + Vector3(0.0, 1.1, 0.0)
	_look_offset *= exp(-4.0 * delta)
	_last_look = look_tgt + _look_offset
	look_at(_last_look, Vector3.UP)


## Camera height once the player's look up or down is added, kept off the road.
func _height(height: float, back: float) -> float:
	return maxf(0.6, height + back * sin(look.pitch))


## Puts the camera at `wanted`, sliding it in towards `anchor` when a wall is between them.
func _place(anchor: Vector3, wanted: Vector3, delta: float) -> void:
	var clear: float = _clear_fraction(anchor, wanted)
	# Ease back out slowly, but never spend a frame inside a wall on the way in.
	_arm = minf(clear, lerpf(_arm, 1.0, minf(1.0, delta * 2.5)))
	var pos: Vector3 = anchor.lerp(wanted, _arm)
	# Rise a little when close, to see over the car.
	pos.y += (1.0 - _arm) * 2.2
	# The close-camera lift must also stay below a canopy/lintel.
	pos = anchor.lerp(pos, _clear_fraction(anchor, pos))
	global_position = pos


func _clear_fraction(from: Vector3, to: Vector3) -> float:
	var length: float = from.distance_to(to)
	if length < 0.01:
		return 1.0
	var clear: float = 1.0
	for box in _obstacles:
		var hit: Variant = box.intersects_segment(from, to)
		if hit != null:
			clear = minf(clear, maxf(0.0, from.distance_to(hit) - 0.01) / length)
	# Perimeter walls
	var limit: float = CityBuilder.ARENA_HALF - CLEARANCE
	for axis: int in [Vector3.AXIS_X, Vector3.AXIS_Z]:
		if absf(to[axis]) > limit and absf(from[axis]) < limit:
			clear = minf(clear, (signf(to[axis]) * limit - from[axis]) / (to[axis] - from[axis]))
	return clear


## Which way the view on foot faces. Walking still goes by foot_yaw while looking behind.
func _foot_view() -> Vector3:
	var yaw: float = foot_yaw + (PI if look.behind else 0.0)
	return Vector3(sin(yaw), 0.0, cos(yaw))


func _foot_spot() -> Vector3:
	var back: float = FOOT["dist"]
	return _walker.global_position - _foot_view() * back * cos(look.pitch) + Vector3.UP * _height(FOOT["height"], back)


func _follow_walker(delta: float, cut: bool) -> void:
	foot_yaw += look.take_yaw()
	# Swings round behind the player, but not when they walk towards the camera.
	var behind: float = angle_difference(foot_yaw, _walker.yaw)
	var pull: float = minf(1.0, _walker.speed / OnFoot.WALK_SPEED) * (1.0 - smoothstep(2.0, 2.9, absf(behind)))
	if look.is_busy():
		pull = 0.0
	foot_yaw += behind * pull * minf(1.0, delta * 1.7)
	_pos = _foot_spot() if cut else _pos.lerp(_foot_spot(), minf(1.0, delta * 9.0))
	_place(_walker.global_position + Vector3.UP * 1.5, _pos, delta)
	fov = lerpf(fov, _base_fov, minf(1.0, delta * 5.0))
	_look_offset *= exp(-4.0 * delta)
	_last_look = _foot_look() + _look_offset
	look_at(_last_look, Vector3.UP)


func _foot_look() -> Vector3:
	return _walker.global_position + _foot_view() * float(FOOT["look"]) + Vector3.UP * 1.2
