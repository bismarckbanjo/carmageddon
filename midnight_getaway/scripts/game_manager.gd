extends Node3D
class_name GameManager

## Runs the game: starts and ends each run, steps everything in order, and keeps the score, the
## arrest meter and the getaway. The screen is in hud.gd, the camera in chase_camera.gd, and
## walking and stealing cars in car_theft.gd.

@onready var city_builder: CityBuilder = $CityBuilder
@onready var ped_manager: PedestrianManager = $PedestrianManager
@onready var player: CarController = $PlayerCar
@onready var cop: PatrolAI = $PatrolCar
@onready var police: PoliceManager = $PoliceManager
@onready var chase_cam: ChaseCamera = $ChaseCam
@onready var getaway: GetawayPoint = $GetawayPoint
@onready var repairs: RepairPickups = $RepairPickups
@onready var hud: GameHud = $HUD

const BARRICADE_POINTS: int = 200
const TRAFFIC_MISS_POINTS: int = 60
const UNSEEN_PAY: float = 0.2 # Share of driving points earned while out of sight
const GETAWAY_LEVEL: int = 3 # Wanted level that opens the getaway
const GETAWAY_DELAY: float = 6.0
const GETAWAY_BONUS: float = 0.5 # Share of the score added for escaping
const GET_OUT_SPEED: float = 6.0
const ARREST_DIST: float = 9.0 # On foot, police this close are making the arrest
const ARREST_RATE: float = 55.0
const REPORT_TIME: float = 20.0 # Head start before the theft is reported
const REPORT_AFTER_HIT: float = 3.0 # Running someone over gets it called in sooner

var game_state: String = "menu" # "menu" | "playing" | "gameover"
var elapsed: float = 0.0
var score: float = 0.0
var best_score: int = 0
var top_mph: int = 0
var bust_meter: float = 0.0
var report_left: float = 0.0
var near_miss_cooldown: float = 0.0
var hitstop_timer: float = 0.0
var getaway_delay: float = 0.0
var still_time: float = 0.0
var interact: bool = false # Get in / out was pressed this tick
var menu_closed: bool = false # B also closes the pause menu; that press doesn't count
var using_pad: bool = false
var sound_enabled: bool = true
var volume: float = 1.0
var music_volume: float = 1.0

var damage: CarDamage
var body_damage: BodyDamage
var nitro: Nitro
var theft: CarTheft
var traffic: Traffic
var tire_marks: TireMarks
var audio: GameAudio
var music: GameMusic
var pause_menu: PauseMenu

func _ready() -> void:
	var colliders: Array[AABB] = city_builder.build_city()
	player.colliders = colliders
	cop.colliders = colliders
	cop.target_car = player

	ped_manager.setup_city(city_builder)
	damage = CarDamage.new()
	player.add_child(damage)
	damage.setup(player)
	body_damage = BodyDamage.new()
	player.add_child(body_damage)
	body_damage.setup(player, damage)
	body_damage.broke.connect(func(what: String) -> void: audio.play("glass" if what == "glass" else "crash_light", -5.0))
	nitro = Nitro.new()
	player.add_child(nitro)
	nitro.setup(player)
	repairs.setup(colliders)
	police.setup(player, cop, chase_cam, colliders)
	police.level_changed.connect(_on_wanted_level_changed)
	police.level_dropped.connect(_on_wanted_level_dropped)
	police.tipped_off.connect(func() -> void: hud.alert("A WITNESS CALLED IT IN", GameHud.ALERT_BAD))
	police.called_out.connect(func() -> void:
		hud.wanted_stars.set_level(1, true)
		hud.alert("CAR REPORTED STOLEN  -  POLICE ON THE WAY", GameHud.ALERT_BAD))
	police.barricade_smashed.connect(_on_barricade_smashed)
	ped_manager.cop_cars = police.units
	ped_manager.pedestrian_struck.connect(_on_pedestrian_struck)

	traffic = Traffic.new()
	add_child(traffic)
	traffic.setup(player, police, ped_manager, colliders)
	traffic.near_miss.connect(_on_traffic_near_miss)
	police.watch_traffic(traffic.spots)

	theft = CarTheft.new()
	add_child(theft)
	theft.setup(player, damage, body_damage, traffic, police, ped_manager)
	theft.drove_off.connect(_on_drove_off)
	chase_cam.setup(player, theft.walker, colliders)
	hud.setup(self)
	hud.sound_btn.pressed.connect(_toggle_sound)
	hud.cam_btn.pressed.connect(_switch_camera)
	hud.restart_btn.pressed.connect(_start_game)
	hud.start_btn.pressed.connect(_start_game)
	hud.retry_btn.pressed.connect(_start_game)

	tire_marks = TireMarks.new()
	add_child(tire_marks)
	tire_marks.setup(player, city_builder.sidewalks)
	audio = GameAudio.new()
	add_child(audio)
	music = GameMusic.new()
	add_child(music)
	pause_menu = PauseMenu.new()
	hud.add_child(pause_menu)
	pause_menu.can_pause = func() -> bool: return game_state == "playing"
	pause_menu.hidden.connect(func() -> void: menu_closed = true)
	pause_menu.restart_wanted.connect(_start_game)
	pause_menu.sound_toggled.connect(_toggle_sound)
	pause_menu.volume_changed.connect(_set_volume)
	pause_menu.music_changed.connect(_set_music)
	pause_menu.volume_saved.connect(_save_volume)
	hud.pause_btn.pressed.connect(pause_menu.open)
	var hold_restart := HoldRestart.new()
	hud.add_child(hold_restart)
	hold_restart.must_hold = func() -> bool: return game_state == "playing"
	hold_restart.wanted.connect(func() -> void:
		pause_menu.close()
		_start_game())
	var save: ConfigFile = SaveFile.read()
	best_score = int(save.get_value("scores", "best", 0))
	sound_enabled = bool(save.get_value("settings", "sound", true))
	volume = clampf(float(save.get_value("settings", "volume", 1.0)), 0.0, 1.0)
	music_volume = clampf(float(save.get_value("settings", "music", 1.0)), 0.0, 1.0)
	_apply_sound()
	_reset_entities()
	hud.start_btn.grab_focus()
	var warmup := ShaderWarmup.new()
	add_child(warmup)
	var dentable: Array[Node] = []
	dentable.assign(traffic.cars)
	warmup.run(self, hud, chase_cam, ped_manager.sample_effects(), dentable)

func _input(event: InputEvent) -> void:
	if event is InputEventJoypadButton or event is InputEventJoypadMotion and absf(event.axis_value) > 0.3:
		using_pad = true
	elif event is InputEventKey:
		using_pad = false
	if event.is_action_pressed("toggle_sound"):
		_toggle_sound()
	elif event.is_action_pressed("switch_camera"):
		_switch_camera()

func _toggle_sound() -> void:
	sound_enabled = not sound_enabled
	SaveFile.write("settings", "sound", sound_enabled)
	_apply_sound()

func _apply_sound() -> void:
	AudioServer.set_bus_mute(0, not sound_enabled)
	AudioServer.set_bus_volume_db(0, linear_to_db(maxf(volume, 0.0001)))
	music.set_level(music_volume)
	hud.sound_btn.text = "SOUND ON" if sound_enabled else "SOUND OFF"
	pause_menu.show_sound(sound_enabled, volume, music_volume)

func _set_volume(value: float) -> void:
	volume = value
	sound_enabled = true # Moving the slider means you want to hear it.
	_apply_sound()

func _set_music(value: float) -> void:
	music_volume = value
	sound_enabled = true
	_apply_sound()

func _save_volume() -> void:
	SaveFile.write("settings", "volume", volume)
	SaveFile.write("settings", "music", music_volume)
	SaveFile.write("settings", "sound", sound_enabled)

func _rumble(strength: float) -> void:
	if not using_pad:
		return
	for device in Input.get_connected_joypads():
		Input.start_joy_vibration(device, strength * 0.6, strength, 0.12 + 0.2 * strength)

func _switch_camera() -> void:
	hud.cam_btn.text = "CAM: %s" % chase_cam.next_mode()

func _reset_entities() -> void:
	report_left = REPORT_TIME
	theft.reset()
	chase_cam.reset(CarTheft.PARKED_YAW)
	nitro.reset()
	tire_marks.reset()
	repairs.reset(player.global_position)
	police.reset()
	hud.reset()
	getaway.close()
	getaway_delay = GETAWAY_DELAY
	ped_manager.respawn_all()
	traffic.reset()
	elapsed = 0.0
	score = 0.0
	top_mph = 0
	bust_meter = 0.0
	near_miss_cooldown = 0.0
	hitstop_timer = 0.0
	Engine.time_scale = 1.0
	_show(INF)

## Keeps a new best even when the run ends early (restart or quitting mid-chase).
func _record_best_score() -> void:
	var run_score: int = int(floor(score))
	if run_score <= best_score:
		return
	best_score = run_score
	SaveFile.write("scores", "best", best_score)

func _exit_tree() -> void:
	_record_best_score()

func _start_game() -> void:
	_record_best_score()
	_reset_entities()
	game_state = "playing"
	hud.show_playing()
	hud.alert("STEAL A CAR", GameHud.ALERT_GOOD)

func _on_pedestrian_struck(points: int, combo: int, is_shatter: bool, by_player: bool) -> void:
	if game_state != "playing":
		return
	audio.pedestrian(is_shatter, by_player)
	if by_player:
		score += float(points)
		report_left = minf(report_left, REPORT_AFTER_HIT)
		nitro.earn_hit(combo)
		var tag: String = "SHATTER!" if is_shatter else "SPLAT!"
		hud.popup("COMBO x%d  %s  +%d" % [maxi(1, combo), tag, points] if combo >= 2 else "%s  +%d" % [tag, points])
		chase_cam.add_shake(0.48 if is_shatter else 0.22)
		# Brief arcade hitstop pulse on high-speed shatter
		if is_shatter:
			hitstop_timer = 0.045
			Engine.time_scale = 0.22

func _on_wanted_level_changed(level: int) -> void:
	hud.wanted_stars.set_level(level, true)
	var news: String = "MORE UNITS INBOUND"
	if PoliceManager.ROADBLOCKS[level - 1] > PoliceManager.ROADBLOCKS[level - 2]:
		news = "ROADBLOCKS AHEAD" if PoliceManager.ROADBLOCKS[level - 2] == 0 else "MORE ROADBLOCKS"
	hud.alert("WANTED LEVEL %d  -  %s" % [level, news], GameHud.ALERT_BAD)

func _on_wanted_level_dropped(level: int) -> void:
	hud.wanted_stars.set_level(level, true)
	hud.alert("HEAT DROPPED TO LEVEL %d" % level, GameHud.ALERT_GOOD)

## Opens the getaway once the chase is serious, and ends the run when it's reached unseen.
func _update_getaway(delta: float) -> void:
	if getaway.active:
		getaway.update_look(delta, police.in_contact)
		if getaway.contains(theft.where()):
			if not police.in_contact:
				_escape()
			elif not hud.is_alerting():
				hud.alert("LOSE THE POLICE FIRST", GameHud.ALERT_BAD)
	elif police.peak_level >= GETAWAY_LEVEL:
		getaway_delay -= delta
		if getaway_delay <= 0.0:
			getaway.open_at(police.pick_getaway())
			hud.alert("GETAWAY OPEN  -  FOLLOW THE ARROW", GameHud.ALERT_GOOD)

func _escape() -> void:
	var bonus: int = int(score * GETAWAY_BONUS)
	score += float(bonus)
	_end_run("ESCAPED!", GameHud.ALERT_GOOD, "Getaway bonus +%d" % bonus)
	music.mood = 0

func _on_traffic_near_miss() -> void:
	if game_state != "playing":
		return
	score += float(TRAFFIC_MISS_POINTS)
	nitro.earn(Nitro.TRAFFIC_MISS)
	hud.popup("NEAR MISS  +%d" % TRAFFIC_MISS_POINTS, 1.0)

func _on_barricade_smashed() -> void:
	damage.hurt(CarDamage.BARRICADE_DAMAGE)
	nitro.earn(Nitro.BARRICADE)
	score += float(BARRICADE_POINTS)
	hud.popup("SMASHED THROUGH!  +%d" % BARRICADE_POINTS)
	chase_cam.add_shake(0.5)
	_rumble(0.7)
	audio.play("barricade")

func _process(delta: float) -> void:
	if hitstop_timer > 0.0:
		# Use unscaled frame step so hitstop finishes crisply
		hitstop_timer -= delta / maxf(Engine.time_scale, 0.05)
		if hitstop_timer <= 0.0:
			Engine.time_scale = 1.0

func _physics_process(delta: float) -> void:
	interact = Input.is_action_just_pressed("interact") and not menu_closed
	menu_closed = false
	if game_state == "playing":
		music.mood = police.level
	var dist: float
	if game_state == "playing" and theft.on_foot:
		_step_on_foot(delta)
	elif game_state == "playing":
		elapsed += delta
		if _wants_out(delta):
			_get_out()
			chase_cam.follow(delta, true)
			return
		var accel: float = Input.get_action_strength("move_forward") - Input.get_action_strength("move_back")
		var steer: float = Input.get_action_strength("steer_left") - Input.get_action_strength("steer_right")
		var drift: bool = Input.is_action_pressed("handbrake")

		nitro.step(delta, Input.is_action_pressed("nitro"), accel > 0.0, steer)
		player.step_drive(delta, accel, steer, drift)
		theft.walker.drive(delta, steer)
		_step_report(delta)
		dist = police.step(delta, score)
		traffic.step(delta, true)
		_handle_pursuit(delta, dist)
		if game_state == "playing":
			_update_damage(delta)
			if theft.ride.is_convertible():
				body_damage.step(delta, police.bumped, police.bump_speed, police.bump_from)
			else:
				body_damage.idle(delta)
				theft.ride.step(delta, police.bumped, police.bump_speed, police.bump_from)
		if game_state == "playing":
			_update_getaway(delta)
		_show(dist)
		audio.step(delta, player, accel, police.units)
		tire_marks.step(delta, police.units)
	else:
		dist = police.idle(delta)
		theft.walker.idle(delta)
		traffic.step(delta, false)
		body_damage.idle(delta)
		audio.idle(delta)
		tire_marks.idle()

	if game_state == "menu":
		chase_cam.show_menu(delta)
	else:
		chase_cam.follow(delta, theft.on_foot)

func _handle_pursuit(delta: float, flat_dist: float) -> void:
	if police.bumped:
		chase_cam.add_shake(0.55)
		_rumble(0.8)

	if player.last_hit_strength > 6.0:
		chase_cam.add_shake(0.25, 0.8)
		_rumble(clampf(player.last_hit_strength / 30.0, 0.3, 1.0))

	# Heavy vehicles shrug the police off, but only while they keep moving.
	var hold: float = 1.0 / player.mass if player.mass < 1.0 or absf(player.forward_speed) > 3.0 else 1.0
	if police.bumped:
		bust_meter += 22.0 * hold
	elif flat_dist < 8.5 and police.in_contact:
		# Each extra unit boxing you in adds a little.
		bust_meter += (1.0 - flat_dist / 8.5) * 34.0 * (1.0 + 0.2 * (police.close_units - 1)) * hold * delta
	elif flat_dist > 11.0:
		bust_meter = maxf(0.0, bust_meter - 14.0 * delta)

	if near_miss_cooldown > 0.0:
		near_miss_cooldown -= delta
	if flat_dist < 6.5 and absf(player.forward_speed) > 18.0 and near_miss_cooldown <= 0.0:
		score += 120.0
		nitro.earn(Nitro.NEAR_MISS)
		near_miss_cooldown = 3.0

	# Driving pays far less while nobody is chasing.
	var chase_pay: float = 1.0 if police.in_contact else UNSEEN_PAY
	score += delta * chase_pay * (10.0 + absf(player.forward_speed) * 1.45 + (35.0 if player.is_drifting else 0.0))

	if bust_meter >= 100.0:
		bust_meter = 100.0
		_trigger_game_over()

func _update_damage(delta: float) -> void:
	damage.step(delta)
	if police.bumped:
		damage.rammed(police.bump_speed)
		audio.hit(maxf(police.bump_speed, 8.0))
	if damage.is_wrecked():
		audio.play("crash_heavy")
		audio.play("glass")
		_end_run("WRECKED!", GameHud.ALERT_BAD, "")
		return
	var avoid: Vector3 = getaway.global_position if getaway.active else Vector3.INF
	if repairs.step(delta, player.global_position, damage.health < CarDamage.MAX_HEALTH, avoid):
		damage.repair(RepairPickups.REPAIR)
		audio.play("repair")
		hud.popup("REPAIRED")

func _trigger_game_over() -> void:
	_end_run("BUSTED!", GameHud.ALERT_BAD, "")

func _end_run(title: String, color: Color, extra: String) -> void:
	game_state = "gameover"
	music.mood = GameMusic.CAUGHT
	Engine.time_scale = 1.0
	hitstop_timer = 0.0
	nitro.stop()
	# Everything freezes here, so nobody should be hit by a car that is no longer moving.
	player.velocity = Vector3.ZERO
	for unit in police.units:
		unit.velocity = Vector3.ZERO
	_record_best_score()
	var mins: int = int(elapsed) / 60
	var secs: int = int(elapsed) % 60
	var summary: String = "Survived %02d:%02d  |  Score %d  |  Hits %d  |  Top %d MPH  |  Wanted %d" % [mins, secs, int(floor(score)), ped_manager.get_total_hits(), top_mph, police.peak_level]
	if not extra.is_empty():
		summary = extra + "\n" + summary
	hud.show_results(title, color, summary)

func _show(dist: float) -> void:
	top_mph = maxi(top_mph, player.get_speed_mph())
	hud.update(dist)

func _step_on_foot(delta: float) -> void:
	theft.step(delta, chase_cam.foot_yaw, Input.is_action_pressed("nitro"), interact)
	var dist: float = INF
	if theft.crime:
		elapsed += delta
		_step_report(delta)
		dist = police.step(delta, score)
		_step_arrest(delta, dist)
		if game_state == "playing":
			_update_getaway(delta)
	hud.prompt(_steal_prompt())
	traffic.step(delta, true)
	body_damage.idle(delta)
	_show(dist)
	audio.step_on_foot(delta, player, police.units)
	tire_marks.step(delta, police.units)

func _steal_prompt() -> String:
	var target: Variant = theft.target
	if game_state != "playing" or not theft.on_foot or target == null or theft.getting_in:
		return ""
	var used: bool = target is Dictionary and target["driven"]
	var kind: String = target.kind if target is TrafficCar else target["kind"]
	return "%s  -  %s THE %s" % [_button_name(), "GET BACK IN" if used else "STEAL", kind.to_upper()]

func _get_out() -> void:
	nitro.stop()
	Engine.time_scale = 1.0
	hitstop_timer = 0.0
	chase_cam.ease_to_foot(theft.get_out())

func _step_report(delta: float) -> void:
	if police.calm:
		report_left -= delta
		if report_left <= 0.0:
			police.report(score)

## There is no outrunning a patrol car on foot, so being near one ends the run quickly.
func _step_arrest(delta: float, dist: float) -> void:
	if dist < ARREST_DIST and police.in_contact:
		bust_meter += (1.2 - dist / ARREST_DIST) * ARREST_RATE * delta
	elif dist > ARREST_DIST + 2.0:
		bust_meter = maxf(0.0, bust_meter - 14.0 * delta)
	if bust_meter >= 100.0:
		bust_meter = 100.0
		_trigger_game_over()

func _button_name() -> String:
	return "B" if using_pad else "E"

func _on_drove_off(first: bool) -> void:
	still_time = 0.0
	hud.prompt("")
	chase_cam.ease_to_car()
	hud.popup(theft.ride.title(), 2.8)
	if first:
		hud.alert("GET CLEAR BEFORE IT'S REPORTED", GameHud.ALERT_GOOD)
	elif not theft.car_known and not police.calm and not police.in_contact:
		_clean_swap()

## A new car that nobody saw the player take.
func _clean_swap() -> void:
	if police.lose_trail():
		report_left = REPORT_TIME
		hud.wanted_stars.set_level(0, false)
		hud.alert("CLEAN SWAP  -  THE POLICE LOST YOU", GameHud.ALERT_GOOD)
	else:
		hud.alert("CLEAN SWAP  -  HEAT DOWN TO LEVEL %d" % police.level, GameHud.ALERT_GOOD)

func _wants_out(delta: float) -> bool:
	var speed: float = absf(player.forward_speed)
	still_time = still_time + delta if speed < 1.5 else 0.0
	hud.prompt("%s  -  GET OUT" % _button_name() if still_time > 0.8 else "")
	if not interact:
		return false
	if speed > GET_OUT_SPEED:
		hud.alert("SLOW DOWN TO GET OUT", GameHud.ALERT_BAD)
		return false
	return true
