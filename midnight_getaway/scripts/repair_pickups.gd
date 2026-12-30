extends Node3D
class_name RepairPickups

## Glowing repair crosses on the roads. Collecting one moves it somewhere else after a pause.

const COUNT: int = 2
const REPAIR: float = 35.0
const RADIUS: float = 3.4
const RESPAWN_TIME: float = 14.0
const MIN_PLAYER_DIST: float = 50.0
const COLOR := Color(0.3, 0.75, 1.0)

var _spots: Array[Vector3] = []
var _pickups: Array[Node3D] = []
var _timers: Array[float] = []
var _spin: float = 0.0


func setup(colliders: Array[AABB]) -> void:
	# Junctions and the outer road. The inner mid-blocks are left for roadblocks.
	var along: Array[float] = CityBuilder.ROAD_CENTERS.duplicate()
	along.append_array(CityBuilder.BLOCKS)
	var edge: float = CityBuilder.ROAD_CENTERS.back()
	for x in along:
		for z in along:
			var on_x_road: bool = CityBuilder.ROAD_CENTERS.has(z)
			var on_z_road: bool = CityBuilder.ROAD_CENTERS.has(x)
			var outer: bool = absf(x) == edge or absf(z) == edge
			var spot := Vector3(x, 0.0, z)
			if (on_x_road and on_z_road) or (outer and (on_x_road or on_z_road)):
				if not colliders.any(func(box: AABB) -> bool: return box.grow(RADIUS).has_point(spot)):
					_spots.append(spot)
	for _i in COUNT:
		var pickup: Node3D = _make_pickup()
		add_child(pickup)
		_pickups.append(pickup)
		_timers.append(0.0)


func reset(player_pos: Vector3) -> void:
	for pickup in _pickups:
		pickup.visible = false
	for i in _pickups.size():
		_place(i, player_pos)


## Returns true when the player collects one. `avoid` is kept clear (the getaway).
func step(delta: float, player_pos: Vector3, needs_repair: bool, avoid: Vector3) -> bool:
	_spin += delta
	var collected: bool = false
	for i in _pickups.size():
		var pickup: Node3D = _pickups[i]
		if not pickup.visible:
			_timers[i] -= delta
			if _timers[i] <= 0.0:
				_place(i, player_pos, avoid)
			continue
		pickup.get_child(0).rotation.y = _spin * 1.8
		pickup.get_child(0).position.y = 1.5 + sin(_spin * 2.4) * 0.2
		if needs_repair and _flat_dist(pickup.global_position, player_pos) < RADIUS:
			pickup.visible = false
			_timers[i] = RESPAWN_TIME
			collected = true
	return collected


## Closest repair on the map, or Vector3.INF if none is out.
func nearest(pos: Vector3) -> Vector3:
	var best: Vector3 = Vector3.INF
	for pickup in _pickups:
		if pickup.visible and (best == Vector3.INF or _flat_dist(pickup.global_position, pos) < _flat_dist(best, pos)):
			best = pickup.global_position
	return best


func _place(index: int, player_pos: Vector3, avoid: Vector3 = Vector3.INF) -> void:
	var options: Array[Vector3] = []
	for spot in _spots:
		if _flat_dist(spot, player_pos) < MIN_PLAYER_DIST:
			continue
		if avoid != Vector3.INF and _flat_dist(spot, avoid) < 15.0:
			continue
		# Spread the pickups around town.
		if _pickups.any(func(p: Node3D) -> bool: return p.visible and _flat_dist(p.global_position, spot) < 80.0):
			continue
		options.append(spot)
	if options.is_empty():
		_timers[index] = 1.0
		return
	_pickups[index].global_position = options[randi() % options.size()]
	_pickups[index].visible = true


func _make_pickup() -> Node3D:
	var root := Node3D.new()
	var cross := Node3D.new()
	root.add_child(cross)
	var solid := StandardMaterial3D.new()
	solid.albedo_color = COLOR
	solid.emission_enabled = true
	solid.emission = COLOR
	solid.emission_energy_multiplier = 1.6
	for size: Vector3 in [Vector3(1.7, 0.56, 0.5), Vector3(0.56, 1.7, 0.5)]:
		var bar := BoxMesh.new()
		bar.size = size
		bar.material = solid
		_add_mesh(cross, bar, 0.0)
	var glow := StandardMaterial3D.new()
	glow.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	glow.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	glow.albedo_color = Color(COLOR, 0.55)
	var ring := TorusMesh.new()
	ring.inner_radius = 1.9
	ring.outer_radius = 2.2
	ring.material = glow
	_add_mesh(root, ring, 0.1)
	return root


func _add_mesh(parent: Node3D, mesh: Mesh, height: float) -> void:
	var instance := MeshInstance3D.new()
	instance.mesh = mesh
	instance.position.y = height
	instance.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	parent.add_child(instance)


func _flat_dist(a: Vector3, b: Vector3) -> float:
	return Vector2(a.x - b.x, a.z - b.z).length()
