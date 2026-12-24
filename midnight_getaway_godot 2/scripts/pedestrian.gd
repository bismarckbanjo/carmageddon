extends Node3D
class_name Pedestrian

## Destructible arcade pedestrian (Carmageddon-style).
## Strolls along sidewalks/crosswalks, flees from approaching cars,
## tumbles on light bumps, and shatters into 6 independent RigidBody3D
## body parts (Part_Head, Part_Torso, Part_Arm_L/R, Part_Leg_L/R) on high-speed impact.

enum State { STROLLING, FLEEING, TUMBLING, SHATTERED }

const PART_NAMES := ["Part_Head", "Part_Torso", "Part_Arm_L", "Part_Arm_R", "Part_Leg_L", "Part_Leg_R"]
const SHATTER_SPEED_THRESHOLD: float = 13.0

var state: State = State.STROLLING
var walk_dir: Vector3 = Vector3.FORWARD
var walk_speed: float = 2.1
var walk_phase: float = 0.0
var turn_timer: float = 0.0
var tumble_vel: Vector3 = Vector3.ZERO
var tumble_spin: Vector3 = Vector3.ZERO
var life_timer: float = 0.0
var model_root: Node3D = null
var _manager: Node = null

func setup(packed_scene: PackedScene, spawn_pos: Vector3, manager: Node) -> void:
	_manager = manager
	global_position = Vector3(spawn_pos.x, 0.0, spawn_pos.z)
	walk_phase = randf() * TAU
	walk_speed = randf_range(1.6, 2.6)
	var angle: float = randf() * TAU
	walk_dir = Vector3(sin(angle), 0.0, cos(angle))
	rotation = Vector3(0.0, angle, 0.0)
	turn_timer = randf_range(2.5, 6.0)

	if packed_scene != null:
		model_root = packed_scene.instantiate() as Node3D
		add_child(model_root)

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

	if nearest_dist < 14.5:
		state = State.FLEEING
		var away := Vector3(global_position.x - nearest_car.x, 0.0, global_position.z - nearest_car.z)
		if away.length_squared() > 0.001:
			walk_dir = away.normalized()
		var move_spd: float = 5.4
		global_position += walk_dir * move_spd * delta
		walk_phase += delta * 15.0
	else:
		state = State.STROLLING
		turn_timer -= delta
		if turn_timer <= 0.0:
			turn_timer = randf_range(2.5, 6.5)
			var turn: float = randf_range(-1.2, 1.2)
			var a: float = atan2(walk_dir.x, walk_dir.z) + turn
			walk_dir = Vector3(sin(a), 0.0, cos(a))
		global_position += walk_dir * walk_speed * delta
		walk_phase += delta * 6.5

	# Keep inside arena perimeter
	var lim: float = arena_half - 6.0
	if absf(global_position.x) > lim:
		global_position.x = clampf(global_position.x, -lim, lim)
		walk_dir.x = -walk_dir.x
	if absf(global_position.z) > lim:
		global_position.z = clampf(global_position.z, -lim, lim)
		walk_dir.z = -walk_dir.z

	var target_yaw: float = atan2(walk_dir.x, walk_dir.z)
	rotation.y = lerp_angle(rotation.y, target_yaw, minf(1.0, delta * 7.0))

	# Subtle lively walk bob / frantic panic lean
	if model_root != null:
		model_root.position.y = absf(sin(walk_phase)) * (0.14 if state == State.FLEEING else 0.05)
		model_root.rotation.z = sin(walk_phase * 0.5) * (0.16 if state == State.FLEEING else 0.04)

func _update_tumble(delta: float) -> void:
	life_timer += delta
	tumble_vel.y -= 24.0 * delta
	global_position += tumble_vel * delta
	rotation += tumble_spin * delta
	if global_position.y < 0.35:
		global_position.y = 0.35
		tumble_vel.y = absf(tumble_vel.y) * 0.42
		tumble_vel.x *= 0.72
		tumble_vel.z *= 0.72
		tumble_spin *= 0.75
	if life_timer > 4.5:
		queue_free()

func hit_by_car(car_pos: Vector3, car_vel: Vector3, by_player: bool) -> bool:
	if state == State.TUMBLING or state == State.SHATTERED:
		return false

	var impact_speed: float = Vector2(car_vel.x, car_vel.z).length()
	var dir := Vector3(global_position.x - car_pos.x, 0.0, global_position.z - car_pos.z)
	if dir.length_squared() < 0.001:
		dir = car_vel if car_vel.length_squared() > 0.01 else Vector3.FORWARD
	dir = dir.normalized()

	var is_shatter: bool = impact_speed >= SHATTER_SPEED_THRESHOLD

	if is_shatter and model_root != null:
		state = State.SHATTERED
		_shatter_into_parts(dir, car_vel, impact_speed)
		if _manager != null and _manager.has_method("on_pedestrian_hit"):
			_manager.on_pedestrian_hit(global_position, true, by_player, impact_speed)
		queue_free()
		return true
	else:
		state = State.TUMBLING
		var launch: float = maxf(impact_speed, 7.0)
		tumble_vel = dir * launch * 0.95 + car_vel * 0.35 + Vector3(0.0, randf_range(5.5, 9.0), 0.0)
		tumble_spin = Vector3(randf_range(-10.0, 10.0), randf_range(-8.0, 8.0), randf_range(-10.0, 10.0))
		if _manager != null and _manager.has_method("on_pedestrian_hit"):
			_manager.on_pedestrian_hit(global_position, false, by_player, impact_speed)
		return true

func _shatter_into_parts(hit_dir: Vector3, car_vel: Vector3, impact_speed: float) -> void:
	var debris_root: Node = get_parent()
	var part_nodes: Array[MeshInstance3D] = []
	for pname in PART_NAMES:
		var found: Node = _find_node(model_root, pname)
		if found is MeshInstance3D:
			part_nodes.append(found as MeshInstance3D)

	var spawned_bodies: Array[RigidBody3D] = []
	for mi in part_nodes:
		if mi.mesh == null:
			continue
		var xf: Transform3D = mi.global_transform
		var body := RigidBody3D.new()
		body.mass = 1.6 if mi.name == "Part_Torso" else 0.7
		body.physics_material_override = PhysicsMaterial.new()
		body.physics_material_override.bounce = 0.45
		body.physics_material_override.friction = 0.65

		# Reparent visual mesh cleanly onto RigidBody3D (preserving UV/texture/material)
		var mesh_copy := MeshInstance3D.new()
		mesh_copy.mesh = mi.mesh
		mesh_copy.material_override = mi.get_active_material(0)
		body.add_child(mesh_copy)

		# Tight BoxShape3D collider matching each sliced limb
		var col := CollisionShape3D.new()
		var box := BoxShape3D.new()
		var sz: Vector3 = mi.mesh.get_aabb().size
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

func _find_node(root: Node, target_name: String) -> Node:
	if root.name == target_name:
		return root
	for c in root.get_children():
		var f: Node = _find_node(c, target_name)
		if f != null:
			return f
	return null
