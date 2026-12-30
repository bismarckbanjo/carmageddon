extends SceneTree

# Standalone visual check: no game manager, audio, save access, or gameplay mutation.
func _initialize() -> void:
	call_deferred("_run")

func _run() -> void:
	var world := Node3D.new()
	root.add_child(world)
	var city := CityBuilder.new()
	world.add_child(city)
	city.build_city()
	var environment := WorldEnvironment.new()
	var settings := Environment.new()
	settings.background_mode = Environment.BG_COLOR
	settings.background_color = Color(0.09, 0.12, 0.18)
	settings.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	settings.ambient_light_color = Color(0.65, 0.73, 0.85)
	settings.ambient_light_energy = 0.8
	environment.environment = settings
	world.add_child(environment)
	var sun := DirectionalLight3D.new()
	sun.rotation_degrees = Vector3(-45, -35, 0)
	sun.light_energy = 1.1
	sun.shadow_enabled = true
	world.add_child(sun)
	var camera := Camera3D.new()
	camera.far = 1000.0
	world.add_child(camera)
	camera.current = true
	var views := [
		["overview", Vector3(265, 300, 265), Vector3.ZERO],
		["residential", Vector3(-90, 5, -143), Vector3(-65, 12, -110)],
		["downtown", Vector3(30, 5, -18), Vector3(0, 15, 0)],
		["industrial", Vector3(-150, 5, 90), Vector3(-119, 5, 120)],
		["night-downtown", Vector3(30, 5, -18), Vector3(0, 15, 0), true],
		["night-residential", Vector3(-90, 5, -143), Vector3(-65, 12, -110), true],
	]
	for view in views:
		if view.size() == 4:
			# Read lighting resources without instantiating any gameplay scripts.
			var packed: PackedScene = load("res://scenes/main.tscn")
			var state: SceneState = packed.get_state()
			for node in state.get_node_count():
				for prop in state.get_node_property_count(node):
					var key: StringName = state.get_node_property_name(node, prop)
					var value: Variant = state.get_node_property_value(node, prop)
					if state.get_node_name(node) == "WorldEnvironment" and key == "environment":
						environment.environment = value.duplicate()
					elif state.get_node_name(node) == "MoonLight" and key in ["transform", "light_color", "light_energy"]:
						sun.set(key, value)
		for mesh: MeshInstance3D in city.find_children("*", "MeshInstance3D", true, false):
			if mesh.visibility_range_end > 0.0:
				mesh.set_meta("review_range", mesh.visibility_range_end)
			if view[0] == "overview":
				mesh.visibility_range_end = 0.0
			elif mesh.has_meta("review_range"):
				mesh.visibility_range_end = mesh.get_meta("review_range")
		camera.position = view[1]
		camera.look_at(view[2])
		for frame in 8:
			await process_frame
		await RenderingServer.frame_post_draw
		var path: String = ProjectSettings.globalize_path("res://../docs/city-rebuild/" + view[0] + ".png")
		root.get_texture().get_image().save_png(path)
		print("CAPTURE ", view[0], " draws=", Performance.get_monitor(Performance.RENDER_TOTAL_DRAW_CALLS_IN_FRAME), " primitives=", Performance.get_monitor(Performance.RENDER_TOTAL_PRIMITIVES_IN_FRAME))
	quit()
