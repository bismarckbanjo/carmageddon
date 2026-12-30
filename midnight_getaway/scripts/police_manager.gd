extends Node3D
class_name PoliceManager

## Wanted levels: as the score climbs, more patrol cars join the chase and roadblocks
## go up ahead. Break line of sight and they search where they last saw the player; stay
## hidden long enough and the level drops. Cars are created once at startup and reused, so nothing loads mid-chase.

signal level_changed(level: int)
signal barricade_smashed
signal level_dropped(level: int)
signal tipped_off
signal called_out ## The first unit is on its way.

const MAX_LEVEL: int = 5
const LEVEL_SCORES: Array[int] = [0, 1500, 4000, 8000, 14000] ## Heat (score earned while seen) for each level.
const ROADBLOCKS: Array[int] = [0, 0, 1, 2, 2] ## Roadblocks standing at once, per level.
const ROADBLOCK_DELAY: Array[float] = [0.0, 0.0, 12.0, 9.0, 6.0] ## Seconds between them.
const FLANKS: Array[float] = [0.0, 5.0, -5.0, 9.0, -9.0] ## Metres to each side a unit aims for.

const CAR_GAP: float = 3.25 ## Closest two cars' centres can be.
const BUMP_COOLDOWN: float = 0.6
const SPIN_OUT: float = 0.85 ## Seconds a unit spins after touching the player, per unit of mass over a car's.
const DEPLOY_NEAR: float = 45.0
const DEPLOY_FAR: float = 110.0
const DEPLOY_PATIENCE: float = 4.0 ## Seconds to wait for a spot the player can't see.
const LOST_DIST: float = 95.0
const LOST_TIME: float = 6.0

const SIGHT_AHEAD: float = 60.0 ## How far a unit sees in front of it...
const SIGHT_BEHIND: float = 20.0 ## ...and to the rear.
const SIGHT_ROADBLOCK: float = 45.0
const EYE_HEIGHT := Vector3(0.0, 1.3, 0.0)
const CONTACT_GRACE: float = 1.2 ## Units still know where the player is just after losing sight.
const EVADE_BASE: float = 5.0 ## Seconds hidden to drop a level...
const EVADE_PER_LEVEL: float = 0.5 ## ...plus this for each level.
const TIP_TIME: float = 12.0 ## At level 1, a witness gives the player away after this long.
const SEARCH_RADIUS: float = 75.0
const SEARCH_TIME: float = 9.0

var calm: bool = true ## No crime reported yet, so there are no police about.
var level: int = 0 ## 0 until then.
var units: Array[PatrolAI] = [] ## Cars in the chase. Shared by reference; never reassign.
var bumped: bool = false ## A unit rammed the player this tick.
var bump_speed: float = 0.0 ## Closing speed of that ram.
var bump_from: Vector3 = Vector3.ZERO ## From the player towards the unit that did it.
var close_units: int = 0 ## Units near enough to raise the bust meter.

var in_contact: bool = true ## Some unit can see the player, or just did.
var hidden_time: float = 0.0 ## Seconds since contact was lost, towards the next drop.
var peak_level: int = 0
var on_foot: bool = false ## The player node then stands for someone walking, so nothing rams it.
var heat: float = 0.0

var traffic: Array[Vector2] = [] ## Civilian cars, shared by Traffic.

var _last_score: float = 0.0
var _unseen_time: float = 0.0
var _last_known: Vector3 = Vector3.ZERO
var _search_time: Dictionary = {}

var _player: CarController
var _camera: Camera3D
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
	_camera = camera
	_colliders = colliders
	_walls = colliders.duplicate()
	_reserve.append(lead)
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
	while not units.is_empty():
		_stand_down(units[-1])
	for block in _roadblocks:
		block.clear()
	calm = true
	on_foot = false
	level = 0
	bumped = false
	close_units = 0
	_bump_timer = 0.0
	_deploy_wait = 0.0
	_roadblock_timer = 0.0
	_lost_time.clear()
	in_contact = false
	hidden_time = 0.0
	peak_level = 0
	heat = 0.0
	_last_score = 0.0
	_unseen_time = 0.0
	_last_known = _player.global_position
	_search_time.clear()
	for unit: PatrolAI in _reserve:
		unit.visible = false


## A crime was reported: one unit heads for where the player is now.
func report(score: float) -> void:
	if not calm:
		return
	calm = false
	level = 1
	peak_level = maxi(peak_level, 1)
	heat = 0.0
	_last_score = score
	_unseen_time = CONTACT_GRACE
	_last_known = _player.global_position
	if units.is_empty(): # Some may still be leaving after the player lost them.
		var spot: Vector3 = _pick_spot(false)
		if spot == Vector3.INF:
			spot = _pick_spot(true)
		if spot == Vector3.INF:
			spot = pick_getaway() # Always far away
		units.append(_reserve.pop_front())
		units[0].visible = true
		_place_unit(units[0], spot)
	var unit: PatrolAI = units[0]
	unit.search_point = _last_known
	unit.responding = true
	_search_time[unit] = 0.0
	called_out.emit()


## One tick of the chase. Returns the distance to the nearest unit.
func step(delta: float, score: float) -> float:
	if calm:
		_wind_down(delta)
		return INF
	_update_contact(delta)
	if in_contact:
		heat += maxf(0.0, score - _last_score)
	_last_score = score
	_update_level()
	if in_contact:
		_deploy_backup(delta)
	_retire_extra_units()
	_update_roadblocks(delta)
	for unit in units:
		_update_search(unit, delta)
		unit.arresting = on_foot
		unit.step_ai(delta)
	_separate_cars(delta)
	if in_contact:
		for unit in units.slice(1):
			_recall_if_lost(unit, delta)
	return nearest_distance()


## The player changed cars unseen, so the police are looking for the wrong one. Drops a
## level, or calls the chase off at level 1. Returns true if it is over.
func lose_trail() -> bool:
	hidden_time = 0.0
	if level > 1:
		_drop_level()
		return false
	calm = true
	level = 0
	heat = 0.0
	in_contact = false
	return true


## After the chase is called off, whoever is left drives about until out of sight.
func _wind_down(delta: float) -> void:
	bumped = false
	close_units = 0
	for block in _roadblocks:
		if block.active and is_hidden(block.global_position):
			block.clear()
	if units.is_empty():
		return
	for i in range(units.size() - 1, -1, -1):
		var unit: PatrolAI = units[i]
		if is_hidden(unit.global_position):
			_stand_down(unit)
			continue
		_update_search(unit, delta)
		unit.step_ai(delta)
	_separate_cars(delta)
	bumped = false


func _drop_level() -> void:
	level -= 1
	heat = LEVEL_SCORES[level - 1]
	hidden_time = 0.0
	level_dropped.emit(level)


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


## Seconds left until the level drops, if the player stays hidden.
func evade_left() -> float:
	return maxf(0.0, EVADE_BASE + EVADE_PER_LEVEL * level - hidden_time)


## Road spots at the edge of town, far from the player and clear of buses.
func pick_getaway() -> Vector3:
	var best: Array[Vector3] = []
	for spot in _spots:
		if maxf(absf(spot.x), absf(spot.z)) < CityBuilder.ROAD_CENTERS.back() or _flat_dist(spot, _player.global_position) < 100.0:
			continue
		var blocked: bool = false
		for wall in _walls:
			blocked = blocked or wall.grow(GetawayPoint.RADIUS + 1.0).has_point(spot)
		if not blocked:
			best.append(spot)
	return best[randi() % best.size()]


func _update_contact(delta: float) -> void:
	if bumped or _player_in_sight():
		_unseen_time = 0.0
	else:
		_unseen_time += delta
	in_contact = _unseen_time < CONTACT_GRACE
	if in_contact:
		hidden_time = 0.0
		_last_known = _player.global_position + _player.velocity * 0.8
		return
	hidden_time += delta
	if level > 1 and evade_left() <= 0.0:
		_drop_level()
	elif level == 1 and hidden_time >= TIP_TIME:
		hidden_time = 0.0
		_last_known = _player.global_position
		for unit in units:
			unit.search_point = _last_known
			unit.responding = true
			_search_time[unit] = 0.0
		tipped_off.emit()


func _player_in_sight() -> bool:
	for unit in units:
		var to: Vector3 = _player.global_position - unit.global_position
		var ahead: bool = Vector3(sin(unit.yaw), 0.0, cos(unit.yaw)).dot(to) > 0.0
		if to.length() < (SIGHT_AHEAD if ahead else SIGHT_BEHIND) and _has_line_of_sight(unit.global_position):
			return true
	for block in _roadblocks:
		if block.active and _flat_dist(block.global_position, _player.global_position) < SIGHT_ROADBLOCK and _has_line_of_sight(block.global_position):
			return true
	return false


func _has_line_of_sight(from: Vector3) -> bool:
	for wall in _walls:
		if wall.intersects_segment(from + EYE_HEIGHT, _player.global_position + EYE_HEIGHT) != null:
			return false
	return true


## Out of contact, units check the last known position, then fan out around it.
func _update_search(unit: PatrolAI, delta: float) -> void:
	if in_contact:
		unit.search_point = Vector3.INF
		unit.responding = false
		return
	_search_time[unit] = float(_search_time.get(unit, 0.0)) + delta
	if unit.search_point == Vector3.INF:
		unit.search_point = _last_known if unit == _nearest_to(_last_known) else _pick_search_spot()
	elif _search_time[unit] < SEARCH_TIME and _flat_dist(unit.global_position, unit.search_point) > 10.0:
		return
	else:
		unit.search_point = _pick_search_spot()
		unit.responding = false
	_search_time[unit] = 0.0


func _pick_search_spot() -> Vector3:
	var options: Array[Vector3] = []
	for spot in _spots:
		if _flat_dist(spot, _last_known) < SEARCH_RADIUS:
			options.append(spot)
	return options[randi() % options.size()] if not options.is_empty() else _last_known


func _nearest_to(pos: Vector3) -> PatrolAI:
	var best: PatrolAI = units[0]
	for unit in units:
		if _flat_dist(unit.global_position, pos) < _flat_dist(best.global_position, pos):
			best = unit
	return best


## After a level drop, surplus backup leaves once the player isn't looking.
func _retire_extra_units() -> void:
	if units.size() <= level:
		return
	for i in range(units.size() - 1, 0, -1):
		if is_hidden(units[i].global_position):
			_stand_down(units[i])
			return


func _update_level() -> void:
	var earned: int = 1
	for i in LEVEL_SCORES.size():
		if heat >= LEVEL_SCORES[i]:
			earned = i + 1
	if earned > level:
		level = earned
		peak_level = maxi(peak_level, level)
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
	if _lost_time[unit] < LOST_TIME or not is_hidden(unit.global_position):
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
		if allow_visible or is_hidden(spot):
			options.append(spot)
	return options[randi() % options.size()] if not options.is_empty() else Vector3.INF


func _update_roadblocks(delta: float) -> void:
	var standing: int = 0
	for block in _roadblocks:
		if not block.active:
			continue
		block.update_lights(delta)
		if not on_foot and block.hit_by(_player):
			_player.velocity *= pow(Roadblock.SMASH_SPEED_KEPT, 1.0 / _player.mass)
			barricade_smashed.emit()
		for unit in units:
			block.hit_by(unit)
		block.age += delta
		var dist: float = _flat_dist(block.global_position, _player.global_position)
		if dist > 55.0 and (block.age > 40.0 or not _is_ahead(block.global_position)) and is_hidden(block.global_position):
			block.clear()
		else:
			standing += 1

	if not in_contact or standing >= ROADBLOCKS[level - 1]:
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
		if directness > best_score and _is_clear(site["pos"], 16.0) and is_hidden(site["pos"]):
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
	for car in traffic:
		if car.distance_to(Vector2(pos.x, pos.z)) < 9.0:
			return false
	return true


func standing_roadblocks() -> Array[Vector3]:
	var spots: Array[Vector3] = []
	for block in _roadblocks:
		if block.active:
			spots.append(block.global_position)
	return spots


## Both ends of each roadblock.
func roadblock_lines() -> Array[PackedVector3Array]:
	var lines: Array[PackedVector3Array] = []
	for block in _roadblocks:
		if block.active:
			var across: Vector3 = block.global_basis.x * (Roadblock.CAR_OFFSET + Roadblock.CAR_BOX.x * 0.5)
			lines.append(PackedVector3Array([block.global_position - across, block.global_position + across]))
	return lines


## Patrol cars steer around everything in `cars`, which Traffic keeps up to date.
func watch_traffic(cars: Array[Vector2]) -> void:
	traffic = cars
	for unit: PatrolAI in units + _reserve:
		unit.traffic = cars


## Off screen, or behind a building.
func is_hidden(pos: Vector3) -> bool:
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
		var closing: float = (unit.velocity - _player.velocity).dot((_player.near_point(unit.global_position) - unit.global_position).normalized())
		if not on_foot and _push_apart(_player, unit, 4.5, 3.0) and _bump_timer <= 0.0:
			bump_speed = maxf(0.0, closing)
			bump_from = _player.near_point(unit.global_position).direction_to(unit.global_position)
			unit.dent(bump_speed + 4.0, -bump_from)
			if _player.mass > 1.2:
				unit.spin_out((_player.mass - 1.0) * SPIN_OUT, bump_from)
			_bump_timer = BUMP_COOLDOWN
			bumped = true
		if unit.spun_out <= 0.0 and _flat_dist(unit.global_position, _player.global_position) < 8.5:
			close_units += 1
	# A shove can end inside a wall.
	if not on_foot:
		_player.settle()
	for unit in units:
		unit.settle()


func _push_apart(a: CarController, b: CarController, kick_a: float, kick_b: float) -> bool:
	var gap: Vector3 = a.near_point(b.global_position) - b.global_position
	gap.y = 0.0
	var dist: float = gap.length()
	if dist >= CAR_GAP:
		return false
	var away: Vector3 = gap / dist if dist > 0.001 else Vector3.RIGHT
	var overlap: float = CAR_GAP - dist
	var share: float = b.mass / (a.mass + b.mass) # The lighter one gives way.
	a.global_position += away * overlap * share
	b.global_position -= away * overlap * (1.0 - share)
	a.velocity += away * kick_a * share * 2.0
	b.velocity -= away * kick_b * (1.0 - share) * 2.0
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
	for road: float in CityBuilder.ROAD_CENTERS.slice(1, -1):
		for along: float in CityBuilder.BLOCKS:
			_sites.append({"pos": Vector3(road, 0.0, along), "along_x": false})
			_sites.append({"pos": Vector3(along, 0.0, road), "along_x": true})


func _flat_dist(a: Vector3, b: Vector3) -> float:
	return Vector2(a.x - b.x, a.z - b.z).length()
