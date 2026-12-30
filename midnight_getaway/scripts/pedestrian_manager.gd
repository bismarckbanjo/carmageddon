extends Node3D
class_name PedestrianManager

## Spawns and updates wandering destructible pedestrians along city sidewalks/crosswalks,
## detects hits from both player & patrol cars, manages impact burst particles, ground splat
## decals, debris pooling/despawn timers, and combo scoring signals.

signal pedestrian_struck(points: int, combo: int, is_shatter: bool, by_player: bool)

const PED_PATHS := [
	"res://assets/pedestrians/ped_mechanic.glb",
	"res://assets/pedestrians/ped_farmer.glb",
	"res://assets/pedestrians/ped_white_tee.glb",
	"res://assets/pedestrians/ped_big_man.glb",
	"res://assets/pedestrians/ped_orange_hoodie.glb",
	"res://assets/pedestrians/ped_tourist.glb",
	"res://assets/pedestrians/ped_palm_shirt.glb",
	"res://assets/pedestrians/ped_navy_jacket.glb",
	"res://assets/pedestrians/ped_jumper.glb",
	"res://assets/pedestrians/ped_jeans.glb",
	"res://assets/pedestrians/ped_biker.glb",
	"res://assets/pedestrians/ped_skirt.glb",
	"res://assets/pedestrians/ped_hyper_real.glb",
	"res://assets/pedestrians/ped_walker.glb",
]

const TARGET_PED_COUNT: int = 94 ## Preserve density across 45 sidewalk loops (previously 44 on 21).
const MAX_DEBRIS_PARTS: int = 84
const MAX_DECALS: int = 30
const COMBO_WINDOW: float = 3.2
const ARENA_HALF: float = CityBuilder.ARENA_HALF
const HIT_RADIUS: float = 2.15
const PERSONAL_SPACE: float = 1.3
const HARMLESS_SPEED: float = 1.0 ## A parked car doesn't hurt anyone who walks into it.

var _rigs: Array[PedRig] = [] # One shared skinned mesh + skeleton layout per model
var _peds: Array[Pedestrian] = []
var _debris_entries: Array[Dictionary] = [] # { node: RigidBody3D, age: float }
var _decals: Array[Node3D] = []
var _debris_container: Node3D
var _fx_container: Node3D
var _combo: int = 0
var _combo_timer: float = 0.0
var _total_hits: int = 0 ## By the player only.
var _respawn_timer: float = 0.0

var nav: PedNav = null

var player_car: CarController = null ## Null while the player is on foot.
var walker: Node3D = null ## The player, while on foot.
var cop_cars: Array[PatrolAI] = [] ## Shared with PoliceManager.units

func _ready() -> void:
	_debris_container = Node3D.new()
	_debris_container.name = "DebrisContainer"
	add_child(_debris_container)

	_fx_container = Node3D.new()
	_fx_container.name = "FXContainer"
	add_child(_fx_container)

	_ensure_ground_collider()
	_load_ped_rigs()

## Call once the city exists; pedestrians spawn on the next respawn_all().
func setup_city(city: CityBuilder) -> void:
	nav = PedNav.new(city)
	# Raised pavement, so debris lands on it instead of sinking in.
	for pad in city.sidewalks:
		var center: Vector2 = pad.get_center()
		_add_static_box(Vector3(center.x, city.CURB_HEIGHT * 0.5, center.y), Vector3(pad.size.x, city.CURB_HEIGHT, pad.size.y))

func _ensure_ground_collider() -> void:
	_add_static_box(Vector3(0.0, -0.5, 0.0), Vector3(ARENA_HALF * 2.5, 1.0, ARENA_HALF * 2.5))

func _add_static_box(center: Vector3, size: Vector3) -> void:
	var body := StaticBody3D.new()
	var shape := CollisionShape3D.new()
	var box := BoxShape3D.new()
	box.size = size
	shape.shape = box
	body.add_child(shape)
	body.position = center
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

	if _rigs.is_empty() or nav == null:
		return
	for _i in range(TARGET_PED_COUNT):
		_spawn_one(false)

## A stretch of sidewalk to spawn on: { from, to, along (0..1), inset }.
func _pick_sidewalk(far_from_player: bool) -> Dictionary:
	var spot: Dictionary = {}
	for _attempt in range(16):
		var walk: Array[int] = nav.random_sidewalk()
		spot = {"from": walk[0], "to": walk[1], "along": randf_range(0.08, 0.92), "inset": randf_range(0.35, 1.1)}
		var player: Node3D = walker if walker != null else player_car
		if not far_from_player or player == null:
			break
		var pos: Vector3 = nav.corner_point(walk[0], spot["inset"]).lerp(nav.corner_point(walk[1], spot["inset"]), spot["along"])
		if Vector2(pos.x - player.global_position.x, pos.z - player.global_position.z).length() > 28.0:
			break
	return spot

func _spawn_one(far_from_player: bool) -> void:
	if _rigs.is_empty() or nav == null:
		return
	var ped := Pedestrian.new()
	var rig: PedRig = _rigs[randi() % _rigs.size()]
	_debris_container.add_child(ped)
	ped.setup(rig, nav, _pick_sidewalk(far_from_player), self)
	_peds.append(ped)

func _physics_process(delta: float) -> void:
	if _combo_timer > 0.0:
		_combo_timer -= delta
		if _combo_timer <= 0.0:
			_combo = 0

	# Collect active car positions
	var car_positions: Array[Vector3] = []
	if player_car != null:
		car_positions.append(player_car.global_position + player_car.nose() * player_car.extra_length)
	for cop in cop_cars:
		car_positions.append(cop.global_position)

	_spread_out()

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
				var near: Vector3 = player_car.near_point(ped.global_position)
				var dp: float = Vector2(ped.global_position.x - near.x, ped.global_position.z - near.z).length()
				if dp < HIT_RADIUS and player_car.velocity.length() > HARMLESS_SPEED:
					hit = ped.hit_by_car(near, player_car.velocity, true)
			for cop in cop_cars:
				if hit:
					break
				var dc: float = Vector2(ped.global_position.x - cop.global_position.x, ped.global_position.z - cop.global_position.z).length()
				if dc < HIT_RADIUS and cop.velocity.length() > HARMLESS_SPEED:
					hit = ped.hit_by_car(cop.global_position, cop.velocity, false)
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

## Nudges peds that are about to walk through each other apart.
func _spread_out() -> void:
	for ped in _peds:
		if is_instance_valid(ped):
			ped.crowd_push = Vector3.ZERO
	for a in _peds.size():
		if not is_instance_valid(_peds[a]) or not _peds[a].is_walking():
			continue
		for b in range(a + 1, _peds.size()):
			if not is_instance_valid(_peds[b]) or not _peds[b].is_walking():
				continue
			var gap: Vector3 = _peds[a].global_position - _peds[b].global_position
			gap.y = 0.0
			var dist_sq: float = gap.length_squared()
			if dist_sq > PERSONAL_SPACE * PERSONAL_SPACE:
				continue
			var dist: float = sqrt(dist_sq)
			var away: Vector3 = gap / dist if dist > 0.01 else Vector3.RIGHT
			var push: Vector3 = away * (1.0 - dist / PERSONAL_SPACE)
			_peds[a].crowd_push += push
			_peds[b].crowd_push -= push

func register_debris_parts(bodies: Array[RigidBody3D]) -> void:
	for b in bodies:
		_debris_entries.append({"node": b, "age": 0.0})
	# Cap live debris count cleanly
	while _debris_entries.size() > MAX_DEBRIS_PARTS:
		var old: Dictionary = _debris_entries.pop_front()
		if is_instance_valid(old["node"]):
			(old["node"] as Node).queue_free()

func on_pedestrian_hit(pos: Vector3, is_shatter: bool, by_player: bool, _impact_speed: float) -> void:
	if by_player:
		_total_hits += 1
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
	var particles: CPUParticles3D = _make_burst(is_shatter)
	_fx_container.add_child(particles)
	particles.global_position = Vector3(pos.x, 0.9, pos.z)

	# Auto-free burst after lifetime
	get_tree().create_timer(1.2, false).timeout.connect(func() -> void:
		if is_instance_valid(particles):
			particles.queue_free()
	)

func _make_burst(is_shatter: bool) -> CPUParticles3D:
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
	return particles

func _spawn_ground_decal(pos: Vector3) -> void:
	var decal: MeshInstance3D = _make_decal()
	_fx_container.add_child(decal)
	decal.global_position = Vector3(pos.x, nav.ground_height(pos) + 0.025, pos.z)
	_decals.append(decal)

	while _decals.size() > MAX_DECALS:
		var old: Node3D = _decals.pop_front()
		if is_instance_valid(old):
			old.queue_free()

func _make_decal() -> MeshInstance3D:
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
	return decal

## One of everything that only appears when someone is hit, for ShaderWarmup.
func sample_effects() -> Array[Node3D]:
	var samples: Array[Node3D] = [_make_burst(true), _make_burst(false), _make_decal()]
	for rig in _rigs:
		samples.append(rig.create_skeleton())
		for piece in rig.pieces:
			samples.append(rig.create_skeleton(piece["mesh"]))
	return samples

## Where people are, for drivers to watch out for.
func positions() -> Array[Vector3]:
	var spots: Array[Vector3] = []
	for ped in _peds:
		if is_instance_valid(ped) and ped.is_walking():
			spots.append(ped.global_position)
	return spots

## A driver pulled out of their car, who runs for it.
func eject_driver(pos: Vector3, away: Vector3) -> void:
	if _rigs.is_empty():
		return
	var ped := Pedestrian.new()
	_debris_container.add_child(ped)
	ped.setup(_rigs[randi() % _rigs.size()], nav, _pick_sidewalk(false), self)
	ped.global_position = nav.push_out(pos)
	ped.global_position.y = nav.ground_height(pos)
	ped.rotation.y = atan2(away.x, away.z)
	ped.walk_dir = away
	ped.move_speed = Pedestrian.FLEE_SPEED * 0.5
	ped.state = Pedestrian.State.FLEEING
	_peds.append(ped)

## A car knocked out of control hits anyone in its way. It counts for the player.
func strike(pos: Vector3, reach: float, velocity: Vector3) -> void:
	for ped in _peds:
		if is_instance_valid(ped) and ped.is_walking() and Vector2(ped.global_position.x - pos.x, ped.global_position.z - pos.z).length() < reach:
			ped.hit_by_car(pos, velocity, true)

func get_total_hits() -> int:
	return _total_hits
