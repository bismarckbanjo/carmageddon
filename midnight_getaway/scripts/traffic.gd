extends Node3D
class_name Traffic

## Civilian cars and buses on the avenues. They keep right, follow each other, take turns at
## junctions and pull over for a car bearing down on them. Hit hard, they become wrecks.

signal near_miss

const PATH: String = "res://assets/traffic/%s.glb"
const CAR_SCALE: float = 1.15 ## The models are a little small next to the player's car.
const BUS_HEIGHT: float = 3.4
const FLEET: Dictionary = { "sedan": 15, "hatchback": 10, "suv": 10, "sports": 5, "taxi": 10, "bus": 5 } ## 2.5x road segments, same vehicle density.
const MASSES: Dictionary = { "suv": 0.9, "bus": 3.0 }
const PAINTS: Array[Color] = [
	Color(0.62, 0.64, 0.68), Color(0.1, 0.11, 0.13), Color(0.75, 0.75, 0.72), Color(0.1, 0.2, 0.42),
	Color(0.12, 0.3, 0.22), Color(0.38, 0.12, 0.13), Color(0.45, 0.4, 0.3),
]
const FIXED_PAINT: Array[String] = ["taxi"]
const TRIM: Array[String] = ["Windows", "Black", "Grey", "Material.007"]
const LIGHTS: Array[String] = ["Headlights", "TailLights"]

const START_DIST: float = 28.0 ## Clear road around the player at the start of a run.
const RESPAWN_DIST: float = 50.0
const WRECK_TIME: float = 8.0
const LOOK_EVERY: int = 6 ## Ticks between a driver's looks at the road.
const LOOK_AHEAD: float = 26.0
const HARD_HIT: float = 5.0 ## Closing speed that wrecks a car instead of stopping it.
const BOUNCE: float = 0.2
const NEAR_GAP: float = 1.3
const NEAR_SPEED: float = 16.0
const HONK_WAIT: float = 1.5
const STEAL_SPEED: float = 3.0

var cars: Array[TrafficCar] = []
var walker: Node3D = null ## The player, while on foot.
var parked: Array[Vector3] = [] ## Cars the player has left standing about.
var spots: Array[Vector2] = [] ## Every car's position, shared with the police.

var _player: CarController
var _police: PoliceManager
var _peds: PedestrianManager
var _walls: Array[AABB] = []
var _crossing: Dictionary = {} ## Junction -> cars with right of way
var _tick: int = 0
var _honk_timer: float = 0.0
var _horn: AudioStreamPlayer3D
var _honks: Array[AudioStream] = []
var _paint_mats: Dictionary = {}
var _templates: Dictionary = {}
var _trim_mat: StandardMaterial3D
var _lights_mat: StandardMaterial3D
var _lights_off: StandardMaterial3D


func setup(player: CarController, police: PoliceManager, peds: PedestrianManager, walls: Array[AABB]) -> void:
	_player = player
	_police = police
	_peds = peds
	_walls = walls
	_make_materials()
	for kind: String in FLEET:
		_templates[kind] = _load_bus() if kind == "bus" else _load_car(kind)
		for i in int(FLEET[kind]):
			_add_car(kind, PAINTS[(i * 3 + kind.length()) % PAINTS.size()])
	_horn = AudioStreamPlayer3D.new()
	_horn.unit_size = 14.0
	_horn.max_db = -4.0
	_horn.volume_db = -4.0
	add_child(_horn)
	_honks = [load("res://assets/audio/horn_1.ogg"), load("res://assets/audio/horn_2.ogg")]


func reset() -> void:
	_crossing.clear()
	_honk_timer = 0.0
	for car in cars:
		car.visible = false
	for i in cars.size():
		_place(cars[i], START_DIST, false)
	_share_spots()


## `live`: a run is on, so cars can hit and be hit.
func step(delta: float, live: bool) -> void:
	var previous: Dictionary = {}
	for car in cars:
		previous[car] = [car.global_position, car.yaw]
	_tick += 1
	_honk_timer -= delta
	for i in cars.size():
		var car: TrafficCar = cars[i]
		if car.state == TrafficCar.State.DRIVING:
			if (_tick + i) % LOOK_EVERY == 0:
				_look(car)
			_take_turn(car, delta)
		if car.step(delta):
			_leave(car)
		if car.state == TrafficCar.State.SLIDING:
			_hit_people(car)
		elif car.wreck_time > WRECK_TIME or car.blocked_time > 14.0 or car.wait_time > 25.0:
			if _is_away(car.global_position, RESPAWN_DIST * 0.7):
				_place(car, RESPAWN_DIST, true)
	_pile_up()
	if live:
		if walker == null:
			_hit_by(_player, true)
		for unit in _police.units:
			_hit_by(unit, false)
	# Last, so nothing above can leave a wreck inside a wall.
	for car in cars:
		if car.state != TrafficCar.State.DRIVING:
			_hit_walls(car, previous[car][0], previous[car][1])
	_share_spots()


func _share_spots() -> void:
	spots.resize(cars.size() + parked.size())
	for i in parked.size():
		spots[cars.size() + i] = Vector2(parked[i].x, parked[i].z)
	for i in cars.size():
		spots[i] = Vector2(cars[i].global_position.x, cars[i].global_position.z)


# --- Driving ---

func _exits(from: Vector2i, at: Vector2i) -> Array[Vector2i]:
	var options: Array[Vector2i] = []
	for dir: Vector2i in [Vector2i.UP, Vector2i.DOWN, Vector2i.LEFT, Vector2i.RIGHT]:
		var node: Vector2i = at + dir
		if node != from and node.x >= 0 and node.y >= 0 and node.x < CityBuilder.ROAD_CENTERS.size() and node.y < CityBuilder.ROAD_CENTERS.size():
			options.append(node)
	return options


func _pick_exit(car: TrafficCar) -> Vector2i:
	var options: Array[Vector2i] = _exits(car.from, car.to)
	return options[randi() % options.size()]


## Asks for right of way when close to a junction.
func _take_turn(car: TrafficCar, delta: float) -> void:
	if car.in_junction or car.cleared or car.is_turning_back():
		return
	if car.next == car.from or car.next == car.to:
		car.next = _pick_exit(car)
	if car.to_stop_line() > 14.0:
		return
	if _may_enter(car):
		car.cleared = true
		car.wait_time = 0.0
		if not _crossing.has(car.to):
			_crossing[car.to] = []
		_crossing[car.to].append(car)
		return
	car.wait_time += delta
	if fmod(car.wait_time, 4.0) < delta:
		car.next = _pick_exit(car) # Try another way.


func _may_enter(car: TrafficCar) -> bool:
	for other: TrafficCar in _crossing.get(car.to, []):
		var same_way: bool = other.from == car.from
		var both_straight: bool = _goes_straight(other) and _goes_straight(car) and other.from - other.to == car.to - car.from
		if not same_way and not both_straight:
			return false
	# Room to leave on the far side, so nobody stops in the middle.
	var way_out: Vector3 = car._straight_start(car.to, car.next)
	for other in cars:
		if other != car and other.speed < 3.0 and _flat(other.global_position, way_out) < 6.5:
			return false
	return true


func _goes_straight(car: TrafficCar) -> bool:
	return car.next - car.to == car.to - car.from


func _leave(car: TrafficCar) -> void:
	for node: Vector2i in _crossing:
		_crossing[node].erase(car)


## What the driver can see: the gap ahead, and anyone about to hit them.
func _look(car: TrafficCar) -> void:
	var dir: Vector3 = car.forward()
	var pos: Vector3 = car.global_position
	var free: float = INF
	var by_player: bool = false
	for other in cars:
		if other == car or _flat(other.global_position, pos) > LOOK_AHEAD + 6.0:
			continue
		for offset in other.offsets:
			free = minf(free, _gap_to(car, dir, other.global_position + other.forward() * offset, other.radius))
	for unit in _police.units:
		free = minf(free, _gap_to(car, dir, unit.global_position, 1.6))
	for block in _police.standing_roadblocks():
		free = minf(free, _gap_to(car, dir, block, 6.0))
	for spot in parked:
		free = minf(free, _gap_to(car, dir, spot, 1.8))
	for person in _peds.positions():
		free = minf(free, _gap_to(car, dir, person, 0.4))
	var to_player: float = _gap_to(car, dir, _where(), 1.6 if walker == null else 0.5)
	if walker == null and _player.extra_length > 0.0:
		for along in _player.hit_circles:
			to_player = minf(to_player, _gap_to(car, dir, _player.global_position + _player.nose() * along, _player.hit_radius))
	if to_player < free:
		free = to_player
		by_player = true
	car.gap = free

	car.swerve_wanted = walker == null and _about_to_hit(_player, car) # Nobody swerves for someone on foot: they stop.
	if (car.swerve_wanted or (by_player and car.blocked_time > 1.5)) and _flat(pos, _where()) < 30.0:
		honk(car)
	for unit in _police.units:
		car.swerve_wanted = car.swerve_wanted or _about_to_hit(unit, car)
	if car.blocked_time > 4.0 and not by_player and car.can_turn_back() and _side_clear(car):
		car.turn_back()


## Free road between the bumper and an obstacle, or INF if it isn't in the way.
func _gap_to(car: TrafficCar, dir: Vector3, point: Vector3, size: float) -> float:
	var to: Vector3 = point - car.global_position
	var ahead: float = to.dot(dir)
	if ahead <= 0.0 or ahead > LOOK_AHEAD:
		return INF
	if absf(to.x * dir.z - to.z * dir.x) > car.radius + size + 0.3:
		return INF
	return ahead - car.half_length - size


func _side_clear(car: TrafficCar) -> bool:
	var centre: Vector3 = car.global_position - TrafficCar.right_of(car.forward()) * TrafficCar.LANE * 2.0
	for other in cars:
		if other != car and _flat(other.global_position, centre) < 8.0:
			return false
	return _flat(_player.global_position, centre) > 8.0


func _about_to_hit(chaser: CarController, car: TrafficCar) -> bool:
	var gap: Vector3 = chaser.global_position - car.global_position
	var closing: Vector3 = chaser.velocity - car.velocity
	var speed_sq: float = closing.length_squared()
	if gap.length_squared() > 900.0 or speed_sq < 100.0:
		return false
	var time: float = -gap.dot(closing) / speed_sq
	return time > 0.0 and (gap + closing * time).length() < 2.8


func honk(car: TrafficCar) -> void:
	if _honk_timer > 0.0:
		return
	_honk_timer = HONK_WAIT
	_horn.global_position = car.global_position + Vector3(0.0, 1.0, 0.0)
	_horn.stream = _honks[randi() % _honks.size()]
	_horn.pitch_scale = 0.72 if car.kind == "bus" else randf_range(0.9, 1.15)
	_horn.play()


func _where() -> Vector3:
	return walker.global_position if walker != null else _player.global_position


# --- Stealing ---

## The closest car within `reach` that has slowed enough to get into, or null.
func car_to_steal(pos: Vector3, reach: float) -> TrafficCar:
	var best: TrafficCar = null
	var best_gap: float = reach
	for car in cars:
		if car.state != TrafficCar.State.DRIVING or car.speed > STEAL_SPEED:
			continue
		for offset in car.offsets:
			if car.kind == "bus" and offset < car.half_length * 0.4:
				continue # The door is at the front.
			var gap: float = _flat(pos, car.global_position + car.forward() * offset) - car.radius
			if gap < best_gap:
				best_gap = gap
				best = car
	return best


## Moves a person of the given size out of any car they overlap.
func push_out(pos: Vector3, size: float) -> Vector3:
	for car in cars:
		if _flat(pos, car.global_position) > car.half_length + size + 1.0:
			continue
		for offset in car.offsets:
			var out: Vector3 = pos - (car.global_position + car.forward() * offset)
			out.y = 0.0
			var dist: float = out.length()
			if dist > 0.001 and dist < car.radius + size:
				pos += out / dist * (car.radius + size - dist)
	return pos


## A fresh copy of a car's body, for the player to drive: { body, wheels, lights, size }.
func copy_body(kind: String, paint: Color) -> Dictionary:
	return _make_body(kind, paint)


## The stolen car is the player's now, so this one turns up somewhere else as another car.
func replace(car: TrafficCar) -> void:
	car.visible = false
	for dist: float in [RESPAWN_DIST, START_DIST, START_DIST, 0.0]:
		if not car.visible:
			_place(car, dist, dist == RESPAWN_DIST)
	_share_spots()


# --- Placing ---

func _place(car: TrafficCar, min_dist: float, out_of_sight: bool) -> void:
	for _attempt in 40:
		var from := Vector2i(randi() % CityBuilder.ROAD_CENTERS.size(), randi() % CityBuilder.ROAD_CENTERS.size())
		var ways: Array[Vector2i] = _exits(Vector2i(-9, -9), from)
		var to: Vector2i = ways[randi() % ways.size()]
		var along: float = randf_range(0.1, 0.6)
		var spot: Vector3 = car._straight_start(from, to).lerp(car._straight_end(from, to), along)
		if _flat(spot, _where()) < min_dist or not _is_free(car, spot):
			continue
		if out_of_sight and not _police.is_hidden(spot):
			continue
		_leave(car)
		car.place(from, to, from, along)
		car.next = _pick_exit(car)
		car.visible = true
		return
	if not out_of_sight:
		push_warning("Traffic: no room to place a car")


func _is_free(car: TrafficCar, spot: Vector3) -> bool:
	for other in cars:
		if other != car and other.visible and _flat(other.global_position, spot) < car.half_length + other.half_length + 4.0:
			return false
	for unit in _police.units:
		if _flat(unit.global_position, spot) < 10.0:
			return false
	for left in parked:
		if _flat(left, spot) < 9.0:
			return false
	for block in _police.standing_roadblocks():
		if _flat(block, spot) < 16.0:
			return false
	return true


func _is_away(pos: Vector3, dist: float) -> bool:
	return _flat(pos, _where()) > dist and _police.is_hidden(pos)


# --- Crashes ---

func _hit_by(car: CarController, is_player: bool) -> void:
	var moved: bool = false
	for other in cars:
		if _flat(car.global_position, other.global_position) > other.half_length + 7.0:
			if is_player:
				_score_near_miss(other)
			continue
		var hit: Dictionary = _deepest(car.global_position, car.nose(), car.hit_circles, car.hit_radius, other)
		if is_player and hit["gap"] < other.closest and absf(car.forward_speed) > NEAR_SPEED and (car.velocity - other.velocity).length() > NEAR_SPEED * 0.6:
			other.closest = hit["gap"]
		if hit["gap"] >= 0.0:
			continue
		if is_player:
			other.touched = true
		moved = true
		var away: Vector3 = hit["away"]
		var overlap: float = -hit["gap"]
		var closing: float = -(car.velocity - other.velocity).dot(away)
		if closing < HARD_HIT / maxf(1.0, car.mass) and other.state == TrafficCar.State.DRIVING and overlap < 0.6:
			car.global_position += away * overlap
			car.velocity += away * maxf(0.0, closing)
			other.hold()
			continue
		var share: float = other.mass / (car.mass + other.mass)
		car.global_position += away * overlap * share
		other.global_position -= away * overlap * (1.0 - share)
		if closing > 0.0:
			var kick: float = closing * (1.0 + BOUNCE)
			car.velocity += away * kick * share
			_knock(other, other.velocity - away * kick * (1.0 - share), hit["point"], away, kick)
			if closing > HARD_HIT:
				# A heavy car feels less of it, a light one more.
				car.note_hit(closing * 0.8 * share * (1.0 + other.mass) / other.mass, -away)
				if car is PatrolAI: # It has already checked its own hits this tick.
					(car as PatrolAI).dent(closing * 0.8, -away)
		elif other.state == TrafficCar.State.DRIVING:
			_knock(other, other.velocity, hit["point"], away, 0.0)
	if moved:
		car.settle()


func _knock(car: TrafficCar, new_velocity: Vector3, point: Vector3, away: Vector3, kick: float) -> void:
	_leave(car)
	# Hit off-centre, it spins.
	var arm: Vector3 = point - car.global_position
	var twist: float = arm.z * -away.x - arm.x * -away.z
	if kick > 3.0:
		car.dent(kick, away)
	car.knock(new_velocity, clampf(twist * kick * 0.12 / (car.mass * car.half_length), -5.0, 5.0))


## Closest pair of collision circles: { gap (negative = overlapping), away (from `other`), point }.
func _deepest(pos: Vector3, dir: Vector3, offsets: Array[float], size: float, other: TrafficCar) -> Dictionary:
	var best: float = INF
	var away := Vector3.RIGHT
	var point: Vector3 = pos
	var other_dir: Vector3 = other.forward()
	for a in offsets:
		var mine: Vector3 = pos + dir * a
		for b in other.offsets:
			var between: Vector3 = mine - (other.global_position + other_dir * b)
			between.y = 0.0
			var gap: float = between.length() - size - other.radius
			if gap < best:
				best = gap
				away = between.normalized() if between.length_squared() > 0.0001 else Vector3.RIGHT
				point = mine - away * size
	return {"gap": best, "away": away, "point": point}


## Sliding cars take others with them.
func _pile_up() -> void:
	for car in cars:
		if car.state != TrafficCar.State.SLIDING:
			continue
		for other in cars:
			if other == car or _flat(car.global_position, other.global_position) > car.half_length + other.half_length:
				continue
			var hit: Dictionary = _deepest(car.global_position, car.forward(), car.offsets, car.radius, other)
			if hit["gap"] >= 0.0:
				continue
			var away: Vector3 = hit["away"]
			var share: float = other.mass / (car.mass + other.mass)
			car.global_position -= away * hit["gap"] * share
			var closing: float = -(car.velocity - other.velocity).dot(away)
			if closing < 1.5:
				continue
			other.global_position += away * hit["gap"] * (1.0 - share)
			var kick: float = closing * (1.0 + BOUNCE)
			car.velocity += away * kick * share
			_knock(other, other.velocity - away * kick * (1.0 - share), hit["point"], away, kick)


func _hit_walls(car: TrafficCar, from: Vector3 = Vector3.INF, from_yaw: float = 0.0) -> void:
	if from == Vector3.INF:
		from = car.global_position
		from_yaw = car.yaw
	var travel := car.global_position - from
	var turn: float = angle_difference(from_yaw, car.yaw)
	var steps: int = maxi(1, ceili((travel.length() + absf(turn) * car.wall_half.length()) / .2))
	var nearby := CityCollision.nearby(from, car.wall_half.length() + travel.length() + .5, _walls)
	car.global_position = from
	for step in steps:
		car.global_position += travel / steps
		car.yaw = from_yaw + turn * float(step + 1) / steps
		_settle_walls(car, nearby)

func _settle_walls(car: TrafficCar, nearby: Array[AABB]) -> void:
	for iteration in 3:
		var moved: bool = false
		for wall in nearby:
			var push := CityCollision.push_out(car.global_position, car.yaw, car.wall_half, car.wall_height, wall)
			if push == Vector3.ZERO:
				continue
			car.global_position += push
			var normal := push.normalized()
			var into: float = -car.velocity.dot(normal)
			if into > 0.0:
				car.velocity = (car.velocity + normal * into * 1.3) * 0.85
			moved = true
		var extent := Vector2(cos(car.yaw), -sin(car.yaw)).abs() * car.wall_half.x + Vector2(sin(car.yaw), cos(car.yaw)).abs() * car.wall_half.y
		var limit := Vector2.ONE * (CityBuilder.ARENA_HALF - 1.0) - extent
		car.position.x = clampf(car.position.x, -limit.x, limit.x)
		car.position.z = clampf(car.position.z, -limit.y, limit.y)
		if not moved:
			break


func _hit_people(car: TrafficCar) -> void:
	if car.velocity.length() > 5.0:
		_peds.strike(car.global_position, car.half_length, car.velocity)


func _score_near_miss(car: TrafficCar) -> void:
	if car.closest < NEAR_GAP and not car.touched and car.state == TrafficCar.State.DRIVING:
		near_miss.emit()
	car.closest = INF
	car.touched = false


func _flat(a: Vector3, b: Vector3) -> float:
	return Vector2(a.x - b.x, a.z - b.z).length()


# --- Models ---

func _make_materials() -> void:
	_trim_mat = StandardMaterial3D.new()
	_trim_mat.vertex_color_use_as_albedo = true
	_trim_mat.vertex_color_is_srgb = true
	_trim_mat.roughness = 0.35
	_lights_mat = StandardMaterial3D.new()
	_lights_mat.vertex_color_use_as_albedo = true
	_lights_mat.vertex_color_is_srgb = true
	_lights_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	_lights_off = _lights_mat.duplicate()
	_lights_off.albedo_color = Color(0.25, 0.25, 0.25)


func _paint(color: Color) -> StandardMaterial3D:
	if not _paint_mats.has(color):
		var mat := StandardMaterial3D.new()
		mat.albedo_color = color
		mat.metallic = 0.3
		mat.roughness = 0.4
		_paint_mats[color] = mat
	return _paint_mats[color]


## Merges a model's many small surfaces into paint, trim and lights, to keep draw calls down.
func _load_car(kind: String) -> Dictionary:
	var scene: Node3D = (load(PATH % kind) as PackedScene).instantiate()
	add_child(scene)
	var parts: Dictionary = {"paint": SurfaceTool.new(), "trim": SurfaceTool.new(), "lights": SurfaceTool.new()}
	for key: String in parts:
		parts[key].begin(Mesh.PRIMITIVE_TRIANGLES)
	var wheels: Array[Dictionary] = []
	var paint_color := Color.WHITE
	var box := AABB()
	for node: MeshInstance3D in scene.find_children("*", "MeshInstance3D", true, false):
		var at: Transform3D = scene.global_transform.affine_inverse() * node.global_transform
		var bounds: AABB = at * node.mesh.get_aabb()
		if "Wheel" in node.name:
			var centre: Vector3 = bounds.get_center()
			var tool := SurfaceTool.new()
			tool.begin(Mesh.PRIMITIVE_TRIANGLES)
			for s in node.mesh.get_surface_count():
				_append(tool, node, s, at.translated(-centre), Color.WHITE)
			wheels.append({"mesh": tool.commit(), "at": centre})
			box = box.merge(bounds)
			continue
		box = bounds if box.size == Vector3.ZERO else box.merge(bounds)
		for s in node.mesh.get_surface_count():
			var mat_name: String = node.get_active_material(s).resource_name
			if mat_name in LIGHTS:
				_append(parts["lights"], node, s, at, Color(1.0, 0.93, 0.7) if mat_name == "Headlights" else Color(0.95, 0.08, 0.08))
			elif mat_name in TRIM:
				_append(parts["trim"], node, s, at, Color(0.05, 0.06, 0.08) if mat_name == "Windows" else Color.WHITE)
			else:
				paint_color = node.get_active_material(s).albedo_color
				_append(parts["paint"], node, s, at, Color.WHITE)
	scene.queue_free()
	return {
		"paint": parts["paint"].commit(), "trim": parts["trim"].commit(), "lights": parts["lights"].commit(),
		"wheels": wheels, "color": paint_color, "size": box.size * CAR_SCALE, "drop": -box.position.y, "scale": CAR_SCALE,
	}


## Adds a surface with its colour baked into the vertices. White means "use the model's own".
func _append(tool: SurfaceTool, node: MeshInstance3D, surface: int, at: Transform3D, color: Color) -> void:
	if color == Color.WHITE:
		color = node.get_active_material(surface).albedo_color
	var arrays: Array = node.mesh.surface_get_arrays(surface)
	var points: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
	var normals: PackedVector3Array = arrays[Mesh.ARRAY_NORMAL]
	var order: PackedInt32Array = arrays[Mesh.ARRAY_INDEX] if arrays[Mesh.ARRAY_INDEX] != null else PackedInt32Array(range(points.size()))
	for i in order:
		tool.set_color(color)
		tool.set_normal((at.basis * normals[i]).normalized())
		tool.add_vertex(at * points[i])


func _load_bus() -> Dictionary:
	return {"scene": load(CityBuilder.BUS_MODEL), "size": Vector3.ZERO}


func _add_car(kind: String, color: Color) -> void:
	var car := TrafficCar.new()
	car.name = "%s%d" % [kind.capitalize(), cars.size()]
	add_child(car)
	car.mass = MASSES.get(kind, 0.7)
	car.cruise = 9.0 if kind == "bus" else randf_range(10.5, 13.5)
	car.paint = color
	var made: Dictionary = _make_body(kind, color)
	car.build(kind, made["body"], made["wheels"], made["lights"], _lights_off, made["size"])
	cars.append(car)


func _make_body(kind: String, color: Color) -> Dictionary:
	var template: Dictionary = _templates[kind]
	var body := Node3D.new()
	var wheels: Array[Node3D] = []
	var lights: MeshInstance3D = null
	var size: Vector3
	if kind == "bus":
		var model: Node3D = (template["scene"] as PackedScene).instantiate()
		body.add_child(model)
		var node: MeshInstance3D = model.find_children("*", "MeshInstance3D", true, false)[0]
		var bounds: AABB = node.transform * node.mesh.get_aabb()
		var grow: float = BUS_HEIGHT / bounds.size.y
		# The model is built along X; turn it to face forwards.
		model.scale = Vector3.ONE * grow
		model.rotation.y = CityBuilder.BUS_FACING
		model.position.y = -bounds.position.y * grow
		size = Vector3(bounds.size.z, bounds.size.y, bounds.size.x) * grow
	else:
		size = template["size"]
		body.scale = Vector3.ONE * float(template["scale"])
		body.position.y = float(template["drop"]) * float(template["scale"])
		_mesh(body, template["paint"], _paint(template["color"] if kind in FIXED_PAINT else color))
		_mesh(body, template["trim"], _trim_mat)
		lights = _mesh(body, template["lights"], _lights_mat)
		for wheel: Dictionary in template["wheels"]:
			var node: MeshInstance3D = _mesh(body, wheel["mesh"], _trim_mat)
			node.position = wheel["at"]
			wheels.append(node)
	return {"body": body, "wheels": wheels, "lights": lights, "size": size}


func _mesh(parent: Node3D, mesh: Mesh, mat: Material) -> MeshInstance3D:
	var node := MeshInstance3D.new()
	node.mesh = mesh
	node.set_surface_override_material(0, mat)
	parent.add_child(node)
	return node
