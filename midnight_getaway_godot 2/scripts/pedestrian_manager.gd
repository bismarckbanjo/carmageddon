extends Node3D
class_name PedestrianManager

## Spawns and updates wandering destructible pedestrians along city sidewalks/crosswalks,
## detects hits from both player & patrol cars, manages impact burst particles, ground splat
## decals, debris pooling/despawn timers, and combo scoring signals.

signal pedestrian_struck(points: int, combo: int, is_shatter: bool, by_player: bool)

const PED_PATHS := [
	"res://assets/pedestrians/ped_tram_driver.glb",
	"res://assets/pedestrians/ped_hyper_real.glb",
	"res://assets/pedestrians/ped_casual_a.glb",
	"res://assets/pedestrians/ped_walker.glb",
	"res://assets/pedestrians/ped_jacket.glb",
	"res://assets/pedestrians/ped_frightened.glb",
	"res://assets/pedestrians/ped_common.glb",
	"res://assets/pedestrians/ped_player.glb",
]

const TARGET_PED_COUNT: int = 32
const MAX_DEBRIS_PARTS: int = 84
const MAX_DECALS: int = 30
const COMBO_WINDOW: float = 3.2
const ARENA_HALF: float = 126.0
const HIT_RADIUS: float = 2.15

var _rigs: Array[PedRig] = [] # One shared skinned mesh + skeleton layout per model
var _peds: Array[Pedestrian] = []
var _debris_entries: Array[Dictionary] = [] # { node: RigidBody3D, age: float }
var _decals: Array[Node3D] = []
var _debris_container: Node3D
var _fx_container: Node3D
var _combo: int = 0
var _combo_timer: float = 0.0
var _total_hits: int = 0
var _respawn_timer: float = 0.0

var player_car: CarController = null
var cop_car: CarController = null

func _ready() -> void:
	_debris_container = Node3D.new()
	_debris_container.name = "DebrisContainer"
	add_child(_debris_container)

	_fx_container = Node3D.new()
	_fx_container.name = "FXContainer"
	add_child(_fx_container)

	_ensure_ground_collider()
	_load_ped_rigs()
	respawn_all()

func _ensure_ground_collider() -> void:
	var body := StaticBody3D.new()
	body.name = "GroundCollider"
	var shape := CollisionShape3D.new()
	var box := BoxShape3D.new()
	box.size = Vector3(ARENA_HALF * 2.5, 1.0, ARENA_HALF * 2.5)
	shape.shape = box
	shape.position = Vector3(0.0, -0.5, 0.0)
	body.add_child(shape)
	add_child(body)

func _load_ped_rigs() -> void:
	for p in PED_PATHS:
		var ps := load(p) as PackedScene
		var rig: PedRig = PedRig.build(ps) if ps != null else null
		if rig != null:
			_rigs.append(rig)
		else:
			push_warning("PedestrianManager: Could not load %s" % p)

func respawn_all() -> void:
	for p in _peds:
		if is_instance_valid(p):
			p.queue_free()
	_peds.clear()
	for d in _debris_entries:
		if is_instance_valid(d["node"]):
			(d["node"] as Node).queue_free()
	_debris_entries.clear()
	for dec in _decals:
		if is_instance_valid(dec):
			dec.queue_free()
	_decals.clear()
	_combo = 0
	_combo_timer = 0.0
	_total_hits = 0

	if _rigs.is_empty():
		return
	for _i in range(TARGET_PED_COUNT):
		_spawn_one(false)

func _pick_spawn_position(far_from_player: bool) -> Vector3:
	var road_coords := [-90.0, -30.0, 30.0, 90.0]
	for _attempt in range(16):
		var along_x: bool = randf() > 0.5
		var road: float = road_coords[randi() % road_coords.size()]
		var side: float = -1.0 if randf() < 0.5 else 1.0
		var offset: float = randf_range(5.5, 11.5) * side
		var along: float = randf_range(-ARENA_HALF + 14.0, ARENA_HALF - 14.0)
		var pos := Vector3(along, 0.0, road + offset) if along_x else Vector3(road + offset, 0.0, along)
		if far_from_player and player_car != null:
			var d: float = Vector2(pos.x - player_car.global_position.x, pos.z - player_car.global_position.z).length()
			if d < 28.0:
				continue
		return pos
	return Vector3(30.0, 0.0, 38.0)

func _spawn_one(far_from_player: bool) -> void:
	if _rigs.is_empty():
		return
	var ped := Pedestrian.new()
	var rig: PedRig = _rigs[randi() % _rigs.size()]
	_debris_container.add_child(ped)
	ped.setup(rig, _pick_spawn_position(far_from_player), self)
	_peds.append(ped)

func _physics_process(delta: float) -> void:
	if _combo_timer > 0.0:
		_combo_timer -= delta
		if _combo_timer <= 0.0:
			_combo = 0

	# Collect active car positions
	var car_positions: Array[Vector3] = []
	if player_car != null:
		car_positions.append(player_car.global_position)
	if cop_car != null:
		car_positions.append(cop_car.global_position)

	# Update pedestrians & check collisions against player & patrol car
	var i: int = _peds.size() - 1
	while i >= 0:
		var ped: Pedestrian = _peds[i]
		if not is_instance_valid(ped):
			_peds.remove_at(i)
			i -= 1
			continue

		ped.update_pedestrian(delta, car_positions, ARENA_HALF)

		if ped.state == Pedestrian.State.STROLLING or ped.state == Pedestrian.State.FLEEING:
			var hit: bool = false
			if player_car != null:
				var dp: float = Vector2(ped.global_position.x - player_car.global_position.x, ped.global_position.z - player_car.global_position.z).length()
				if dp < HIT_RADIUS:
					hit = ped.hit_by_car(player_car.global_position, player_car.velocity, true)
			if not hit and cop_car != null:
				var dc: float = Vector2(ped.global_position.x - cop_car.global_position.x, ped.global_position.z - cop_car.global_position.z).length()
				if dc < HIT_RADIUS:
					ped.hit_by_car(cop_car.global_position, cop_car.velocity, false)
		i -= 1

	# Clean up aged detached debris parts (rock-solid framerate during pileups)
	var j: int = _debris_entries.size() - 1
	while j >= 0:
		var entry: Dictionary = _debris_entries[j]
		entry["age"] = float(entry["age"]) + delta
		var b: Node = entry["node"]
		if not is_instance_valid(b) or float(entry["age"]) > 9.0:
			if is_instance_valid(b):
				b.queue_free()
			_debris_entries.remove_at(j)
		j -= 1

	# Replenish pedestrians gradually so streets stay lively
	_respawn_timer += delta
	if _respawn_timer > 1.5 and _peds.size() < TARGET_PED_COUNT:
		_respawn_timer = 0.0
		_spawn_one(true)

func register_debris_parts(bodies: Array[RigidBody3D]) -> void:
	for b in bodies:
		_debris_entries.append({"node": b, "age": 0.0})
	# Cap live debris count cleanly
	while _debris_entries.size() > MAX_DEBRIS_PARTS:
		var old: Dictionary = _debris_entries.pop_front()
		if is_instance_valid(old["node"]):
			(old["node"] as Node).queue_free()

func on_pedestrian_hit(pos: Vector3, is_shatter: bool, by_player: bool, _impact_speed: float) -> void:
	_total_hits += 1
	if by_player:
		_combo = _combo + 1 if _combo_timer > 0.0 else 1
		_combo_timer = COMBO_WINDOW
	var mult: int = maxi(1, _combo) if by_player else 1
	var base_pts: int = 250 if is_shatter else 100
	var pts: int = base_pts * mult

	_spawn_impact_burst(pos, is_shatter)
	if is_shatter:
		_spawn_ground_decal(pos)
	pedestrian_struck.emit(pts, _combo, is_shatter, by_player)

func _spawn_impact_burst(pos: Vector3, is_shatter: bool) -> void:
	var particles := CPUParticles3D.new()
	particles.emitting = true
	particles.one_shot = true
	particles.explosiveness = 0.92
	particles.amount = 24 if is_shatter else 10
	particles.lifetime = 0.65
	particles.spread = 180.0
	particles.initial_velocity_min = 4.0
	particles.initial_velocity_max = 12.0 if is_shatter else 7.0
	particles.gravity = Vector3(0.0, -18.0, 0.0)

	var mesh := BoxMesh.new()
	mesh.size = Vector3(0.18, 0.18, 0.18) if is_shatter else Vector3(0.14, 0.14, 0.14)
	var mat := StandardMaterial3D.new()
	mat.albedo_color = Color(0.95, 0.22, 0.18) if is_shatter else Color(0.98, 0.85, 0.45)
	mat.emission_enabled = true
	mat.emission = mat.albedo_color
	mat.emission_energy_multiplier = 1.6
	mesh.material = mat
	particles.mesh = mesh

	_fx_container.add_child(particles)
	particles.global_position = Vector3(pos.x, 0.9, pos.z)

	# Auto-free burst after lifetime
	get_tree().create_timer(1.2).timeout.connect(func() -> void:
		if is_instance_valid(particles):
			particles.queue_free()
	)

func _spawn_ground_decal(pos: Vector3) -> void:
	var decal := MeshInstance3D.new()
	var disc := CylinderMesh.new()
	disc.top_radius = randf_range(0.95, 1.55)
	disc.bottom_radius = disc.top_radius
	disc.height = 0.02
	disc.radial_segments = 10
	var mat := StandardMaterial3D.new()
	mat.albedo_color = Color(0.58, 0.05, 0.07, 0.72)
	mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	mat.roughness = 0.35
	disc.material = mat
	decal.mesh = disc
	_fx_container.add_child(decal)
	decal.global_position = Vector3(pos.x, 0.025, pos.z)
	_decals.append(decal)

	while _decals.size() > MAX_DECALS:
		var old: Node3D = _decals.pop_front()
		if is_instance_valid(old):
			old.queue_free()

func get_total_hits() -> int:
	return _total_hits
