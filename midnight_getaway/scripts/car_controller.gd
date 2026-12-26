extends Node3D
class_name CarController

## Arcade-sim vehicle controller wired to the rigged GLB hierarchy:
## Root -> Chassis (pitch/roll suspension), WheelSteer_FL/FR -> Wheel_FL/FR,
## Wheel_RL/RR -> WheelSpin_RL/RR, plus headlights & brake lights.

@export var model_path: String = "res://assets/vehicles/convertible_rigged.glb"
@export var wheel_radius: float = 0.337
@export var max_speed: float = 36.0
@export var reverse_speed: float = 14.0
@export var engine_accel: float = 30.0
@export var brake_decel: float = 42.0
@export var collision_radius: float = 1.55
@export var arena_half: float = 126.0
@export var is_player: bool = true
@export var full_lights: bool = true ## Off for extra patrol cars: the renderer caps lights per scene.

const BOOST_ACCEL: float = 26.0
const BOOST_SPEED: float = 12.0 ## Added to top speed.
const DRIFT_TURN: float = 3.2 ## How fast the nose comes round on the handbrake.
const DRIFT_SPEED_KEPT: float = 0.58 ## Share of speed left after a second of drifting, before the engine's push.
const DRIFT_GRIP: float = 4.6 ## Lower lets the back end swing out further.
const CATCH_GRIP: float = 6 ## How fast the slide straightens once the handbrake is off.
const MAX_SLIDE: float = 0.9
const BRAKE_SKID_SPEED: float = 12.0 ## Braking hard above this locks the tires.
const BRAKE_SKID: float = 0.35
const OVERSPEED_DECEL: float = 12.0 ## How fast extra speed bleeds off after a boost.

var velocity: Vector3 = Vector3.ZERO
var yaw: float = 0.0
var forward_speed: float = 0.0
var steer_angle: float = 0.0
var chassis_pitch: float = 0.0
var chassis_roll: float = 0.0
var wheel_rot: float = 0.0
var is_drifting: bool = false
var slide: float = 0.0 ## Radians the nose points away from the direction of travel. 0 unless drifting.
var skid: float = 0.0 ## 0 = tires gripping, 1 = sliding hard. Drives marks, smoke and squeal.
var wear: float = 0.0 ## 0 = healthy, 1 = barely running. Set by CarDamage.
var boosting: bool = false ## Set by Nitro.
var _wander_time: float = 0.0
var last_hit_strength: float = 0.0
var last_hit_from: Vector3 = Vector3.ZERO ## From the car towards what it hit hardest this tick.

var colliders: Array[AABB] = []
var chassis_node: Node3D
var steer_fl: Node3D
var steer_fr: Node3D
var wheel_nodes: Array[Node3D] = []
var brake_light_l: OmniLight3D
var brake_light_r: OmniLight3D
var tail_materials: Array[StandardMaterial3D] = []
var tail_surfaces: Array[Dictionary] = [] ## { node, surface, material } for each of those.
var headlights: Array[SpotLight3D] = []
var model_root: Node3D

func _ready() -> void:
	_load_vehicle_model()
	_attach_lights()

func _load_vehicle_model() -> void:
	var packed: PackedScene = load(model_path) as PackedScene
	if packed == null:
		push_error("CarController: Failed to load model at %s" % model_path)
		return
	model_root = packed.instantiate() as Node3D
	add_child(model_root)

	chassis_node = _find_node_recursive(model_root, "Chassis") as Node3D
	if chassis_node == null:
		chassis_node = model_root
	steer_fl = _find_node_recursive(model_root, "WheelSteer_FL") as Node3D
	steer_fr = _find_node_recursive(model_root, "WheelSteer_FR") as Node3D

	for wname in ["Wheel_FL", "Wheel_FR", "WheelSpin_RL", "WheelSpin_RR"]:
		var wn: Node3D = _find_node_recursive(model_root, wname) as Node3D
		if wn != null:
			wheel_nodes.append(wn)

	# Fallback to Wheel_RL / Wheel_RR if WheelSpin_* wasn't found
	if wheel_nodes.size() < 4:
		for wname in ["Wheel_RL", "Wheel_RR"]:
			var wn: Node3D = _find_node_recursive(model_root, wname) as Node3D
			if wn != null and not wheel_nodes.has(wn):
				wheel_nodes.append(wn)

	_collect_tail_materials(model_root)

func _collect_tail_materials(node: Node) -> void:
	if node is MeshInstance3D:
		var mi: MeshInstance3D = node as MeshInstance3D
		var is_tail_mesh: bool = mi.name.contains("Taillight")
		if mi.mesh != null:
			for s in range(mi.mesh.get_surface_count()):
				var mat: Material = mi.get_active_material(s)
				if mat is StandardMaterial3D:
					var sm: StandardMaterial3D = mat as StandardMaterial3D
					if is_tail_mesh or sm.resource_name.contains("Taillight"):
						var dup: StandardMaterial3D = sm.duplicate() as StandardMaterial3D
						dup.emission_enabled = true
						dup.emission = Color(1.0, 0.08, 0.08)
						dup.emission_energy_multiplier = 1.2
						mi.set_surface_override_material(s, dup)
						tail_materials.append(dup)
						tail_surfaces.append({"node": mi, "surface": s, "material": dup})
	for child in node.get_children():
		_collect_tail_materials(child)

func _attach_lights() -> void:
	var parent_node: Node3D = chassis_node if chassis_node != null else self

	# Dual forward headlight SpotLight3Ds (car faces +Z in local rig space, so rotate 180 deg around Y)
	for lx in ([-0.68, 0.68] if full_lights else [0.0]):
		var spot := SpotLight3D.new()
		spot.position = Vector3(lx, 0.34, 2.55)
		spot.rotation_degrees = Vector3(-8.0, 180.0, 0.0)
		spot.light_color = Color(1.0, 0.95, 0.82)
		spot.light_energy = 5.2
		spot.spot_range = 34.0
		spot.spot_angle = 32.0
		spot.spot_angle_attenuation = 1.35
		spot.shadow_enabled = false
		parent_node.add_child(spot)
		headlights.append(spot)
	if not full_lights:
		return

	# Dual rear brake/tail OmniLight3Ds
	brake_light_l = OmniLight3D.new()
	brake_light_l.position = Vector3(0.65, 0.42, -2.72)
	brake_light_l.light_color = Color(1.0, 0.12, 0.12)
	brake_light_l.omni_range = 6.5
	brake_light_l.light_energy = 0.8
	parent_node.add_child(brake_light_l)

	brake_light_r = OmniLight3D.new()
	brake_light_r.position = Vector3(-0.65, 0.42, -2.72)
	brake_light_r.light_color = Color(1.0, 0.12, 0.12)
	brake_light_r.omni_range = 6.5
	brake_light_r.light_energy = 0.8
	parent_node.add_child(brake_light_r)

func _find_node_recursive(node: Node, target_name: String) -> Node:
	if node.name == target_name:
		return node
	for child in node.get_children():
		var found: Node = _find_node_recursive(child, target_name)
		if found != null:
			return found
	return null

func reset_pose(pos: Vector3, new_yaw: float) -> void:
	global_position = Vector3(pos.x, 0.0, pos.z)
	yaw = new_yaw
	rotation = Vector3(0.0, yaw, 0.0)
	velocity = Vector3.ZERO
	forward_speed = 0.0
	steer_angle = 0.0
	chassis_pitch = 0.0
	chassis_roll = 0.0
	wheel_rot = 0.0
	is_drifting = false
	slide = 0.0
	skid = 0.0
	last_hit_strength = 0.0
	_apply_rig_visuals(false)

func step_drive(delta: float, accel_input: float, steer_input: float, handbrake: bool, speed_limit_override: float = -1.0) -> void:
	last_hit_strength = 0.0
	if wear > 0.0:
		# Bent steering drifts from side to side.
		_wander_time += delta
		steer_input = clampf(steer_input + sin(_wander_time * 1.3) * 0.16 * wear, -1.0, 1.0)
	is_drifting = handbrake and absf(forward_speed) > 6.0

	# In a slide the front wheels point back towards where the car is going.
	var target_steer: float = clampf(steer_input * (0.52 if is_drifting else 0.44) - slide, -0.6, 0.6)
	steer_angle = lerpf(steer_angle, target_steer, minf(1.0, delta * 11.0))

	var course: float = travel_yaw()
	var fwd := Vector3(sin(course), 0.0, cos(course))
	var right := Vector3(cos(course), 0.0, -sin(course))

	var fwd_spd: float = velocity.dot(fwd)
	var lat_spd: float = velocity.dot(right)

	var force: float = 0.0
	if accel_input > 0.0:
		force = engine_accel * (1.0 - 0.35 * wear) * accel_input
		if boosting:
			force += BOOST_ACCEL
	elif accel_input < 0.0:
		force = (brake_decel if fwd_spd > 1.0 else 15.0) * accel_input

	var previous_spd: float = fwd_spd
	fwd_spd += force * delta
	if is_drifting:
		fwd_spd *= pow(DRIFT_SPEED_KEPT, delta)

	var drag: float = 1.45 if absf(accel_input) < 0.01 else 0.72
	fwd_spd *= exp(-drag * delta)

	var cap: float = speed_limit_override
	if cap <= 0.0:
		cap = max_speed * (1.0 - 0.2 * wear) + (BOOST_SPEED if boosting else 0.0)
		cap = maxf(cap, previous_spd - OVERSPEED_DECEL * delta)
	fwd_spd = clampf(fwd_spd, -reverse_speed, cap)

	var grip: float = 1.85 if is_drifting else 7.8 - 2.6 * wear
	lat_spd *= exp(-grip * delta)

	var turn_dir: float = 1.0 if fwd_spd >= -0.4 else -1.0
	var speed_factor: float = minf(1.0, absf(fwd_spd) / 9.0)
	var turn_rate: float = steer_input * (DRIFT_TURN if is_drifting else 2.05) * speed_factor * turn_dir
	yaw += turn_rate * delta
	if is_drifting and fwd_spd > 0.0:
		# The nose turns first and the car follows.
		slide = clampf((slide + turn_rate * delta) * exp(-DRIFT_GRIP * delta), -MAX_SLIDE, MAX_SLIDE)
	elif slide != 0.0:
		slide = 0.0 if absf(slide) < 0.005 else slide * exp(-CATCH_GRIP * delta)

	course = travel_yaw()
	var n_fwd := Vector3(sin(course), 0.0, cos(course))
	var n_right := Vector3(cos(course), 0.0, -sin(course))
	velocity = n_fwd * fwd_spd + n_right * lat_spd
	global_position += velocity * delta
	global_position.y = 0.0
	forward_speed = fwd_spd

	skid = 0.0
	if is_drifting:
		skid = 0.45 + 0.55 * absf(steer_input)
	elif accel_input < -0.5 and fwd_spd > BRAKE_SKID_SPEED:
		skid = BRAKE_SKID
	skid = maxf(skid, minf(1.0, absf(slide) / 0.6))

	_resolve_collisions()

	# Suspension pitch & roll on Chassis pivot
	var target_pitch: float = -accel_input * 0.055 if (absf(fwd_spd) > 2.0 or accel_input > 0.0) else 0.0
	var target_roll: float = -steer_input * minf(1.0, absf(fwd_spd) / 22.0) * (0.11 if is_drifting else 0.075)
	chassis_pitch = lerpf(chassis_pitch, target_pitch, minf(1.0, delta * 8.0))
	chassis_roll = lerpf(chassis_roll, target_roll, minf(1.0, delta * 9.0))

	# Spin all 4 wheels forward proportionally to speed
	wheel_rot += (fwd_spd * delta) / maxf(wheel_radius, 0.1)

	rotation = Vector3(0.0, yaw, 0.0)
	_apply_rig_visuals(accel_input < -0.1 or is_drifting)

## Which way the car is moving, as opposed to pointing.
func travel_yaw() -> float:
	return yaw - slide

func nose() -> Vector3:
	return Vector3(sin(yaw), 0.0, cos(yaw))

## The two back wheels, which do the skidding.
func rear_wheels() -> Array[Node3D]:
	return wheel_nodes.slice(2, 4)

## Moves the car out of any wall it was shoved into.
func settle() -> void:
	_resolve_collisions()

## Records a collision, keeping the hardest one of the tick.
func note_hit(strength: float, from: Vector3) -> void:
	if strength > last_hit_strength:
		last_hit_strength = strength
		last_hit_from = from

func _resolve_collisions() -> void:
	var lim: float = arena_half - collision_radius
	if global_position.x > lim:
		global_position.x = lim
		note_hit(absf(velocity.x), Vector3(1.0, 0.0, 0.0))
		velocity.x = -velocity.x * 0.35
	elif global_position.x < -lim:
		global_position.x = -lim
		note_hit(absf(velocity.x), Vector3(-1.0, 0.0, 0.0))
		velocity.x = -velocity.x * 0.35

	if global_position.z > lim:
		global_position.z = lim
		note_hit(absf(velocity.z), Vector3(0.0, 0.0, 1.0))
		velocity.z = -velocity.z * 0.35
	elif global_position.z < -lim:
		global_position.z = -lim
		note_hit(absf(velocity.z), Vector3(0.0, 0.0, -1.0))
		velocity.z = -velocity.z * 0.35

	for box in colliders:
		var min_x: float = box.position.x
		var max_x: float = box.position.x + box.size.x
		var min_z: float = box.position.z
		var max_z: float = box.position.z + box.size.z

		if global_position.x > min_x and global_position.x < max_x and global_position.z > min_z and global_position.z < max_z:
			# Centre is inside: leave through the nearest side.
			var out_x: float = min_x if global_position.x - min_x < max_x - global_position.x else max_x
			var out_z: float = min_z if global_position.z - min_z < max_z - global_position.z else max_z
			if absf(out_x - global_position.x) < absf(out_z - global_position.z):
				global_position.x = out_x + signf(out_x - global_position.x) * 0.01
			else:
				global_position.z = out_z + signf(out_z - global_position.z) * 0.01

		var cx: float = clampf(global_position.x, min_x, max_x)
		var cz: float = clampf(global_position.z, min_z, max_z)
		var dx: float = global_position.x - cx
		var dz: float = global_position.z - cz
		var dist_sq: float = dx * dx + dz * dz

		if dist_sq < collision_radius * collision_radius:
			var dist: float = sqrt(dist_sq) if dist_sq > 0.00001 else 0.001
			var nx: float = dx / dist
			var nz: float = dz / dist
			var push: float = collision_radius - dist
			global_position.x += nx * push
			global_position.z += nz * push

			var vn: float = velocity.x * nx + velocity.z * nz
			if vn < 0.0:
				velocity.x = (velocity.x - 1.38 * vn * nx) * 0.86
				velocity.z = (velocity.z - 1.38 * vn * nz) * 0.86
				note_hit(absf(vn), Vector3(-nx, 0.0, -nz))

func _apply_rig_visuals(braking: bool) -> void:
	if chassis_node != null:
		chassis_node.rotation.x = chassis_pitch
		chassis_node.rotation.z = chassis_roll
	if steer_fl != null:
		steer_fl.rotation.y = steer_angle
	if steer_fr != null:
		steer_fr.rotation.y = steer_angle
	for wn in wheel_nodes:
		wn.rotation.x = wheel_rot

	var energy: float = 3.2 if braking else 0.75
	if brake_light_l != null:
		brake_light_l.light_energy = energy
	if brake_light_r != null:
		brake_light_r.light_energy = energy
	for tm in tail_materials:
		tm.emission_energy_multiplier = 3.4 if braking else 0.9

func get_speed_mph() -> int:
	return roundi(absf(forward_speed) * 2.45)
