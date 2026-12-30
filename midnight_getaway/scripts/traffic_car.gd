extends Node3D
class_name TrafficCar

## One civilian car or bus. It follows its lane until something hits it hard enough, then it
## slides to a stop as a wreck until Traffic takes it away.

enum State { DRIVING, SLIDING, WRECKED }

const LANE: float = 4.0 ## Lane centre, metres right of the centre line.
const STOP_LINE: float = 16.0 ## Distance from a junction's centre, short of the crosswalks.
const ACCEL: float = 4.0
const BRAKE: float = 11.0
const TURN_SPEED: float = 7.0
const COMFORT_BRAKE: float = 6.0
const FOLLOW_GAP: float = 2.2
const SWERVE: float = 1.8 ## How far drivers pull over for a car bearing down on them.
const SLIDE_FRICTION: float = 9.0
const SPIN_FRICTION: float = 2.6

var state: State = State.DRIVING
var kind: String = ""
var paint := Color.WHITE
var mass: float = 0.7 ## Player and patrol cars are 1.
var cruise: float = 11.0
var radius: float = 1.0
var offsets: Array[float] = [] ## Collision circles along the car's length.
var wall_half := Vector2(1.0, 2.4)
var wall_height: float = 1.6
var half_length: float = 2.4
var speed: float = 0.0
var yaw: float = 0.0
var velocity: Vector3 = Vector3.ZERO
var wreck_time: float = 0.0
var blocked_time: float = 0.0 ## Stopped behind something that isn't moving.
var wait_time: float = 0.0 ## Held at a junction.

## Where it is on the road grid: driving `from` -> `to`, then on to `next`.
var from := Vector2i.ZERO
var to := Vector2i.ZERO
var next := Vector2i.ZERO
var in_junction: bool = false
var cleared: bool = false ## Has right of way through the junction ahead.
var gap: float = INF ## Free road ahead of the bumper. Set by Traffic.
var swerve_wanted: bool = false

# For near misses.
var closest: float = INF
var touched: bool = false

var _along: float = 0.0 ## 0..1 through the current leg.
var _swerve: float = 0.0
var _hold: float = 0.0
var _turning_back: bool = false
var _turn_from := Vector3.ZERO
var _turn_yaw: float = 0.0
var _spin: float = 0.0
var _wheels: Array[Node3D] = []
var _roll: float = 0.0
var _lights: MeshInstance3D
var _lights_off: Material
var _body: Node3D
var _dents: Dents ## Made on the first crash.
var _lamp_mat: ShaderMaterial


func build(car_kind: String, model: Node3D, wheels: Array[Node3D], lights: MeshInstance3D, lights_off: Material, size: Vector3) -> void:
	kind = car_kind
	add_child(model)
	_body = model
	_wheels = wheels
	_lights = lights
	_lights_off = lights_off
	wall_half = Vector2(size.x, size.z) * 0.5
	wall_height = size.y
	half_length = size.z * 0.5
	radius = minf(size.x * 0.5, 1.7)
	var reach: float = half_length - radius
	var circles: int = maxi(2, ceili(reach / radius) + 1)
	for i in circles:
		offsets.append(lerpf(-reach, reach, float(i) / (circles - 1)))


func place(a: Vector2i, b: Vector2i, c: Vector2i, along: float) -> void:
	state = State.DRIVING
	from = a
	to = b
	next = c
	in_junction = false
	cleared = false
	_turning_back = false
	_along = along
	_swerve = 0.0
	_hold = 0.0
	_spin = 0.0
	blocked_time = 0.0
	wait_time = 0.0
	wreck_time = 0.0
	gap = INF
	closest = INF
	touched = false
	speed = cruise * 0.7
	if _dents != null:
		_dents.ease_out(0.0)
	_show_lights(true)
	_follow_path()
	reset_physics_interpolation()


func forward() -> Vector3:
	return Vector3(sin(yaw), 0.0, cos(yaw))


## Metres left before the stop line, on a straight.
func to_stop_line() -> float:
	return (1.0 - _along) * _leg_length()


func along() -> float:
	return _along


## Turns round in the road when the way ahead is shut.
func turn_back() -> void:
	_turning_back = true
	_along = 0.0
	blocked_time = 0.0
	_turn_from = global_position
	_turn_yaw = yaw


func can_turn_back() -> bool:
	return not in_junction and not cleared and not _turning_back and kind != "bus"


func is_turning_back() -> bool:
	return _turning_back


## A light bump just makes the driver stop for a moment.
func hold() -> void:
	speed = 0.0
	_hold = 0.8


func knock(new_velocity: Vector3, spin: float) -> void:
	state = State.SLIDING
	velocity = new_velocity
	_spin = spin
	wreck_time = 0.0
	cleared = false


## Dents the side facing `from` (world direction out of the car).
func dent(speed: float, from: Vector3) -> void:
	if _dents == null:
		_dents = Dents.new()
		for node: MeshInstance3D in _body.find_children("*", "MeshInstance3D", true, false):
			if node in _wheels:
				continue
			var made: Array[ShaderMaterial] = _dents.add_mesh(node, global_transform.affine_inverse() * node.global_transform)
			if node == _lights:
				_lamp_mat = made[0]
				_lights.material_override = null
	_dents.crash(from.rotated(Vector3.UP, -yaw), Vector2(radius, half_length), speed)


## Returns true when it has just left the junction it was crossing.
func step(delta: float) -> bool:
	match state:
		State.SLIDING:
			_slide(delta)
			return false
		State.WRECKED:
			wreck_time += delta
			velocity = Vector3.ZERO
			_show_lights(fmod(wreck_time, 1.0) < 0.5) # Hazards
			return false
	var wanted: float = cruise
	if in_junction and next - to != to - from:
		wanted = TURN_SPEED
	if _turning_back:
		wanted = 4.0
	else:
		wanted = minf(wanted, _speed_to_stop(gap - FOLLOW_GAP))
		if not in_junction and not cleared:
			wanted = minf(wanted, _speed_to_stop(to_stop_line() - half_length))
	_hold -= delta
	if _hold > 0.0:
		wanted = 0.0
	speed = move_toward(speed, wanted, (ACCEL if wanted > speed else BRAKE) * delta)
	blocked_time = blocked_time + delta if speed < 0.4 and gap < FOLLOW_GAP + 2.0 else 0.0
	_swerve = move_toward(_swerve, SWERVE if swerve_wanted and not in_junction else 0.0, 4.0 * delta)
	_along += speed * delta / _leg_length()
	var left_junction: bool = false
	if _along >= 1.0:
		if _turning_back:
			_finish_turn_back()
		elif in_junction:
			_along = 0.0
			in_junction = false
			from = to
			to = next
			cleared = false
			left_junction = true
		elif cleared:
			_along = 0.0
			in_junction = true
		else:
			_along = 1.0
	_follow_path()
	_roll += speed * delta / 0.3
	for wheel in _wheels:
		wheel.rotation.x = _roll
	return left_junction


func _speed_to_stop(distance: float) -> float:
	return sqrt(2.0 * COMFORT_BRAKE * maxf(0.0, distance)) if distance < 60.0 else INF


func _slide(delta: float) -> void:
	velocity = velocity.move_toward(Vector3.ZERO, SLIDE_FRICTION * delta)
	_spin *= exp(-SPIN_FRICTION * delta)
	yaw += _spin * delta
	global_position += velocity * delta
	rotation.y = yaw
	if velocity.length() < 0.3 and absf(_spin) < 0.3:
		state = State.WRECKED
		velocity = Vector3.ZERO


static func junction(node: Vector2i) -> Vector3:
	return Vector3(CityBuilder.ROAD_CENTERS[node.x], 0.0, CityBuilder.ROAD_CENTERS[node.y])


static func heading(a: Vector2i, b: Vector2i) -> Vector3:
	var step_to: Vector2i = b - a
	return Vector3(signi(step_to.x), 0.0, signi(step_to.y))


## Right-hand side of a direction of travel.
static func right_of(dir: Vector3) -> Vector3:
	return Vector3(-dir.z, 0.0, dir.x)


func _straight_start(a: Vector2i, b: Vector2i) -> Vector3:
	var dir: Vector3 = heading(a, b)
	return junction(a) + dir * STOP_LINE + right_of(dir) * LANE


func _straight_end(a: Vector2i, b: Vector2i) -> Vector3:
	var dir: Vector3 = heading(a, b)
	return junction(b) - dir * STOP_LINE + right_of(dir) * LANE


func _leg_length() -> float:
	if _turning_back:
		return PI * LANE
	if not in_junction:
		return maxf(1.0, _straight_start(from, to).distance_to(_straight_end(from, to)))
	return maxf(1.0, _curve(_along)[1].length())


## [point, derivative] on the path through the junction.
func _curve(t: float) -> Array[Vector3]:
	var a: Vector3 = _straight_end(from, to)
	var c: Vector3 = _straight_start(to, next)
	var b: Vector3 = (a + c) * 0.5
	if next - to != to - from:
		b = junction(to) + (right_of(heading(from, to)) + right_of(heading(to, next))) * LANE
	return [a.lerp(b, t).lerp(b.lerp(c, t), t), ((b - a) * (1.0 - t) + (c - b) * t) * 2.0]


func _follow_path() -> void:
	var point: Vector3
	var dir: Vector3
	if _turning_back:
		var ahead := Vector3(sin(_turn_yaw), 0.0, cos(_turn_yaw))
		var angle: float = _along * PI
		point = _turn_from - right_of(ahead) * LANE * (1.0 - cos(angle)) + ahead * 2.5 * sin(angle)
		yaw = _turn_yaw + angle
		dir = Vector3(sin(yaw), 0.0, cos(yaw))
	elif in_junction:
		var bend: Array[Vector3] = _curve(_along)
		point = bend[0]
		dir = bend[1].normalized()
	else:
		point = _straight_start(from, to).lerp(_straight_end(from, to), _along)
		dir = heading(from, to)
	velocity = dir * speed
	global_position = point + right_of(dir) * _swerve
	yaw = atan2(dir.x, dir.z)
	rotation.y = yaw


func _finish_turn_back() -> void:
	_turning_back = false
	var back: Vector2i = from
	from = to
	to = back
	next = back
	cleared = false
	var start: Vector3 = _straight_start(from, to)
	_along = clampf((global_position - start).dot(heading(from, to)) / _leg_length(), 0.0, 1.0)


func _show_lights(on: bool) -> void:
	if _lamp_mat != null:
		_lamp_mat.set_shader_parameter("vertex_glow", 1.0 if on else 0.1)
	elif _lights != null:
		_lights.material_override = null if on else _lights_off
