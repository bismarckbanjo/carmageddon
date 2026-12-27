extends Node

## Plays the real game with no window: checks the rules one by one, then lets a simple bot
## drive for a while. Run it with run_tests.sh, which also fails on any script error.

const BOT_TIME: float = 200.0 ## Game seconds, not real ones.
const LOOK_AHEAD: float = 14.0

var game: Node
var failed: int = 0
var checks: int = 0
var bot_on: bool = false
var bot_time: float = 0.0
var runs_ended: int = 0
var peak_level: int = 0
var top_speed: float = 0.0
var lost: String = "" ## First sign of the player ending up somewhere impossible.


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	seed(7)
	game = load("res://scenes/main.tscn").instantiate()
	game.process_mode = Node.PROCESS_MODE_PAUSABLE
	add_child(game)
	await _wait(0.5)
	await _check_restart()
	await _check_stealing()
	await _check_hits()
	await _check_camera()
	await _check_minimap()
	await _check_music()
	await _check_game_over()
	await _check_bot()
	await _check_vehicles()
	print("%s  %d of %d checks" % ["ALL PASSED" if failed == 0 else "FAILED", checks - failed, checks])
	get_tree().quit(1 if failed > 0 else 0)


func _check(what: String, ok: bool) -> void:
	checks += 1
	if not ok:
		failed += 1
	print("%s  %s" % ["pass" if ok else "FAIL", what])


func _wait(seconds: float) -> void:
	await get_tree().create_timer(seconds, true, false, true).timeout


func _key(code: Key, down: bool) -> void:
	var event := InputEventKey.new()
	event.physical_keycode = code
	event.keycode = code
	event.pressed = down
	Input.parse_input_event(event)


func _press(code: Key, seconds: float) -> void:
	_key(code, true)
	await _wait(seconds)
	_key(code, false)
	await _wait(0.1)


func _check_restart() -> void:
	await _press(KEY_R, 0.1)
	_check("tapping R on the menu starts a run", game.game_state == "playing")
	game.score = 777.0
	await _press(KEY_R, 0.3)
	_check("tapping R during a run does nothing", game.score == 777.0)
	await _press(KEY_R, 1.1)
	_check("holding R restarts", game.score == 0.0 and game.game_state == "playing")
	game.score = 777.0
	await _press(KEY_ESCAPE, 0.1)
	_check("Esc pauses", get_tree().paused)
	await _press(KEY_R, 1.1)
	_check("holding R while paused restarts", not get_tree().paused and game.score == 0.0)


func _check_stealing() -> void:
	game._start_game()
	game.theft.walker.place(CarTheft.PARKED_AT + Vector3(0.0, 0.0, -2.2), CarTheft.PARKED_YAW)
	await _wait(0.2)
	_check("the parked car can be stolen", game.theft.target is Dictionary)
	await _press(KEY_E, 0.1)
	await _wait(2.5)
	_check("E gets in", not game.theft.on_foot)
	await _press(KEY_W, 1.0)
	_check("W drives", game.player.forward_speed > 3.0)
	game.player.forward_speed = 0.0
	game.player.velocity = Vector3.ZERO
	await _press(KEY_E, 0.1)
	await _wait(1.0)
	_check("E gets out", game.theft.on_foot and game.theft.left_cars.size() == 1)


func _check_hits() -> void:
	game._start_game()
	game.police.report(0.0)
	game.set_physics_process(false)
	var unit: Node3D = game.police.units[0]
	var people: Array = game.ped_manager._peds
	unit.velocity = Vector3.ZERO
	unit.global_position = people[0].global_position + Vector3(1.5, 0.0, 0.0)
	await _wait(0.1)
	_check("a stopped police car knocks nobody down", people[0].is_walking())
	unit.global_position = people[1].global_position + Vector3(1.0, 0.0, 0.0)
	unit.velocity = Vector3(8.0, 0.0, 0.0)
	await _wait(0.1)
	_check("a moving police car does", not people[1].is_walking())
	_check("police hits aren't the player's", game.ped_manager.get_total_hits() == 0)
	people[2].hit_by_car(people[2].global_position + Vector3(1.0, 0.0, 0.0), Vector3(8.0, 0.0, 0.0), true)
	_check("the player's hits count", game.ped_manager.get_total_hits() == 1)
	game.set_physics_process(true)


func _check_camera() -> void:
	game._start_game()
	var cam: Camera3D = game.chase_cam
	_check("the game's camera is back after loading", cam.current)
	await _wait(1.0)
	var ahead: Vector3 = -cam.global_basis.z
	_key(KEY_Q, true)
	await _wait(0.1)
	_check("holding Q on foot looks behind", ahead.dot(-cam.global_basis.z) < -0.5)
	_key(KEY_Q, false)
	await _wait(0.1)
	_check("letting go looks ahead again", ahead.dot(-cam.global_basis.z) > 0.9)
	_drag(300.0)
	await _wait(0.5)
	_check("dragging right on foot turns right", ahead.cross(-cam.global_basis.z).y < -0.5)
	game.theft.target = game.theft.left_cars[0]
	game.theft.get_in()
	await _wait(3.5)
	ahead = -cam.global_basis.z
	_check("the view follows the car", ahead.dot(game.player.nose()) > 0.8)
	_key(KEY_Q, true)
	await _wait(0.1)
	_check("holding Q in the car looks behind", ahead.dot(-cam.global_basis.z) < -0.5)
	_key(KEY_Q, false)
	_drag(250.0)
	await _wait(0.8)
	_check("dragging right in the car turns right", ahead.cross(-cam.global_basis.z).y < -0.5)
	await _wait(4.0)
	_check("the view drifts back", ahead.dot(-cam.global_basis.z) > 0.95)


func _check_minimap() -> void:
	game._start_game()
	var map: Minimap = game.hud.minimap
	await _wait(1.0)
	_check("the minimap is up during a run", map.visible and not map.showing_sight)
	var fwd := Vector3(sin(game.chase_cam.foot_yaw), 0.0, cos(game.chase_cam.foot_yaw))
	var me: Vector3 = game.theft.where()
	_check("up on the map is ahead", map.spot(me + fwd * 50.0).distance_to(Vector2(0.0, -50.0)) < 1.0)
	_check("right on the map is right", map.spot(me + fwd.cross(Vector3.UP) * 50.0).distance_to(Vector2(50.0, 0.0)) < 1.0)
	_check("far things sit on the rim", absf(map.pinned(me + fwd * 200.0).length() - Minimap.RADIUS) < 0.1)
	_key(KEY_Q, true)
	await _wait(0.5)
	_check("looking behind doesn't turn the map", map.spot(me + fwd * 50.0).distance_to(Vector2(0.0, -50.0)) < 1.0)
	_key(KEY_Q, false)
	await _wait(0.1)

	game.set_physics_process(false)
	game.police.report(0.0)
	var unit: PatrolAI = game.police.units[0]
	var player_was: Vector3 = game.player.global_position
	var wrong: int = 0
	var seen: int = 0
	for i in 600:
		if i % 20 == 0:
			var road: float = CityBuilder.ROAD_CENTERS.pick_random()
			unit.global_position = Vector3(road, 0.0, randf_range(-110.0, 110.0))
			unit.yaw = randf_range(-PI, PI)
		game.player.global_position = unit.global_position + Vector3(randf_range(-65.0, 65.0), 0.0, randf_range(-65.0, 65.0))
		var shape: PackedVector2Array = map.sight_shape(unit.global_position, unit.yaw, PoliceManager.SIGHT_AHEAD, PoliceManager.SIGHT_BEHIND)
		var at := Vector2(game.player.global_position.x, game.player.global_position.z)
		var really: bool = game.police._player_in_sight()
		seen += int(really)
		wrong += int(Geometry2D.is_point_in_polygon(at, shape) != really)
	game.player.global_position = player_was
	game.set_physics_process(true)
	print("minimap: %d of 600 spots seen, %d drawn wrong" % [seen, wrong])
	_check("the amber areas match what police really see", seen > 100 and wrong <= 6)

	game._start_game()
	game.police.report(0.0)
	await _wait(0.1)
	game.police._unseen_time = 100.0
	game.police.units[0].reset_pose(Vector3(90.0, 0.0, 90.0) if game.theft.where().x < 0.0 else Vector3(-90.0, 0.0, 90.0), 0.0)
	await _wait(0.1)
	_check("amber areas show while hidden", map.showing_sight and not game.police.in_contact)


func _drag(pixels: float) -> void:
	var event := InputEventMouseMotion.new()
	event.button_mask = MOUSE_BUTTON_MASK_LEFT
	event.position = get_viewport().get_visible_rect().size * 0.5
	event.relative = Vector2(pixels, 0.0)
	get_viewport().push_input(event, true) # In game pixels: there is no real window to scale from.


func _check_music() -> void:
	game._start_game()
	await _wait(0.2)
	var music: GameMusic = game.music
	_check("the music is quiet before the police are called", music.playing and music.mood == 0)
	game.police.report(0.0)
	await _wait(0.1)
	_check("it opens up with the first patrol car", music.mood == 1)
	await _wait(3.0)
	var before: float = music._filter.cutoff_hz
	game.police.level = 4
	await _wait(0.1)
	_check("it follows the wanted level", music.mood == game.police.level and music.mood > 1)
	await _wait(1.0)
	_check("higher levels sound clearer", music._filter.cutoff_hz > before * 1.5)
	game.pause_menu.open()
	game.pause_menu._music.value = 0.5
	await _wait(0.1)
	var level: float = db_to_linear(AudioServer.get_bus_volume_db(AudioServer.get_bus_index("Music")))
	_check("the music slider works while paused", absf(level - 0.5) < 0.01 and music.can_process())
	game.pause_menu.close()
	_check("the music setting is saved", SaveFile.read().get_value("settings", "music", 1.0) == 0.5)
	_check("it leaves the main volume alone", SaveFile.read().get_value("settings", "volume", 0.0) == 1.0)


func _check_game_over() -> void:
	for ending: String in ["BUSTED!", "WRECKED!"]:
		game._start_game()
		game.theft.target = game.theft.left_cars[0]
		game.theft.get_in()
		await _wait(2.5)
		if ending == "BUSTED!":
			game.police.report(0.0)
			game.bust_meter = 99.0
			game.police.units[0].reset_pose(game.player.global_position + Vector3(0.0, 0.0, 4.0), 0.0)
		else:
			game.damage.hurt(1000.0)
		await _wait(0.5)
		_check("a run can end %s" % ending, game.game_state == "gameover" and game.hud.go_title.text == ending)
		_check("the music cuts to a rumble", game.music.mood == GameMusic.CAUGHT)
	game._start_game()
	game.score = 5000.0
	game._escape()
	_check("escaping ends the run with a bonus", game.game_state == "gameover" and game.score == 7500.0)
	_check("a new best is saved", game.best_score >= 7500)
	await _press(KEY_R, 0.1)
	_check("tapping R on the results starts again", game.game_state == "playing")


func _check_bot() -> void:
	game.pause_menu.can_pause = func() -> bool: return false
	_bot_start()
	bot_on = true
	while bot_time < BOT_TIME:
		await get_tree().physics_frame
	bot_on = false
	print("bot: %d runs ended, wanted level %d, top speed %.0f m/s" % [runs_ended, peak_level, top_speed])
	_check("the bot's car stays in the city %s" % lost, lost.is_empty())
	_check("the bot gets up to speed", top_speed > 20.0)
	_check("the police turn up and get serious", peak_level >= 2)
	_check("runs end", runs_ended > 0)


func _bot_start() -> void:
	game._start_game()
	game.theft.target = game.theft.left_cars[0]
	game.theft.get_in()


func _physics_process(delta: float) -> void:
	if not bot_on:
		return
	bot_time += delta
	if game.game_state == "gameover":
		runs_ended += 1
		_bot_start()
		return
	var car: CarController = game.player
	var at: Vector3 = car.global_position
	peak_level = maxi(peak_level, game.police.peak_level)
	top_speed = maxf(top_speed, absf(car.forward_speed))
	var limit: float = CityBuilder.ARENA_HALF + 0.5
	if lost.is_empty() and not (at.is_finite() and absf(at.x) < limit and absf(at.z) < limit and absf(at.y) < 5.0):
		lost = str(at)
	if game.theft.on_foot:
		return
	Input.action_press("move_forward")
	Input.action_release("steer_left")
	Input.action_release("steer_right")
	if _blocked(0.0) or _blocked(0.3) or _blocked(-0.3):
		Input.action_press("steer_right" if _blocked(0.7) else "steer_left")


func _blocked(turn: float) -> bool:
	var car: CarController = game.player
	var ahead: Vector3 = car.global_position + Vector3(sin(car.yaw + turn), 0.0, cos(car.yaw + turn)) * LOOK_AHEAD
	if maxf(absf(ahead.x), absf(ahead.z)) > CityBuilder.ARENA_HALF - 6.0:
		return true
	for box in car.colliders:
		if box.grow(2.2).has_point(ahead + Vector3.UP * 0.5):
			return true
	return false


## Steals one of each and compares them.
func _check_vehicles() -> void:
	for action: String in ["move_forward", "steer_left", "steer_right"]:
		Input.action_release(action)
	var speeds: Dictionary = {}
	var shoves: Dictionary = {}
	var missed: Array[String] = []
	for kind: String in StolenRide.CARS:
		game._start_game()
		if kind == StolenRide.CONVERTIBLE:
			game.theft.target = game.theft.left_cars[0]
			game.theft.get_in()
		else:
			var car: TrafficCar = game.traffic.cars.filter(func(c: TrafficCar) -> bool: return c.kind == kind)[0]
			var door: float = car.half_length - CarTheft.BUS_NOSE if kind == "bus" else 0.0
			game.theft.walker.place(car.global_position + car.forward() * door + TrafficCar.right_of(car.forward()) * (car.radius + 0.9), car.yaw)
			car.hold()
			await _wait(0.1)
			await _press(KEY_E, 0.1)
		await _wait(2.5)
		if game.theft.on_foot or game.theft.ride.kind != kind:
			missed.append(kind)
			continue
		var player: CarController = game.player
		game.set_physics_process(false)
		var walls: Array[AABB] = player.colliders
		player.colliders = []
		player.arena_half = 100000.0
		player.reset_pose(Vector3.ZERO, 0.0)
		for i in 900:
			player.step_drive(1.0 / 60.0, 1.0, 0.0, false)
		speeds[kind] = player.forward_speed
		player.colliders = walls
		player.arena_half = CityBuilder.ARENA_HALF
		# Into the back of a sedan.
		var sedan: TrafficCar = game.traffic.cars.filter(func(c: TrafficCar) -> bool: return c.kind == "sedan")[0]
		sedan.place(Vector2i(1, 1), Vector2i(1, 2), Vector2i(1, 3), 0.5)
		sedan.velocity = Vector3.ZERO
		player.reset_pose(sedan.global_position - Vector3(0.0, 0.0, player.hit_circles[-1] + player.hit_radius + sedan.half_length - 0.2), 0.0)
		player.velocity = Vector3(0.0, 0.0, 20.0)
		game.traffic._hit_by(player, true)
		shoves[kind] = player.velocity.z
		game.set_physics_process(true)
		if kind == "bus":
			player.velocity = Vector3.ZERO
			player.forward_speed = 0.0
			await _press(KEY_E, 0.1)
			await _wait(1.0)
			_check("the bus can be left and got back into", game.theft.on_foot and game.theft.target is Dictionary and game.theft.target["kind"] == "bus")
	_check("every kind of vehicle can be stolen %s" % ", ".join(missed), missed.is_empty())
	_check("the sports car is the fastest and the bus the slowest", speeds.values().max() == speeds["sports"] and speeds.values().min() == speeds["bus"])
	_check("the bus loses least in a crash and the hatchback most", shoves.values().max() == shoves["bus"] and shoves.values().min() == shoves["hatchback"])
	game._start_game()
	_check("the convertible is itself again after a bus", game.player.extra_length == 0.0 and game.player.mass == 1.0 and game.player.wall_circles.size() == 1)
