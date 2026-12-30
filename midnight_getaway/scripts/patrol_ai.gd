extends CarController
class_name PatrolAI

## Chasing cop car AI extending CarController with obstacle avoidance feelers,
## stuck recovery, light rubber-banding, and flashing red/blue police lightbar.

var target_car: CarController = null
var traffic: Array[Vector2] = [] ## Civilian cars to steer around.
var siren_timer: float = 0.0
var stuck_timer: float = 0.0
var recover_timer: float = 0.0
const SEARCH_SPEED: float = 25.0
const SPUN_SPEED: float = 1.8 ## Radians per second while spinning out.
const CORNER_SPEED: float = 11.0 ## Units slow to this in sharp turns, so good cornering loses them.
const CORNER_BRAKING: float = 34.0

var search_point: Vector3 = Vector3.INF ## Where to look when the player is out of sight.
var responding: bool = false ## Racing to a tip-off rather than searching slowly.
var arresting: bool = false ## The player is on foot: pull up beside them.
var spun_out: float = 0.0 ## Seconds left of spinning after something heavy hit it.
var spin_way: float = 1.0
var flank: float = 0.0 ## Sideways aim offset (m), so several units spread out.

const ROUTE_INTERVAL: float = 0.25
const JUNCTION_REACHED: float = 9.0
var _route_timer: float = 0.0
var _via: Vector3 = Vector3.INF ## The junction to go round by, if a building is in the way.

const PULL_UP_DIST: float = 16.0
const ARREST_GAP: float = 4.0 ## Where it stops, in metres from the player.
const DENT_HIT: float = 7.0
var dents := Dents.new()

var red_light: OmniLight3D
var blue_light: OmniLight3D
var red_mat: StandardMaterial3D
var blue_mat: StandardMaterial3D
var center_mat: StandardMaterial3D

func _ready() -> void:
	model_path = "res://assets/vehicles/patrol_rigged.glb"
	wheel_radius = 0.325
	engine_accel = 29.0
	is_player = false
	super._ready()
	_setup_lightbar()
	var body: MeshInstance3D = chassis_node.find_child("Mesh", true, false)
	dents.add_mesh(body, chassis_node.global_transform.affine_inverse() * body.global_transform)

func reset_pose(pos: Vector3, new_yaw: float) -> void:
	super.reset_pose(pos, new_yaw)
	spun_out = 0.0
	dents.ease_out(0.0)

## Hit by something much heavier: out of the chase for a moment. `away` is the way it was pushed.
func spin_out(seconds: float, away: Vector3) -> void:
	if spun_out <= 0.0:
		spin_way = 1.0 if nose().cross(away).y >= 0.0 else -1.0
	spun_out = maxf(spun_out, seconds)

## Dents the bodywork. `from` points out of the car towards whatever it hit.
func dent(speed: float, from: Vector3) -> void:
	dents.crash(from.rotated(Vector3.UP, -yaw), Vector2(0.95, 2.55), speed)

func _setup_lightbar() -> void:
	var parent_node: Node3D = chassis_node if chassis_node != null else self

	red_light = OmniLight3D.new()
	red_light.position = Vector3(0.42, 1.55, -0.05)
	red_light.light_color = Color(1.0, 0.12, 0.18)
	red_light.omni_range = 20.0
	red_light.light_energy = 6.0
	parent_node.add_child(red_light)

	if model_root != null:
		_find_lightbar_mats(model_root)
	if not full_lights:
		return # One light alternates between both colours.

	blue_light = OmniLight3D.new()
	blue_light.position = Vector3(-0.42, 1.55, -0.05)
	blue_light.light_color = Color(0.12, 0.44, 1.0)
	blue_light.omni_range = 20.0
	blue_light.light_energy = 6.0
	parent_node.add_child(blue_light)

func _find_lightbar_mats(node: Node) -> void:
	if node is MeshInstance3D:
		var mi: MeshInstance3D = node as MeshInstance3D
		if mi.mesh != null:
			for s in range(mi.mesh.get_surface_count()):
				var mat: Material = mi.get_active_material(s)
				if mat is StandardMaterial3D:
					var sm: StandardMaterial3D = mat as StandardMaterial3D
					if sm.resource_name == "Emissive_Lightbar_Red" or mi.name == "Lightbar_Red":
						red_mat = sm.duplicate() as StandardMaterial3D
						red_mat.emission_enabled = true
						red_mat.emission = Color(1.0, 0.08, 0.1)
						mi.set_surface_override_material(s, red_mat)
					elif sm.resource_name == "Emissive_Lightbar_Blue" or mi.name == "Lightbar_Blue":
						blue_mat = sm.duplicate() as StandardMaterial3D
						blue_mat.emission_enabled = true
						blue_mat.emission = Color(0.08, 0.42, 1.0)
						mi.set_surface_override_material(s, blue_mat)
					elif sm.resource_name == "Emissive_Lightbar_Strobe" or mi.name == "Lightbar_Center":
						center_mat = sm.duplicate() as StandardMaterial3D
						center_mat.emission_enabled = true
						center_mat.emission = Color(0.95, 0.98, 1.0)
						mi.set_surface_override_material(s, center_mat)
	for child in node.get_children():
		_find_lightbar_mats(child)

func update_lightbar(delta: float, dist_to_player: float) -> void:
	siren_timer += delta * (13.0 if dist_to_player < 20.0 else 8.5)
	var phase: int = int(floor(siren_timer)) % 2
	var flash_r: float = 1.0 if phase == 0 else 0.08
	var flash_b: float = 1.0 if phase == 1 else 0.08
	var strobe: float = 1.0 if (int(floor(siren_timer * 2.5)) % 4 == 0) else 0.05

	if red_light != null:
		if blue_light == null:
			red_light.light_color = Color(1.0, 0.12, 0.18) if phase == 0 else Color(0.12, 0.44, 1.0)
			red_light.light_energy = 9.0
		else:
			red_light.light_energy = flash_r * 9.0
	if blue_light != null:
		blue_light.light_energy = flash_b * 9.0
	if red_mat != null:
		red_mat.emission_energy_multiplier = 0.3 + flash_r * 4.5
	if blue_mat != null:
		blue_mat.emission_energy_multiplier = 0.3 + flash_b * 4.5
	if center_mat != null:
		center_mat.emission_energy_multiplier = strobe * 3.5

## With a building in the way, picks the junction in view that makes the shortest trip through
## the streets, and heads there first.
func _find_way(goal: Vector3, delta: float) -> void:
	_route_timer -= delta
	if _route_timer > 0.0:
		return
	_route_timer = ROUTE_INTERVAL
	_via = Vector3.INF
	if _way_clear(goal):
		return
	var shortest: float = INF
	for x: float in CityBuilder.ROAD_CENTERS:
		for z: float in CityBuilder.ROAD_CENTERS:
			var spot := Vector3(x, 0.0, z)
			var first: float = Vector2(x - global_position.x, z - global_position.z).length()
			var trip: float = first + absf(goal.x - x) + absf(goal.z - z)
			if first > JUNCTION_REACHED and trip < shortest and _way_clear(spot):
				shortest = trip
				_via = spot


func _way_clear(to: Vector3) -> bool:
	for box in colliders:
		if box.position.y >= wall_height + CityBuilder.CURB_HEIGHT:
			continue
		var padded := AABB(Vector3(box.position.x - wall_half.x, 0.0, box.position.z - wall_half.x), Vector3(box.size.x + wall_half.x * 2.0, 1.0, box.size.z + wall_half.x * 2.0))
		if padded.intersects_segment(global_position + Vector3.UP * 0.5, Vector3(to.x, 0.5, to.z)) != null:
			return false
	return true


func clear_ai() -> void:
	_route_timer = 0.0
	_via = Vector3.INF
	stuck_timer = 0.0
	recover_timer = 0.0
	search_point = Vector3.INF
	responding = false

func step_ai(delta: float) -> float:
	if target_car == null:
		update_lightbar(delta, 30.0)
		return 30.0

	if spun_out > 0.0:
		spun_out -= delta
		var spin: float = spin_way * SPUN_SPEED * minf(1.0, maxf(0.0, spun_out)) * delta
		yaw += spin
		slide += spin # It keeps going the way it was going.
		step_drive(delta, 0.0, 0.0, true)
		skid = 0.7 if absf(forward_speed) > 2.0 else 0.0
		update_lightbar(delta, 30.0)
		return Vector2(global_position.x - target_car.global_position.x, global_position.z - target_car.global_position.z).length()

	var searching: bool = search_point != Vector3.INF
	var goal: Vector3 = search_point if searching else target_car.global_position
	var diff: Vector3 = goal - global_position
	var dist: float = Vector2(diff.x, diff.z).length()

	var lead_t: float = minf(0.65, dist / 45.0)
	var target_pos: Vector3 = goal
	if not searching:
		target_pos += target_car.velocity * lead_t
	if not searching and not arresting and flank != 0.0 and dist > 12.0:
		target_pos += Vector3(cos(target_car.yaw), 0.0, -sin(target_car.yaw)) * flank
	_find_way(goal, delta)
	if _via != Vector3.INF:
		target_pos = _via
	var to_target: Vector3 = target_pos - global_position
	var desired_yaw: float = atan2(to_target.x, to_target.z)
	var angle_diff: float = wrapf(desired_yaw - yaw, -PI, PI)

	# Obstacle avoidance feelers
	var probe_dist: float = 8.5
	var left_blocked: bool = _point_hits_obstacle(
		global_position.x + sin(yaw + 0.52) * probe_dist,
		global_position.z + cos(yaw + 0.52) * probe_dist, 2.2
	)
	var right_blocked: bool = _point_hits_obstacle(
		global_position.x + sin(yaw - 0.52) * probe_dist,
		global_position.z + cos(yaw - 0.52) * probe_dist, 2.2
	)
	var center_blocked: bool = _point_hits_obstacle(
		global_position.x + sin(yaw) * 6.2,
		global_position.z + cos(yaw) * 6.2, 2.0
	)

	var steer_cmd: float = clampf(angle_diff * 1.9, -1.0, 1.0)
	# A player stopped by a wall: pull up beside them, however close the wall is.
	var pulling_up: bool = not searching and _via == Vector3.INF and dist < PULL_UP_DIST and absf(target_car.forward_speed) < 3.0
	if pulling_up:
		pass
	elif left_blocked and not right_blocked:
		steer_cmd = -1.0
	elif right_blocked and not left_blocked:
		steer_cmd = 1.0
	elif center_blocked:
		steer_cmd = 1.0 if angle_diff >= 0.0 else -1.0

	# Stuck recovery
	if absf(forward_speed) < 2.2 and dist > 7.5:
		stuck_timer += delta
		if stuck_timer > 1.1:
			recover_timer = 0.75
			stuck_timer = 0.0
	else:
		stuck_timer = maxf(0.0, stuck_timer - delta * 2.0)

	var accel_cmd: float = 1.0
	if recover_timer > 0.0:
		recover_timer -= delta
		accel_cmd = -1.0
		steer_cmd = -steer_cmd

	var max_cop_spd: float = 37.0 if dist > 42.0 else (33.5 if dist > 20.0 else 31.5)
	if searching and not responding:
		max_cop_spd = SEARCH_SPEED
	if pulling_up:
		max_cop_spd = minf(max_cop_spd, maxf(4.0, dist * 1.4))
	if arresting and not searching and _via == Vector3.INF:
		max_cop_spd = minf(max_cop_spd, maxf(0.01, (dist - ARREST_GAP) * 1.6))
	var braking: bool = false
	if absf(forward_speed) > CORNER_SPEED:
		var sharpness: float = clampf((absf(angle_diff) - 0.2) / 0.7, 0.0, 1.0)
		var corner_cap: float = lerpf(max_cop_spd, CORNER_SPEED, sharpness)
		braking = forward_speed > maxf(corner_cap, BRAKE_SKID_SPEED) + 1.0
		max_cop_spd = minf(max_cop_spd, maxf(forward_speed - CORNER_BRAKING * delta, corner_cap))
	step_drive(delta, accel_cmd, steer_cmd, false, max_cop_spd)
	if last_hit_strength > DENT_HIT:
		dent(last_hit_strength, last_hit_from)
	if braking:
		skid = BRAKE_SKID
	update_lightbar(delta, 30.0 if searching else dist)
	return dist

func _point_hits_obstacle(px: float, pz: float, pad: float) -> bool:
	if absf(px) > arena_half - pad or absf(pz) > arena_half - pad:
		return true
	for car in traffic:
		if absf(car.x - px) < pad + 0.6 and absf(car.y - pz) < pad + 0.6:
			return true
	for box in colliders:
		if box.position.y >= wall_height + CityBuilder.CURB_HEIGHT:
			continue
		if px > box.position.x - pad and px < box.position.x + box.size.x + pad:
			if pz > box.position.z - pad and pz < box.position.z + box.size.z + pad:
				return true
	return false
