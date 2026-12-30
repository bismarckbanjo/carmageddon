extends SceneTree

var failures: int = 0
var checks: int = 0
var city: CityBuilder
var car: CarController
var walls: Array[AABB]

func _initialize() -> void:
	call_deferred("_run")

func check(label: String, ok: bool) -> void:
	checks += 1
	print(("pass  " if ok else "FAIL  ") + label)
	if not ok:
		failures += 1

func point(inst: Node3D, p: Vector3) -> Vector3:
	var raw: AABB = inst.get_meta("source_bounds")
	return inst.transform * (raw.position + raw.size * p)

func flat(p: Vector3) -> Vector3:
	return Vector3(p.x, 0, p.z)

# Sweep the actual controller, not just a centre-point clearance query.
func traverse(from: Vector3, to: Vector3, reverse: bool = false) -> bool:
	from = flat(from)
	to = flat(to)
	var direction := (to - from).normalized()
	car.reset_pose(from, atan2(direction.x, direction.z) + (PI if reverse else 0.0))
	var steps: int = ceili(from.distance_to(to) / .08)
	for i in steps:
		var expected := from.lerp(to, float(i + 1) / steps)
		car.position += direction * (from.distance_to(to) / steps)
		car.settle()
		if car.position.distance_to(expected) > .025:
			return false
	return true

func _run() -> void:
	city = CityBuilder.new()
	root.add_child(city)
	walls = city.build_city()
	car = CarController.new()
	root.add_child(car)
	car.colliders = walls
	var traffic := Traffic.new()
	root.add_child(traffic)
	traffic._make_materials()
	var sizes: Dictionary = {"convertible": Vector3(2, 1.6, 5.1)}
	for kind: String in Traffic.FLEET:
		traffic._templates[kind] = traffic._load_bus() if kind == "bus" else traffic._load_car(kind)
		var made := traffic._make_body(kind, Color.WHITE)
		sizes[kind] = made["size"]
		made["body"].free()
		print("SIZE ", kind, " ", sizes[kind])
	var garages: Array[Node3D] = []
	var stations: Array[Node3D] = []
	for inst in city.get_children():
		if inst.name.begins_with("auto_shop_"):
			garages.append(inst)
		if inst.name.begins_with("gas_"):
			stations.append(inst)
	check("all seven garages and seven gas stations use profiles", garages.size() == 7 and stations.size() == 7)
	for kind: String in sizes:
		var size: Vector3 = sizes[kind]
		car.fit(Vector2(size.x, size.z) * .5, size.y)
		var bays_clear: bool = true
		var blocked_by_roof: bool = true
		var admitted: int = 0
		var denied: int = 0
		for garage in garages:
			var roof: AABB = garage.get_meta("collision_boxes")[-1]
			var raw: AABB = garage.get_meta("source_bounds")
			var depth: float = raw.size.z * garage.scale.z * (.935 - .22)
			var width: float = raw.size.x * garage.scale.x * .2
			for x in [.345, .595]:
				var start := point(garage, Vector3(x, 0, 1.55))
				var finish := point(garage, Vector3(x, 0, .56))
				if size.y + CityBuilder.CURB_HEIGHT < roof.position.y and size.z < depth and size.x < width:
					admitted += 1
					bays_clear = traverse(start, finish) and traverse(finish, start, true) and bays_clear
				else:
					denied += 1
					blocked_by_roof = not traverse(start, finish) and blocked_by_roof
		check(kind + " enters and reverses out of fitting garage bays (%d)" % admitted, bays_clear and admitted > 0)
		if denied:
			check(kind + " stopped by insufficient garage clearance (%d)" % denied, blocked_by_roof)
		var forecourts_clear: bool = true
		var forecourt_denials: bool = true
		var small_stations: int = 0
		for station in stations:
			# Open lane beside the canopy, past the price sign, clear of pumps.
			var canopy: AABB = station.get_meta("collision_boxes")[2]
			var raw: AABB = station.get_meta("source_bounds")
			var overlaps_canopy: bool = size.x * .5 > raw.size.x * station.scale.x * (.445 - .35)
			var can_enter: bool = traverse(point(station, Vector3(.35, 0, 1.65)), point(station, Vector3(.35, 0, .71)))
			if overlaps_canopy and size.y + CityBuilder.CURB_HEIGHT >= canopy.position.y:
				small_stations += 1
				forecourt_denials = not can_enter and forecourt_denials
			else:
				forecourts_clear = can_enter and forecourts_clear
		check(kind + " enters gas forecourts with sufficient clearance", forecourts_clear)
		if small_stations:
			check(kind + " stopped at low gas canopies (%d)" % small_stations, forecourt_denials)
	var garage := garages[0]
	var station := stations[0]
	car.fit(Vector2(1, 2.55))
	for target in [["closed garage door", garage, .12], ["garage pier", garage, .465], ["garage office wall", garage, .82]]:
		check(target[0] + " remains solid", not traverse(point(target[1], Vector3(target[2], 0, 1.6)), point(target[1], Vector3(target[2], 0, .55))))
	check("gas pump island remains solid", not traverse(point(station, Vector3(.59, 0, 1.5)), point(station, Vector3(.59, 0, .7))))
	check("gas shop remains solid", not traverse(point(station, Vector3(.4, 0, .65)), point(station, Vector3(.4, 0, .15))))
	# Full width and length, angled corners, exact-centre escape and fast thin poles.
	car.colliders = [AABB(Vector3(-.1, 0, 0), Vector3(.2, 5, .2))]
	car.reset_pose(Vector3(0, 0, -4), 0)
	car.velocity = Vector3(0, 0, 80)
	car.step_drive(.1, 0, 0, false, 80)
	check("high-speed movement cannot tunnel through thin post", car.position.z < -2.5 and car.last_hit_strength > 0)
	var box := AABB(Vector3(-1, 0, -1), Vector3(2, 5, 2))
	check("exact-centre overlap has a finite escape", CityCollision.push_out(Vector3.ZERO, 0, Vector2(1, 2.55), 1.6, box).length() > 1)
	check("rotated front corner hits solid obstacle", CityCollision.push_out(Vector3(2.4, 0, 2.4), PI / 4, Vector2(1, 2.55), 1.6, box) != Vector3.ZERO)
	car.colliders = [AABB(Vector3(-.1, 0, -5), Vector3(.2, 6, 10))]
	car.reset_pose(Vector3(1.12, 0, -10), 0)
	car.velocity = Vector3(0, 0, 10)
	for i in 120:
		car.step_drive(1.0 / 60, .3, 0, false)
	check("close parallel wall pass does not snag", car.position.z > 2 and absf(car.position.x - 1.12) < .001)
	car.colliders = walls
	# Curbs stay traversable; an actual throttle-driven approach crosses one into a bay.
	car.reset_pose(flat(point(garage, Vector3(.595, 0, 1.6))), garage.rotation.y + PI)
	for tick in 200:
		car.step_drive(1.0 / 60, .25, 0, false, 4)
	var local_car: Vector3 = garage.transform.affine_inverse() * car.position
	var raw_garage: AABB = garage.get_meta("source_bounds")
	check("throttle-driven car crosses curb into open bay", (local_car.z - raw_garage.position.z) / raw_garage.size.z < .85)
	var forecourt_start := point(station, Vector3(.1, 0, .40))
	var forecourt_end := point(station, Vector3(1.1, 0, .40))
	check("car can cross gas forecourt between shop and pumps", traverse(forecourt_start, forecourt_end))
	var post := city.lamp_posts[0]
	check("lamp pole remains solid", not traverse(Vector3(post.x, 0, post.y - 4), Vector3(post.x, 0, post.y)))
	# Height-aware pole heads do not become floor-to-ceiling invisible walls.
	var sign_inst: Node3D
	for inst in city.get_children():
		if inst.name.begins_with("signal_"):
			sign_inst = inst
			break
	var head: AABB = sign_inst.get_meta("collision_boxes")[-1]
	check("traffic signal head is elevated", head.position.y > 3)
	check("car clears elevated signal head", CityCollision.push_out(flat(head.get_center()), 0, Vector2(.1, .1), 1.6, head) == Vector3.ZERO)
	check("bus hits elevated signal head", CityCollision.push_out(flat(head.get_center()), 0, Vector2(.1, .1), 3.4, head) != Vector3.ZERO)
	var nav := PedNav.new(city)
	var inside := flat(point(garage, Vector3(.59, 0, .6)))
	check("pedestrians are not blocked by garage roof", nav.push_out(inside).distance_to(inside) < .01)
	var pump := flat(point(station, Vector3(.59, 0, .7)))
	check("pedestrians avoid pump island", nav.push_out(pump).distance_to(pump) > .1)
	var camera := ChaseCamera.new()
	root.add_child(camera)
	camera.setup(car, null, walls)
	var anchor := inside + Vector3.UP * 1.6
	camera._place(anchor, anchor + Vector3(0, 6, 0), 1)
	var camera_clear: bool = true
	for obstacle in camera._obstacles:
		if obstacle.has_point(camera.position):
			camera_clear = false
	check("camera rise stays below garage roof", camera_clear and camera.position.y < anchor.y + 3)
	var police := PoliceManager.new()
	root.add_child(police)
	police._player = car
	police._walls = walls
	car.position = inside
	var outside := flat(point(garage, Vector3(.59, 0, 1.3)))
	var blocked := flat(point(garage, Vector3(.82, 0, .6)))
	check("sight line through open garage bay", police._has_line_of_sight(outside))
	car.position = blocked
	check("sight line blocked by office wall", not police._has_line_of_sight(flat(point(garage, Vector3(.82, 0, 1.3)))))
	var cop := PatrolAI.new()
	root.add_child(cop)
	cop.colliders = walls
	cop.position = outside
	check("police navigation accepts open bay", cop._way_clear(inside))
	check("police feelers ignore roof above open bay", not cop._point_hits_obstacle(inside.x, inside.z, cop.wall_half.x))
	cop.position = flat(point(garage, Vector3(.465, 0, 1.3)))
	check("police navigation rejects central pier", not cop._way_clear(flat(point(garage, Vector3(.465, 0, .6)))))
	var wreck := TrafficCar.new()
	root.add_child(wreck)
	wreck.wall_half = Vector2(1, 2.55)
	wreck.position = inside
	wreck.yaw = garage.rotation.y
	traffic._walls = walls
	traffic._hit_walls(wreck)
	check("traffic wreck is not expelled by garage roof", wreck.position.distance_to(inside) < .01)
	traffic._walls = [AABB(Vector3(-.1, 0, 0), Vector3(.2, 5, .2))]
	wreck.position = Vector3(0, 0, 4)
	wreck.yaw = 0
	wreck.velocity = Vector3(0, 0, 60)
	traffic._hit_walls(wreck, Vector3(0, 0, -4), 0)
	check("sliding traffic cannot tunnel through thin post", wreck.position.z < -2.5 and wreck.velocity.z < 0)
	# Physics raycasts must agree with the custom world boxes.
	await physics_frame
	await physics_frame
	var query := PhysicsRayQueryParameters3D.create(outside + Vector3.UP * 1.5, inside + Vector3.UP * 1.5)
	check("native physics ray passes through bay", city.get_world_3d().direct_space_state.intersect_ray(query).is_empty())
	query = PhysicsRayQueryParameters3D.create(flat(point(station, Vector3(.59, 0, 1.3))) + Vector3.UP, pump + Vector3.UP)
	check("native physics ray hits pump", not city.get_world_3d().direct_space_state.intersect_ray(query).is_empty())
	print("COLLISION CHECKS %s %d/%d" % ["PASSED" if failures == 0 else "FAILED", checks - failures, checks])
	quit(1 if failures else 0)
