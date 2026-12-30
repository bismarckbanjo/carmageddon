extends SceneTree

var failures: int = 0

func _initialize() -> void:
	call_deferred("_run")

func check(label: String, ok: bool) -> void:
	print(("pass  " if ok else "FAIL  ") + label)
	if not ok:
		failures += 1

func _run() -> void:
	var city := CityBuilder.new()
	root.add_child(city)
	var walls := city.build_city()
	check("25 populated blocks", CityBuilder.DOWNTOWN.size() == 25)
	check("372m playable width", CityBuilder.ARENA_HALF == 186.0)
	check("all 19 model templates loaded", city._templates.size() == 19)
	check("45 connected pedestrian block walks", city.walks.size() == 45)
	# Every avenue, both lane centres, every metre. New props must not block traffic.
	var blocked: Array[Vector3] = []
	for road in CityBuilder.ROAD_CENTERS:
		for lane in [-4.0, 4.0]:
			for along in range(-150, 151):
				for point in [Vector3(road + lane, 0.7, along), Vector3(along, 0.7, road + lane)]:
					for wall in walls:
						if wall.grow(1.1).has_point(point):
							blocked.append(point)
	check("all traffic lanes clear for vehicle width", blocked.is_empty())
	if not blocked.is_empty():
		print("Blocked lane example: ", blocked[0])
	var traffic := Traffic.new()
	check("traffic can route into northeast expansion", Vector2i(5, 5) in traffic._exits(Vector2i(3, 5), Vector2i(4, 5)))
	check("traffic stays within expanded grid", traffic._exits(Vector2i(4, 5), Vector2i(5, 5)) == [Vector2i(5, 4)])
	traffic.free()
	var repairs := RepairPickups.new()
	root.add_child(repairs)
	repairs.setup(walls)
	check("repairs reach new outer avenues", repairs._spots.any(func(p: Vector3) -> bool: return absf(p.x) == 150.0 or absf(p.z) == 150.0))
	var nav := PedNav.new(city)
	check("pedestrian navigation includes expansion", nav._walks.size() == 45)
	var visited: Dictionary = {0: true}
	var pending: Array[int] = [0]
	while not pending.is_empty():
		var at: int = pending.pop_back()
		for neighbor in nav._links[at]:
			if not visited.has(neighbor):
				visited[neighbor] = true
				pending.append(neighbor)
	check("all 180 sidewalk corners reachable", visited.size() == 180)
	var car := CarController.new()
	check("vehicle boundary follows expanded city", car.arena_half == CityBuilder.ARENA_HALF)
	car.free()
	check("crowd boundary follows expanded city", PedestrianManager.ARENA_HALF == CityBuilder.ARENA_HALF)
	print("CITY CHECKS " + ("PASSED" if failures == 0 else "FAILED"))
	quit(1 if failures else 0)
