extends Node3D
class_name Pedestrian

## Destructible arcade pedestrian (Carmageddon-style).
## Strolls along sidewalks and crosswalks (see PedNav), flees from approaching cars,
## tumbles on light bumps, and shatters into 6 independent RigidBody3D
## body parts (head, torso, arms, legs) on high-speed impact.
## The skeleton comes from PedRig and all body motion from PedAnimator.

enum State { STROLLING, FLEEING, TUMBLING, SHATTERED }

const SHATTER_SPEED_THRESHOLD: float = 13.0
const FLEE_SPEED: float = 5.4
const FLEE_START_DIST: float = 14.5
const FLEE_STOP_DIST: float = 18.0 ## Wider than the start distance so peds don't dither.
const LOOK_DIST: float = 24.0
const CROSS_CHANCE: float = 0.45 ## At each corner: cross the road rather than round the block.
const STEP_SPEED: float = 1.6 ## Vertical speed on and off the curb.

var state: State = State.STROLLING
var walk_dir: Vector3 = Vector3.FORWARD
var walk_speed: float = 2.1
var move_speed: float = 0.0
var turn_rate: float = 0.0
var crowd_push: Vector3 = Vector3.ZERO ## Set by the manager to keep peds apart.
var tumble_vel: Vector3 = Vector3.ZERO
var tumble_spin: Vector3 = Vector3.ZERO
var life_timer: float = 0.0
var grounded: bool = false
var limpness: float = 0.0
var skeleton: Skeleton3D = null
var animator: PedAnimator = null
var _rig: PedRig = null
var _manager: Node = null
var _nav: PedNav = null
var _from: int = 0
var _to: int = 0
var _inset: float = 0.7
var _leg_time: float = 0.0
var _wall_side: float = 0.0

func setup(rig: PedRig, nav: PedNav, spot: Dictionary, manager: Node) -> void:
	_manager = manager
	_nav = nav
	_from = spot["from"]
	_to = spot["to"]
	_inset = spot["inset"]
	var start: Vector3 = nav.corner_point(_from, _inset)
	var goal: Vector3 = nav.corner_point(_to, _inset)
	global_position = nav.push_out(start.lerp(goal, spot["along"]))
	global_position.y = nav.ground_height(global_position)
	walk_speed = randf_range(1.6, 2.6)
	move_speed = walk_speed
	walk_dir = (goal - start).normalized()
	rotation = Vector3(0.0, atan2(walk_dir.x, walk_dir.z), 0.0)

	if rig != null:
		_rig = rig
		skeleton = rig.create_skeleton()
		add_child(skeleton)
		animator = PedAnimator.new(rig, skeleton)

func update_pedestrian(delta: float, car_positions: Array[Vector3], arena_half: float) -> void:
	match state:
		State.STROLLING, State.FLEEING:
			_update_ai(delta, car_positions, arena_half)
		State.TUMBLING:
			_update_tumble(delta)
		State.SHATTERED:
			pass

func _update_ai(delta: float, car_positions: Array[Vector3], arena_half: float) -> void:
	var nearest_dist: float = 999.0
	var nearest_car: Vector3 = Vector3.ZERO
	for cp in car_positions:
		var d: float = Vector2(global_position.x - cp.x, global_position.z - cp.z).length()
		if d < nearest_dist:
			nearest_dist = d
			nearest_car = cp

	var flee_dist: float = FLEE_STOP_DIST if state == State.FLEEING else FLEE_START_DIST
	var target_speed: float = walk_speed
	if nearest_dist < flee_dist:
		state = State.FLEEING
		var away := Vector3(global_position.x - nearest_car.x, 0.0, global_position.z - nearest_car.z)
		if away.length_squared() > 0.001:
			walk_dir = away.normalized()
		target_speed = FLEE_SPEED
	else:
		if state == State.FLEEING:
			# Panic over: head back to the nearest sidewalk.
			state = State.STROLLING
			_to = _nav.nearest_node(global_position, _inset)
			_from = _to
			_leg_time = 0.0
		_follow_sidewalk(delta)

	var limit: float = arena_half - 6.0
	_steer_off_edge(limit)
	if crowd_push != Vector3.ZERO:
		walk_dir = (walk_dir + crowd_push * 0.9).normalized()
	var detour: Array = _nav.steer_around(global_position, walk_dir, 0.5 + move_speed * 0.35, _wall_side)
	walk_dir = detour[0]
	_wall_side = detour[1]

	# Turn the body with a smoothed yaw rate, slow down through sharp turns, and always
	# travel the way the body faces so the feet never skate sideways.
	var fleeing: bool = state == State.FLEEING
	var yaw_error: float = angle_difference(rotation.y, atan2(walk_dir.x, walk_dir.z))
	var max_turn: float = 9.0 if fleeing else 2.6
	var wanted_turn: float = clampf(yaw_error * (9.0 if fleeing else 3.5), -max_turn, max_turn)
	turn_rate = lerpf(turn_rate, wanted_turn, 1.0 - exp(-(18.0 if fleeing else 8.0) * delta))
	rotation.y += turn_rate * delta

	target_speed *= lerpf(0.12, 1.0, smoothstep(-0.2, 0.8, cos(yaw_error)))
	move_speed = move_toward(move_speed, target_speed, (14.0 if fleeing else 4.0) * delta)
	global_position += Vector3(sin(rotation.y), 0.0, cos(rotation.y)) * move_speed * delta

	# Keep out of walls and inside the arena perimeter
	global_position = _nav.push_out(global_position)
	global_position.x = clampf(global_position.x, -limit, limit)
	global_position.z = clampf(global_position.z, -limit, limit)
	global_position.y = move_toward(global_position.y, _nav.ground_height(global_position), STEP_SPEED * delta)

	if animator != null:
		animator.locomote(delta, move_speed, turn_rate, _look_yaw(nearest_car, nearest_dist))

func _follow_sidewalk(delta: float) -> void:
	_leg_time += delta
	var goal: Vector3 = _nav.corner_point(_to, _inset)
	var to_goal := Vector3(goal.x - global_position.x, 0.0, goal.z - global_position.z)
	if to_goal.length() < 1.2 or _leg_time > 45.0:
		var next: int = _nav.next_node(_from, _to, CROSS_CHANCE)
		_from = _to
		_to = next
		_leg_time = 0.0
		goal = _nav.corner_point(_to, _inset)
		to_goal = Vector3(goal.x - global_position.x, 0.0, goal.z - global_position.z)
	walk_dir = to_goal.normalized()

func is_walking() -> bool:
	return state == State.STROLLING or state == State.FLEEING

## At the arena edge, strollers turn back inside and fleeing peds run along the edge.
## Only an outward heading is changed, so the turn can finish while still at the edge.
func _steer_off_edge(limit: float) -> void:
	for axis: int in [Vector3.AXIS_X, Vector3.AXIS_Z]:
		var pos: float = global_position[axis]
		if absf(pos) < limit - 0.01 or walk_dir[axis] * pos <= 0.0:
			continue
		if state == State.STROLLING:
			walk_dir[axis] = -walk_dir[axis]
			continue
		walk_dir[axis] = 0.0
		var other: int = Vector3.AXIS_Z if axis == Vector3.AXIS_X else Vector3.AXIS_X
		if absf(walk_dir[other]) < 0.1:
			# Cornered head-on: commit to the way the body already leans.
			var facing := Vector3(sin(rotation.y), 0.0, cos(rotation.y))
			walk_dir[other] = 1.0 if facing[other] >= 0.0 else -1.0
		walk_dir = walk_dir.normalized()

## Yaw (relative to the body) needed to watch a nearby car, or 0 to look ahead.
func _look_yaw(car: Vector3, dist: float) -> float:
	if dist > LOOK_DIST:
		return 0.0
	var yaw: float = angle_difference(rotation.y, atan2(car.x - global_position.x, car.z - global_position.z))
	# A car directly behind is out of view: fade back to facing forwards.
	return yaw * (1.0 - smoothstep(2.0, 2.8, absf(yaw)))

## Once tumbling, this node's origin is the pelvis (see _begin_tumble), so the body
## spins about its middle instead of its feet.
func _update_tumble(delta: float) -> void:
	life_timer += delta
	tumble_vel.y -= 24.0 * delta
	global_position += tumble_vel * delta
	var spin: float = tumble_spin.length()
	if spin > 0.001:
		basis = (Basis(tumble_spin / spin, spin * delta) * basis).orthonormalized()

	# Clearance shrinks as the body goes from upright to lying flat.
	var upright: float = absf(basis.y.y)
	var clearance: float = 0.14 + 0.72 * upright + _nav.ground_height(global_position)
	# Bounce off walls instead of sailing through them.
	var clear_pos: Vector3 = _nav.push_out(global_position, 0.3)
	if clear_pos.x != global_position.x:
		tumble_vel.x = absf(tumble_vel.x) * 0.4 * signf(clear_pos.x - global_position.x)
	if clear_pos.z != global_position.z:
		tumble_vel.z = absf(tumble_vel.z) * 0.4 * signf(clear_pos.z - global_position.z)
	global_position = clear_pos
	if global_position.y < clearance:
		global_position.y = clearance if tumble_vel.y < -3.0 else lerpf(global_position.y, clearance, 1.0 - exp(-20.0 * delta))
		if tumble_vel.y < -3.0:
			tumble_vel.y = -tumble_vel.y * 0.42
			tumble_vel.x *= 0.72
			tumble_vel.z *= 0.72
			tumble_spin *= 0.6
		else:
			# Too slow to bounce: slide to a stop while toppling onto front or back.
			tumble_vel.y = 0.0
			grounded = true
	if grounded:
		var drag: float = exp(-5.0 * delta)
		tumble_vel.x *= drag
		tumble_vel.z *= drag
		tumble_spin *= exp(-9.0 * delta)
		var flat: Vector3 = Vector3(basis.y.x, 0.0, basis.y.z)
		if flat.length_squared() < 0.0001:
			flat = Vector3(basis.z.x, 0.0, basis.z.z)
		var up: Vector3 = flat.normalized()
		var front := Vector3.UP if basis.z.y >= 0.0 else Vector3.DOWN
		var lying := Basis(up.cross(front), up, front)
		basis = basis.slerp(lying, 1.0 - exp(-6.0 * delta)).orthonormalized()

	if animator != null:
		limpness = move_toward(limpness, 1.0 if grounded else 0.0, delta * 2.2)
		animator.tumble(delta, 1.0 - smoothstep(0.0, 1.0, limpness))
	if life_timer > 4.5:
		queue_free()

func _begin_tumble() -> void:
	state = State.TUMBLING
	if animator == null:
		return
	animator.begin_tumble()
	var pelvis: Vector3 = _rig.joints[PedRig.Bone.HIPS]
	global_position += basis * pelvis
	skeleton.position = -pelvis

func hit_by_car(car_pos: Vector3, car_vel: Vector3, by_player: bool) -> bool:
	if state == State.TUMBLING or state == State.SHATTERED:
		return false

	var impact_speed: float = Vector2(car_vel.x, car_vel.z).length()
	var dir := Vector3(global_position.x - car_pos.x, 0.0, global_position.z - car_pos.z)
	if dir.length_squared() < 0.001:
		dir = car_vel if car_vel.length_squared() > 0.01 else Vector3.FORWARD
	dir = dir.normalized()

	var is_shatter: bool = impact_speed >= SHATTER_SPEED_THRESHOLD

	if is_shatter and animator != null:
		state = State.SHATTERED
		_shatter_into_parts(dir, car_vel, impact_speed)
		if _manager != null and _manager.has_method("on_pedestrian_hit"):
			_manager.on_pedestrian_hit(global_position, true, by_player, impact_speed)
		queue_free()
		return true
	else:
		var hit_pos: Vector3 = global_position
		_begin_tumble()
		var launch: float = maxf(impact_speed, 7.0)
		tumble_vel = dir * launch * 0.95 + car_vel * 0.35 + Vector3(0.0, randf_range(5.5, 9.0), 0.0)
		tumble_spin = Vector3(randf_range(-10.0, 10.0), randf_range(-8.0, 8.0), randf_range(-10.0, 10.0))
		if _manager != null and _manager.has_method("on_pedestrian_hit"):
			_manager.on_pedestrian_hit(hit_pos, false, by_player, impact_speed)
		return true

func _shatter_into_parts(hit_dir: Vector3, car_vel: Vector3, impact_speed: float) -> void:
	var debris_root: Node = get_parent()
	var spawned_bodies: Array[RigidBody3D] = []
	for piece in _rig.pieces:
		var body := RigidBody3D.new()
		body.mass = 1.6 if piece["is_torso"] else 0.7
		body.physics_material_override = PhysicsMaterial.new()
		body.physics_material_override.bounce = 0.45
		body.physics_material_override.friction = 0.65

		# The limb keeps the exact pose it had on impact, bent joints included.
		var xf: Transform3D = animator.piece_transform(piece)
		var limb: Skeleton3D = animator.freeze_piece(piece)
		limb.transform = xf.affine_inverse() * skeleton.global_transform
		body.add_child(limb)

		# Tight BoxShape3D collider matching each sliced limb
		var col := CollisionShape3D.new()
		var box := BoxShape3D.new()
		var sz: Vector3 = piece["size"]
		box.size = Vector3(maxf(0.14, sz.x * 0.8), maxf(0.14, sz.y * 0.8), maxf(0.14, sz.z * 0.8))
		col.shape = box
		body.add_child(col)

		debris_root.add_child(body)
		body.global_transform = xf

		# Carmageddon-style explosive outward scatter impulse
		var scatter := Vector3(randf_range(-0.65, 0.65), randf_range(0.55, 1.35), randf_range(-0.65, 0.65))
		var impulse: Vector3 = (hit_dir * impact_speed * 0.52 + car_vel * 0.35 + scatter * maxf(6.0, impact_speed * 0.42))
		body.linear_velocity = impulse
		body.angular_velocity = Vector3(randf_range(-16.0, 16.0), randf_range(-16.0, 16.0), randf_range(-16.0, 16.0))
		spawned_bodies.append(body)

	if _manager != null and _manager.has_method("register_debris_parts"):
		_manager.register_debris_parts(spawned_bodies)
