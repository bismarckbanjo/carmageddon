extends Node3D
class_name PoliceManager

## Wanted levels: as the score climbs, more patrol cars join the chase and roadblocks
## go up ahead. Cars are created once at startup and reused, so nothing loads mid-chase.

signal level_changed(level: int)
signal barricade_smashed

const MAX_LEVEL: int = 5
const LEVEL_SCORES: Array[int] = [0, 1500, 4000, 8000, 14000] ## Score needed for each level.
const ROADBLOCKS: Array[int] = [0, 0, 1, 2, 2] ## Roadblocks standing at once, per level.
const ROADBLOCK_DELAY: Array[float] = [0.0, 0.0, 12.0, 9.0, 6.0] ## Seconds between them.
const FLANKS: Array[float] = [0.0, 5.0, -5.0, 9.0, -9.0] ## Metres to each side a unit aims for.

const CAR_GAP: float = 3.25 ## Closest two cars' centres can be.
const BUMP_COOLDOWN: float = 0.6
const DEPLOY_NEAR: float = 45.0
const DEPLOY_FAR: float = 110.0
const DEPLOY_PATIENCE: float = 4.0 ## Seconds to wait for a spot the player can't see.
const LOST_DIST: float = 95.0
const LOST_TIME: float = 6.0

var level: int = 1
var units: Array[PatrolAI] = [] ## Cars in the chase. Shared by reference; never reassign.
var bumped: bool = false ## A unit rammed the player this tick.
var close_units: int = 0 ## Units near enough to raise the bust meter.

var _player: CarController
var _camera: Camera3D
var _lead: PatrolAI
var _reserve: Array[PatrolAI] = []
var _roadblocks: Array[Roadblock] = []
var _walls: Array[AABB] = [] ## Buildings and buses only, for line of sight.
var _colliders: Array[AABB] = [] ## The array the cars collide with; roadblocks add to it.
var _spots: Array[Vector3] = []
var _sites: Array[Dictionary] = [] ## { pos, along_x }
var _bump_timer: float = 0.0
var _deploy_wait: float = 0.0
var _roadblock_timer: float = 0.0
var _lost_time: Dictionary = {}


func setup(player: CarController, lead: PatrolAI, camera: Camera3D, colliders: Array[AABB]) -> void:
	_player = player
	_lead = lead
	_camera = camera
	_colliders = colliders
	_walls = colliders.duplicate()
	units.append(lead)
	for i in range(1, MAX_LEVEL):
		var unit: PatrolAI = _make_car("Backup%d" % i)
		unit.colliders = colliders
		unit.target_car = player
		unit.flank = FLANKS[i]
		_reserve.append(unit)
	for i in ROADBLOCKS.max():
		var block := Roadblock.new()
		add_child(block)
		block.setup([_make_car("Blocker%dA" % i), _make_car("Blocker%dB" % i)], colliders)
		_roadblocks.append(block)
	_map_roads()


func reset() -> void:
	while units.size() > 1:
		_stand_down(units[-1])
	for block in _roadblocks:
		block.clear()
	level = 1
	bumped = false
	close_units = 0
	_bump_timer = 0.0
	_deploy_wait = 0.0
	_roadblock_timer = 0.0
	_lost_time.clear()


## One tick of the chase. Returns the distance to the nearest unit.
func step(delta: float, score: float) -> float:
	_update_level(score)
	_deploy_backup(delta)
	_update_roadblocks(delta)
	for unit in units:
		unit.step_ai(delta)
	_separate_cars(delta)
	for unit in units.slice(1):
		_recall_if_lost(unit, delta)
	return nearest_distance()


## Keeps the lights flashing while nobody is driving (menu, game over).
func idle(delta: float) -> float:
	for unit in units:
		unit.update_lightbar(delta, _flat_dist(unit.global_position, _player.global_position))
	for block in _roadblocks:
		block.update_lights(delta)
	return nearest_distance()


func nearest_distance() -> float:
	var nearest: float = INF
	for unit in units:
		nearest = minf(nearest, _flat_dist(unit.global_position, _player.global_position))
	return nearest


func _update_level(score: float) -> void:
	var earned: int = 1
	for i in LEVEL_SCORES.size():
		if score >= LEVEL_SCORES[i]:
			earned = i + 1
	if earned > level:
		level = earned
		_roadblock_timer = 2.0
		level_changed.emit(level)


func _deploy_backup(delta: float) -> void:
	if units.size() >= level or _reserve.is_empty():
		_deploy_wait = 0.0
		return
	_deploy_wait += delta
	var spot: Vector3 = _pick_spot(_deploy_wait > DEPLOY_PATIENCE)
	if spot == Vector3.INF:
		return
	_deploy_wait = 0.0
	var unit: PatrolAI = _reserve.pop_front()
	units.append(unit)
	unit.visible = true
	_place_unit(unit, spot)


func _place_unit(unit: PatrolAI, spot: Vector3) -> void:
	# Face along whichever road leads towards the player.
	var to: Vector3 = _player.global_position - spot
	var yaw: float
	if absf(to.x) > absf(to.z):
		yaw = PI * 0.5 if to.x > 0.0 else -PI * 0.5
	else:
		yaw = 0.0 if to.z > 0.0 else PI
	unit.reset_pose(spot, yaw)
	unit.clear_ai()
	_lost_time.erase(unit)


func _stand_down(unit: PatrolAI) -> void:
	units.erase(unit)
	unit.visible = false
	_reserve.push_front(unit)


## A backup car that has fallen far behind re-enters somewhere closer, out of sight.
func _recall_if_lost(unit: PatrolAI, delta: float) -> void:
	if _flat_dist(unit.global_position, _player.global_position) < LOST_DIST:
		_lost_time.erase(unit)
		return
	_lost_time[unit] = float(_lost_time.get(unit, 0.0)) + delta
	if _lost_time[unit] < LOST_TIME or not _is_hidden(unit.global_position):
		return
	var spot: Vector3 = _pick_spot(false)
	if spot != Vector3.INF:
		_place_unit(unit, spot)


## Random road spot for a car to enter from, or Vector3.INF if none suits right now.
func _pick_spot(allow_visible: bool) -> Vector3:
	var options: Array[Vector3] = []
	for spot in _spots:
		var dist: float = _flat_dist(spot, _player.global_position)
		if dist < DEPLOY_NEAR or dist > DEPLOY_FAR or not _is_clear(spot, 9.0):
			continue
		if allow_visible or _is_hidden(spot):
			options.append(spot)
	return options[randi() % options.size()] if not options.is_empty() else Vector3.INF


func _update_roadblocks(delta: float) -> void:
	var standing: int = 0
	for block in _roadblocks:
		if not block.active:
			continue
		block.update_lights(delta)
		if block.hit_by(_player):
			_player.velocity *= Roadblock.SMASH_SPEED_KEPT
			barricade_smashed.emit()
		for unit in units:
			block.hit_by(unit)
		block.age += delta
		var dist: float = _flat_dist(block.global_position, _player.global_position)
		if dist > 55.0 and (block.age > 40.0 or not _is_ahead(block.global_position)) and _is_hidden(block.global_position):
			block.clear()
		else:
			standing += 1

	if standing >= ROADBLOCKS[level - 1]:
		return
	_roadblock_timer -= delta
	if _roadblock_timer > 0.0:
		return
	var site: Dictionary = _pick_site()
	if site.is_empty():
		_roadblock_timer = 0.5
		return
	for block in _roadblocks:
		if not block.active:
			block.deploy(site["pos"], site["along_x"])
			break
	_roadblock_timer = ROADBLOCK_DELAY[level - 1]


## The unseen site most directly in the player's path.
func _pick_site() -> Dictionary:
	var best: Dictionary = {}
	var best_score: float = 0.2
	var heading := Vector3(sin(_player.yaw), 0.0, cos(_player.yaw))
	for site in _sites:
		var to: Vector3 = site["pos"] - _player.global_position
		to.y = 0.0
		var dist: float = to.length()
		if dist < 40.0 or dist > 130.0:
			continue
		var directness: float = heading.dot(to / dist)
		if directness > best_score and _is_clear(site["pos"], 16.0) and _is_hidden(site["pos"]):
			best_score = directness
			best = site
	return best


func _is_ahead(pos: Vector3) -> bool:
	return Vector3(sin(_player.yaw), 0.0, cos(_player.yaw)).dot(pos - _player.global_position) > 0.0


func _is_clear(pos: Vector3, radius: float) -> bool:
	for unit in units:
		if _flat_dist(unit.global_position, pos) < radius:
			return false
	for block in _roadblocks:
		if block.active and _flat_dist(block.global_position, pos) < radius + 12.0:
			return false
	return true


## Off screen, or behind a building.
func _is_hidden(pos: Vector3) -> bool:
	var eye: Vector3 = _camera.global_position
	for side: Vector3 in [Vector3.ZERO, Vector3(12, 0, 0), Vector3(-12, 0, 0), Vector3(0, 0, 12), Vector3(0, 0, -12)]:
		var point: Vector3 = pos + side + Vector3(0.0, 1.0, 0.0)
		if not _camera.is_position_in_frustum(point):
			continue
		var blocked: bool = false
		for wall in _walls:
			if wall.intersects_segment(eye, point) != null:
				blocked = true
				break
		if not blocked:
			return false
	return true


func _separate_cars(delta: float) -> void:
	_bump_timer -= delta
	bumped = false
	close_units = 0
	for i in units.size():
		for j in range(i + 1, units.size()):
			_push_apart(units[i], units[j], 1.5, 1.5)
	for unit in units:
		if _push_apart(_player, unit, 4.5, 3.0) and _bump_timer <= 0.0:
			_bump_timer = BUMP_COOLDOWN
			bumped = true
		if _flat_dist(unit.global_position, _player.global_position) < 8.5:
			close_units += 1
	# A shove can end inside a wall.
	_player.settle()
	for unit in units:
		unit.settle()


func _push_apart(a: CarController, b: CarController, kick_a: float, kick_b: float) -> bool:
	var gap: Vector3 = a.global_position - b.global_position
	gap.y = 0.0
	var dist: float = gap.length()
	if dist >= CAR_GAP:
		return false
	var away: Vector3 = gap / dist if dist > 0.001 else Vector3.RIGHT
	var overlap: float = CAR_GAP - dist
	a.global_position += away * overlap * 0.5
	b.global_position -= away * overlap * 0.5
	a.velocity += away * kick_a
	b.velocity -= away * kick_b
	return true


func _make_car(car_name: String) -> PatrolAI:
	var car := PatrolAI.new()
	car.name = car_name
	car.full_lights = false
	add_child(car)
	car.visible = false
	return car


func _map_roads() -> void:
	for x: float in CityBuilder.ROAD_CENTERS:
		for z: float in CityBuilder.ROAD_CENTERS:
			_spots.append(Vector3(x, 0.0, z))
	# Mid-block on the inner avenues, where buildings stand on both sides.
	for road: float in [CityBuilder.ROAD_CENTERS[1], CityBuilder.ROAD_CENTERS[2]]:
		for along: float in [-60.0, 60.0]:
			_sites.append({"pos": Vector3(road, 0.0, along), "along_x": false})
			_sites.append({"pos": Vector3(along, 0.0, road), "along_x": true})


func _flat_dist(a: Vector3, b: Vector3) -> float:
	return Vector2(a.x - b.x, a.z - b.z).length()
