extends SceneTree

# Native inspection only. Never instantiates GameManager or accesses saves/audio.
func _initialize() -> void:
	call_deferred("_run")

func point(inst: Node3D, p: Vector3) -> Vector3:
	var raw: AABB = inst.get_meta("source_bounds")
	return inst.transform * (raw.position + raw.size * p)

func _run() -> void:
	var city := CityBuilder.new()
	root.add_child(city)
	city.build_city()
	var env := WorldEnvironment.new()
	env.environment = Environment.new()
	env.environment.background_mode = Environment.BG_COLOR
	env.environment.background_color = Color(.12, .16, .22)
	env.environment.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	env.environment.ambient_light_color = Color(.7, .8, 1)
	env.environment.ambient_light_energy = .8
	root.add_child(env)
	var sun := DirectionalLight3D.new()
	sun.rotation_degrees = Vector3(-55, -30, 0)
	sun.light_energy = 1.1
	sun.shadow_enabled = true
	root.add_child(sun)
	var camera := Camera3D.new()
	root.add_child(camera)
	camera.current = true
	var car := CarController.new()
	root.add_child(car)
	var garage: Node3D
	var gas: Node3D
	for node in city.get_children():
		if node.name.begins_with("auto_shop_") and garage == null:
			garage = node
		if node.name.begins_with("gas_") and gas == null:
			gas = node
	car.reset_pose(point(garage, Vector3(.59, 0, .61)), garage.rotation.y + PI)
	var views := [
		["garage-entrance", garage, Vector3(.6, .7, 1.8), Vector3(.5, .35, .6)],
		["garage-inside", garage, Vector3(.59, .3, .83), Vector3(.59, .3, .15)],
		["gas-forecourt", gas, Vector3(-.4, 1.1, 1.5), Vector3(.5, .25, .5)],
		["gas-clearance", gas, Vector3(.35, .3, 1.5), Vector3(.35, .3, .1)],
	]
	for view in views:
		if view[0] == "gas-forecourt":
			car.reset_pose(point(gas, Vector3(.35, 0, .64)), gas.rotation.y + PI)
		camera.position = point(view[1], view[2])
		camera.look_at(point(view[1], view[3]))
		for frame in 6:
			await process_frame
		await RenderingServer.frame_post_draw
		root.get_texture().get_image().save_png(ProjectSettings.globalize_path("res://../docs/city-rebuild/collision-" + view[0] + ".png"))
		print("CAPTURE collision-", view[0])
	# Actual chase-camera arm, including roof avoidance and its close-up lift.
	var chase := ChaseCamera.new()
	root.add_child(chase)
	chase.setup(car, null, city.colliders + city.barriers)
	chase.current = true
	for target in [["garage-chase", garage, Vector3(.595, 0, .56)], ["gas-chase", gas, Vector3(.35, 0, .71)]]:
		car.reset_pose(point(target[1], target[2]), target[1].rotation.y + PI)
		chase._follow_car(1, true)
		for frame in 6:
			await process_frame
		await RenderingServer.frame_post_draw
		root.get_texture().get_image().save_png(ProjectSettings.globalize_path("res://../docs/city-rebuild/collision-" + target[0] + ".png"))
		print("CAPTURE collision-", target[0])
	# The actual stealable bus in one of the larger perimeter garages.
	var traffic := Traffic.new()
	root.add_child(traffic)
	traffic._templates["bus"] = traffic._load_bus()
	var made := traffic._make_body("bus", Color.WHITE)
	var bus: Node3D = made["body"]
	root.add_child(bus)
	var outer: Node3D
	for inst in city.get_children():
		if inst.name.begins_with("auto_shop_") and maxf(absf(inst.position.x), absf(inst.position.z)) > 160:
			outer = inst
			break
	bus.position = point(outer, Vector3(.595, 0, .56))
	bus.position.y = 0
	bus.rotation.y = outer.rotation.y + PI
	car.visible = false
	camera.current = true
	camera.position = point(outer, Vector3(.7, .8, 1.7))
	camera.look_at(point(outer, Vector3(.5, .3, .6)))
	for frame in 6:
		await process_frame
	await RenderingServer.frame_post_draw
	root.get_texture().get_image().save_png(ProjectSettings.globalize_path("res://../docs/city-rebuild/collision-bus-garage.png"))
	print("CAPTURE collision-bus-garage")
	quit()
