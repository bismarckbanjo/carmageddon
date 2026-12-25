extends Node3D

## Main game loop, HUD controller, camera switcher, pursuit/bust logic,
## destructible pedestrian combo/hitstop hooks, and optional AudioStreamGenerator
## recorded sound.

@onready var city_builder: CityBuilder = $CityBuilder
@onready var ped_manager: PedestrianManager = $PedestrianManager
@onready var player: CarController = $PlayerCar
@onready var cop: PatrolAI = $PatrolCar
@onready var police: PoliceManager = $PoliceManager
@onready var chase_cam: Camera3D = $ChaseCam

@onready var time_label: Label = $HUD/TopLeft/Stats/TimeVal
@onready var score_label: Label = $HUD/TopLeft/Stats/ScoreVal
@onready var best_label: Label = $HUD/TopLeft/Stats/BestVal
@onready var hits_label: Label = $HUD/TopLeft/Stats/HitsVal
@onready var combo_label: Label = $HUD/ComboPopup
@onready var wanted_stars: WantedStars = $HUD/Wanted/Row/Stars
@onready var alert_label: Label = $HUD/WantedAlert
@onready var evade_label: Label = $HUD/EvadeLabel
@onready var getaway: GetawayPoint = $GetawayPoint
@onready var getaway_row: Control = $HUD/Getaway
@onready var getaway_arrow: PointerArrow = $HUD/Getaway/Arrow
@onready var getaway_label: Label = $HUD/Getaway/Label
@onready var speed_panel: Control = $HUD/BottomLeft
@onready var threat_panel: Control = $HUD/BottomRight
@onready var speed_label: Label = $HUD/BottomLeft/VBox/SpeedRow/SpeedNum
@onready var health_bar: ProgressBar = $HUD/BottomLeft/VBox/CarRow/Bar
@onready var nitro_bar: ProgressBar = $HUD/BottomLeft/VBox/NitroRow/Bar
@onready var repair_row: Control = $HUD/BottomLeft/VBox/Repair
@onready var repair_arrow: PointerArrow = $HUD/BottomLeft/VBox/Repair/Arrow
@onready var repair_label: Label = $HUD/BottomLeft/VBox/Repair/Label
@onready var repairs: RepairPickups = $RepairPickups
@onready var badge_label: Label = $HUD/BottomLeft/VBox/Badge
@onready var dist_label: Label = $HUD/BottomRight/VBox/ThreatHead/DistVal
@onready var bust_bar: ProgressBar = $HUD/BottomRight/VBox/BustBar
@onready var bust_pct: Label = $HUD/BottomRight/VBox/BustPct
@onready var sound_btn: Button = $HUD/TopRight/SoundBtn
@onready var cam_btn: Button = $HUD/TopRight/CamBtn
@onready var restart_btn: Button = $HUD/TopRight/RestartBtn
@onready var pause_btn: Button = $HUD/TopRight/PauseBtn
@onready var start_panel: Control = $HUD/StartOverlay
@onready var start_btn: Button = $HUD/StartOverlay/Card/StartBtn
@onready var start_help: Label = $HUD/StartOverlay/Card/Subtitle
@onready var gameover_panel: Control = $HUD/GameOverOverlay
@onready var go_title: Label = $HUD/GameOverOverlay/Card/Title
@onready var go_summary: Label = $HUD/GameOverOverlay/Card/Summary
@onready var retry_btn: Button = $HUD/GameOverOverlay/Card/RetryBtn

var game_state: String = "menu" # "menu" | "playing" | "gameover"
var elapsed: float = 0.0
var score: float = 0.0
var best_score: int = 0
var top_mph: int = 0
var bust_meter: float = 0.0
var near_miss_cooldown: float = 0.0
var cam_shake: float = 0.0
var orbit_time: float = 0.0
var combo_popup_timer: float = 0.0
var hitstop_timer: float = 0.0
var alert_timer: float = 0.0
var getaway_delay: float = 0.0
var damage: CarDamage
var body_damage: BodyDamage
var nitro: Nitro
var nitro_fill := StyleBoxFlat.new()
var base_fov: float = 58.0
var health_fill := StyleBoxFlat.new()

const BARRICADE_POINTS: int = 200
const UNSEEN_PAY: float = 0.2 # Share of driving points earned while out of sight
const GETAWAY_LEVEL: int = 3 # Wanted level that opens the getaway
const GETAWAY_DELAY: float = 6.0
const GETAWAY_BONUS: float = 0.5 # Share of the score added for escaping
const ALERT_BAD := Color(1.0, 0.35, 0.32)
const ALERT_GOOD := Color(0.35, 1.0, 0.6)
const TRAFFIC_MISS_POINTS: int = 60
const RETRY_FOCUS_DELAY: float = 0.7 # So a tap of drift as you crash doesn't skip the results
const PAD_HELP: String = "On foot   Left stick: Walk   RB: Run   B: Get in / out\nDriving   Triggers: Gas / Brake   A: Drift   X or RB: Nitro\nRight stick: Look around   LB: Look behind\nSteal the convertible, or step in front of a car to stop it.\nLose the police, then reach the getaway to escape."

const PARKED_AT := Vector3(-2.0, 0.0, -41.4) # The convertible, by the curb
const PARKED_YAW: float = -PI * 0.5
const START_AT := Vector3(10.5, 0.0, -44.6) # On the sidewalk behind it
const STEAL_REACH: float = 3.2 # A driver stops about 2.5 m short of you
const GET_OUT_SPEED: float = 6.0
const MAX_LEFT_CARS: int = 4
const PARKED_CIRCLES: Array[float] = [-1.6, 0.0, 1.6]
const PARKED_RADIUS: float = 1.05
const ARREST_DIST: float = 9.0 # On foot, police this close are making the arrest
const ARREST_RATE: float = 55.0
const CONVERTIBLE_SEAT := Vector3(0.41, 0.66, -0.1) # The driver's hips
const CAR_SEAT := Vector3(0.38, 0.6, 0.0)
const REPORT_TIME: float = 20.0 # Head start before the theft is reported
const REPORT_AFTER_HIT: float = 3.0 # Running someone over gets it called in sooner
const FOOT_CAM := { "dist": 5.4, "height": 2.7, "look": 3.0 }
const SAVE_PATH: String = "user://save.cfg"
const CAM_CLEARANCE: float = 0.6 # Gap kept between the camera and walls
var cam_obstacles: Array[AABB] = []
var cam_pos: Vector3 = Vector3.ZERO # Camera before it is pulled in by walls
var cam_arm: float = 1.0 # 1 = full distance from the car

var cam_modes := [
	{"name": "CHASE", "dist": 11.5, "height": 5.2, "look": 5.5},
	{"name": "CLOSE", "dist": 7.8,  "height": 3.4, "look": 4.5},
	{"name": "LOW",   "dist": 9.8,  "height": 2.3, "look": 7.5},
]
var cam_mode_idx: int = 0

var sound_enabled: bool = true
var volume: float = 1.0
var pause_menu: PauseMenu
var using_pad: bool = false
var keyboard_help: String = ""
var audio: GameAudio
var tire_marks: TireMarks
var traffic: Traffic
var on_foot: bool = true
var walker: OnFoot
var ride: StolenRide
var left_cars: Array[Dictionary] = [] # Standing where the player left them, the convertible first
var target: Variant = null # What the player is getting into: a TrafficCar, one of left_cars or null
var crime: bool = false # Something has been stolen, so the clock is running
var car_known: bool = false # The police have chased the player in this car
var still_time: float = 0.0
var interact: bool = false # Get in / out was pressed this tick
var menu_closed: bool = false # B also closes the pause menu; that press doesn't count
var getting_in: bool = false
var report_left: float = 0.0
var prompt_label: Label
var foot_cam_yaw: float = 0.0
var look_offset: Vector3 = Vector3.ZERO # Eases the view over from walking to driving
var last_look: Vector3 = Vector3.ZERO
var look := LookControl.new()
var was_behind: bool = false

func _ready() -> void:
	var colliders: Array[AABB] = city_builder.build_city()
	player.colliders = colliders
	cop.colliders = colliders
	cop.target_car = player
	for box in colliders:
		cam_obstacles.append(box.grow(CAM_CLEARANCE))

	ped_manager.setup_city(city_builder)
	damage = CarDamage.new()
	player.add_child(damage)
	damage.setup(player)
	body_damage = BodyDamage.new()
	player.add_child(body_damage)
	body_damage.setup(player, damage)
	body_damage.broke.connect(func(what: String) -> void: audio.play("glass" if what == "glass" else "crash_light", -5.0))
	ride = StolenRide.new()
	add_child(ride)
	ride.setup(player, damage)
	health_fill.set_corner_radius_all(3)
	health_bar.add_theme_stylebox_override("fill", health_fill)
	nitro = Nitro.new()
	player.add_child(nitro)
	nitro.setup(player)
	nitro_fill.set_corner_radius_all(3)
	nitro_bar.add_theme_stylebox_override("fill", nitro_fill)
	base_fov = chase_cam.fov
	repairs.setup(colliders)
	police.setup(player, cop, chase_cam, colliders)
	police.level_changed.connect(_on_wanted_level_changed)
	police.level_dropped.connect(_on_wanted_level_dropped)
	police.tipped_off.connect(func() -> void: _show_alert("A WITNESS CALLED IT IN", ALERT_BAD))
	police.called_out.connect(func() -> void:
		wanted_stars.set_level(1, true)
		_show_alert("CAR REPORTED STOLEN  -  POLICE ON THE WAY", ALERT_BAD))
	police.barricade_smashed.connect(_on_barricade_smashed)
	ped_manager.cop_cars = police.units
	ped_manager.pedestrian_struck.connect(_on_pedestrian_struck)

	traffic = Traffic.new()
	add_child(traffic)
	traffic.setup(player, police, ped_manager, colliders)
	traffic.near_miss.connect(_on_traffic_near_miss)
	police.watch_traffic(traffic.spots)

	add_child(look)
	_setup_on_foot()
	sound_btn.pressed.connect(_toggle_sound)
	cam_btn.pressed.connect(_switch_camera)
	restart_btn.pressed.connect(_start_game)
	start_btn.pressed.connect(_start_game)
	retry_btn.pressed.connect(_start_game)

	tire_marks = TireMarks.new()
	add_child(tire_marks)
	tire_marks.setup(player, city_builder.sidewalks)
	audio = GameAudio.new()
	add_child(audio)
	pause_menu = PauseMenu.new()
	$HUD.add_child(pause_menu)
	pause_menu.can_pause = func() -> bool: return game_state == "playing"
	pause_menu.hidden.connect(func() -> void: menu_closed = true)
	pause_menu.restart_wanted.connect(_start_game)
	pause_menu.sound_toggled.connect(_toggle_sound)
	pause_menu.volume_changed.connect(_set_volume)
	pause_menu.volume_saved.connect(_save_volume)
	pause_btn.pressed.connect(pause_menu.open)
	var hold_restart := HoldRestart.new()
	$HUD.add_child(hold_restart)
	hold_restart.must_hold = func() -> bool: return game_state == "playing"
	hold_restart.wanted.connect(func() -> void:
		pause_menu.close()
		_start_game())
	keyboard_help = start_help.text
	Input.joy_connection_changed.connect(func(_device: int, _connected: bool) -> void: _show_help())
	_show_help()
	_load_save()
	_apply_sound()
	_reset_entities()
	start_btn.grab_focus()
	var warmup := ShaderWarmup.new()
	add_child(warmup)
	var dentable: Array[Node] = []
	dentable.assign(traffic.cars)
	warmup.run(self, $HUD, chase_cam, ped_manager.sample_effects(), dentable)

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
	_save_value("settings", "sound", sound_enabled)
	_apply_sound()

func _apply_sound() -> void:
	AudioServer.set_bus_mute(0, not sound_enabled)
	AudioServer.set_bus_volume_db(0, linear_to_db(maxf(volume, 0.0001)))
	sound_btn.text = "SOUND ON" if sound_enabled else "SOUND OFF"
	pause_menu.show_sound(sound_enabled, volume)

func _set_volume(value: float) -> void:
	volume = value
	sound_enabled = true # Moving the slider means you want to hear it.
	_apply_sound()

func _save_volume(value: float) -> void:
	_save_value("settings", "volume", value)
	_save_value("settings", "sound", sound_enabled)

func _show_help() -> void:
	start_help.text = PAD_HELP if PauseMenu.has_pad() else keyboard_help

func _rumble(strength: float) -> void:
	if not using_pad:
		return
	for device in Input.get_connected_joypads():
		Input.start_joy_vibration(device, strength * 0.6, strength, 0.12 + 0.2 * strength)

func _switch_camera() -> void:
	cam_mode_idx = (cam_mode_idx + 1) % cam_modes.size()
	cam_btn.text = "CAM: %s" % cam_modes[cam_mode_idx]["name"]

func _reset_entities() -> void:
	look.reset()
	_back_on_foot()
	nitro.reset()
	tire_marks.reset()
	chase_cam.fov = base_fov
	repairs.reset(player.global_position)
	police.reset()
	wanted_stars.set_level(0, false)
	alert_label.visible = false
	alert_timer = 0.0
	getaway.close()
	getaway_delay = GETAWAY_DELAY
	ped_manager.respawn_all()
	traffic.reset()
	elapsed = 0.0
	score = 0.0
	top_mph = 0
	bust_meter = 0.0
	near_miss_cooldown = 0.0
	cam_shake = 0.0
	combo_popup_timer = 0.0
	hitstop_timer = 0.0
	Engine.time_scale = 1.0
	combo_label.visible = false
	_update_hud(INF)

func _load_save() -> void:
	var save := ConfigFile.new()
	if save.load(SAVE_PATH) == OK:
		best_score = int(save.get_value("scores", "best", 0))
		sound_enabled = bool(save.get_value("settings", "sound", true))
		volume = clampf(float(save.get_value("settings", "volume", 1.0)), 0.0, 1.0)

## Keeps a new best even when the run ends early (restart or quitting mid-chase).
func _record_best_score() -> void:
	var run_score: int = int(floor(score))
	if run_score <= best_score:
		return
	best_score = run_score
	_save_value("scores", "best", best_score)

func _save_value(section: String, key: String, value: Variant) -> void:
	var save := ConfigFile.new()
	save.load(SAVE_PATH) # Keep any other saved values
	save.set_value(section, key, value)
	var err: int = save.save(SAVE_PATH)
	if err != OK:
		push_warning("Could not save %s (error %d)" % [key, err])

func _exit_tree() -> void:
	_record_best_score()

func _start_game() -> void:
	_record_best_score()
	_reset_entities()
	game_state = "playing"
	start_panel.visible = false
	gameover_panel.visible = false
	_show_alert("STEAL A CAR", ALERT_GOOD)

func _on_pedestrian_struck(points: int, combo: int, is_shatter: bool, by_player: bool) -> void:
	if game_state != "playing":
		return
	audio.pedestrian(is_shatter, by_player)
	if by_player:
		score += float(points)
		report_left = minf(report_left, REPORT_AFTER_HIT)
		nitro.earn_hit(combo)
		var tag: String = "SHATTER!" if is_shatter else "SPLAT!"
		combo_label.text = "COMBO x%d  %s  +%d" % [maxi(1, combo), tag, points] if combo >= 2 else "%s  +%d" % [tag, points]
		combo_label.visible = true
		combo_popup_timer = 1.45
		cam_shake = minf(1.0, cam_shake + (0.48 if is_shatter else 0.22))
		# Brief arcade hitstop pulse on high-speed shatter
		if is_shatter:
			hitstop_timer = 0.045
			Engine.time_scale = 0.22

func _on_wanted_level_changed(level: int) -> void:
	wanted_stars.set_level(level, true)
	var news: String = "MORE UNITS INBOUND"
	if PoliceManager.ROADBLOCKS[level - 1] > PoliceManager.ROADBLOCKS[level - 2]:
		news = "ROADBLOCKS AHEAD" if PoliceManager.ROADBLOCKS[level - 2] == 0 else "MORE ROADBLOCKS"
	_show_alert("WANTED LEVEL %d  -  %s" % [level, news], ALERT_BAD)

func _on_wanted_level_dropped(level: int) -> void:
	wanted_stars.set_level(level, true)
	_show_alert("HEAT DROPPED TO LEVEL %d" % level, ALERT_GOOD)

func _show_alert(text: String, color: Color) -> void:
	alert_label.text = text
	alert_label.add_theme_color_override("font_color", color)
	alert_label.visible = true
	alert_timer = 2.8

## Opens the getaway once the chase is serious, and ends the run when it's reached unseen.
func _update_getaway(delta: float) -> void:
	if getaway.active:
		getaway.update_look(delta, police.in_contact)
		if getaway.contains(_player_at()):
			if not police.in_contact:
				_escape()
			elif alert_timer <= 0.0:
				_show_alert("LOSE THE POLICE FIRST", ALERT_BAD)
	elif police.peak_level >= GETAWAY_LEVEL:
		getaway_delay -= delta
		if getaway_delay <= 0.0:
			getaway.open_at(police.pick_getaway())
			_show_alert("GETAWAY OPEN  -  FOLLOW THE ARROW", ALERT_GOOD)

func _escape() -> void:
	var bonus: int = int(score * GETAWAY_BONUS)
	score += float(bonus)
	_end_run("ESCAPED!", ALERT_GOOD, "Getaway bonus +%d" % bonus)

func _on_traffic_near_miss() -> void:
	if game_state != "playing":
		return
	score += float(TRAFFIC_MISS_POINTS)
	nitro.earn(Nitro.TRAFFIC_MISS)
	combo_label.text = "NEAR MISS  +%d" % TRAFFIC_MISS_POINTS
	combo_label.visible = true
	combo_popup_timer = 1.0

func _on_barricade_smashed() -> void:
	damage.hurt(CarDamage.BARRICADE_DAMAGE)
	nitro.earn(Nitro.BARRICADE)
	score += float(BARRICADE_POINTS)
	combo_label.text = "SMASHED THROUGH!  +%d" % BARRICADE_POINTS
	combo_label.visible = true
	combo_popup_timer = 1.45
	cam_shake = minf(1.0, cam_shake + 0.5)
	_rumble(0.7)
	audio.play("barricade")

func _process(delta: float) -> void:
	if alert_timer > 0.0:
		alert_timer -= delta
		if alert_timer <= 0.0:
			alert_label.visible = false

	if hitstop_timer > 0.0:
		# Use unscaled frame step so hitstop finishes crisply
		hitstop_timer -= delta / maxf(Engine.time_scale, 0.05)
		if hitstop_timer <= 0.0:
			Engine.time_scale = 1.0

	if combo_popup_timer > 0.0:
		combo_popup_timer -= delta
		if combo_popup_timer <= 0.0:
			combo_label.visible = false

func _physics_process(delta: float) -> void:
	interact = Input.is_action_just_pressed("interact") and not menu_closed
	menu_closed = false
	var dist: float
	if game_state == "playing" and on_foot:
		_step_on_foot(delta)
	elif game_state == "playing":
		elapsed += delta
		if _wants_out(delta):
			_get_out()
			_update_camera(delta)
			return
		var accel: float = Input.get_action_strength("move_forward") - Input.get_action_strength("move_back")
		var steer: float = Input.get_action_strength("steer_left") - Input.get_action_strength("steer_right")
		var drift: bool = Input.is_action_pressed("handbrake")

		nitro.step(delta, Input.is_action_pressed("nitro"), accel > 0.0, steer)
		player.step_drive(delta, accel, steer, drift)
		walker.drive(delta, steer)
		_step_report(delta)
		dist = police.step(delta, score)
		traffic.step(delta, true)
		_handle_pursuit(delta, dist)
		if game_state == "playing":
			_update_damage(delta)
			if ride.is_convertible():
				body_damage.step(delta, police.bumped, police.bump_speed, police.bump_from)
			else:
				body_damage.idle(delta)
				ride.step(delta, police.bumped, police.bump_speed, police.bump_from)
		if game_state == "playing":
			_update_getaway(delta)
		_update_hud(dist)
		audio.step(delta, player, accel, police.units)
		tire_marks.step(delta, police.units)
	else:
		dist = police.idle(delta)
		walker.idle(delta)
		traffic.step(delta, false)
		body_damage.idle(delta)
		audio.idle(delta)
		tire_marks.idle()

	_update_camera(delta)

func _handle_pursuit(delta: float, flat_dist: float) -> void:
	if police.bumped:
		cam_shake = minf(1.0, cam_shake + 0.55)
		_rumble(0.8)

	if player.last_hit_strength > 6.0:
		cam_shake = minf(0.8, cam_shake + 0.25)
		_rumble(clampf(player.last_hit_strength / 30.0, 0.3, 1.0))

	if police.bumped:
		bust_meter += 22.0
	elif flat_dist < 8.5 and police.in_contact:
		# Each extra unit boxing you in adds a little.
		bust_meter += (1.0 - flat_dist / 8.5) * 34.0 * (1.0 + 0.2 * (police.close_units - 1)) * delta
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
		_end_run("WRECKED!", ALERT_BAD, "")
		return
	var avoid: Vector3 = getaway.global_position if getaway.active else Vector3.INF
	if repairs.step(delta, player.global_position, damage.health < CarDamage.MAX_HEALTH, avoid):
		damage.repair(RepairPickups.REPAIR)
		audio.play("repair")
		combo_label.text = "REPAIRED"
		combo_label.visible = true
		combo_popup_timer = 1.45

func _trigger_game_over() -> void:
	_end_run("BUSTED!", ALERT_BAD, "")

func _end_run(title: String, color: Color, extra: String) -> void:
	game_state = "gameover"
	Engine.time_scale = 1.0
	hitstop_timer = 0.0
	nitro.stop()
	# Everything freezes here, so nobody should be hit by a car that is no longer moving.
	player.velocity = Vector3.ZERO
	for unit in police.units:
		unit.velocity = Vector3.ZERO
	go_title.text = title
	go_title.add_theme_color_override("font_color", color)
	var final_score: int = int(floor(score))
	_record_best_score()
	best_label.text = str(best_score)
	var mins: int = int(elapsed) / 60
	var secs: int = int(elapsed) % 60
	go_summary.text = "Survived %02d:%02d  |  Score %d  |  Hits %d  |  Top %d MPH  |  Wanted %d" % [mins, secs, final_score, ped_manager.get_total_hits(), top_mph, police.peak_level]
	if not extra.is_empty():
		go_summary.text = extra + "\n" + go_summary.text
	_update_health_hud()
	_update_escape_hud()
	gameover_panel.visible = true
	await get_tree().create_timer(RETRY_FOCUS_DELAY).timeout
	if game_state == "gameover":
		retry_btn.grab_focus()

func _update_hud(dist: float) -> void:
	var mins: int = int(elapsed) / 60
	var secs: int = int(elapsed) % 60
	time_label.text = "%02d:%02d" % [mins, secs]
	score_label.text = str(int(floor(score)))
	best_label.text = str(maxi(best_score, int(floor(score))))
	hits_label.text = "HITS %d" % ped_manager.get_total_hits()

	var mph: int = player.get_speed_mph()
	speed_label.text = str(mph)
	if mph > top_mph:
		top_mph = mph

	if player.boosting:
		badge_label.text = "NITRO"
		badge_label.visible = true
	elif player.is_drifting and absf(player.forward_speed) > 8.0:
		badge_label.text = "DRIFT"
		badge_label.visible = true
	elif dist < 13.0 and game_state == "playing":
		badge_label.text = "DANGER"
		badge_label.visible = true
	else:
		badge_label.visible = false

	_update_health_hud()
	_update_escape_hud()
	speed_panel.visible = not on_foot
	threat_panel.visible = not police.calm
	if is_finite(dist):
		dist_label.text = "%d m" % roundi(dist)
	bust_bar.value = clampf(bust_meter, 0.0, 100.0)
	bust_pct.text = "%d%%" % roundi(bust_meter)

func _update_health_hud() -> void:
	nitro_bar.value = nitro.amount
	nitro_fill.bg_color = Color(0.75, 0.92, 1.0) if nitro.burning else Color(0.25, 0.6, 1.0)
	health_bar.value = damage.health
	var ratio: float = damage.health / CarDamage.MAX_HEALTH
	health_fill.bg_color = Color(0.95, 0.25, 0.2).lerp(Color(0.3, 0.85, 0.45), clampf((ratio - 0.2) / 0.6, 0.0, 1.0))
	var nearest: Vector3 = repairs.nearest(player.global_position)
	repair_row.visible = game_state == "playing" and not on_foot and damage.health < CarDamage.WEAR_BELOW and nearest != Vector3.INF
	if repair_row.visible:
		repair_arrow.point(_screen_angle(nearest), RepairPickups.COLOR)
		repair_label.text = "REPAIR %d m" % roundi(Vector2(nearest.x - player.global_position.x, nearest.z - player.global_position.z).length())

## Direction to a world position as an angle on screen (0 = straight ahead).
func _screen_angle(target_pos: Vector3) -> float:
	var to: Vector3 = target_pos - _player_at()
	var view: Vector3 = -chase_cam.global_basis.z
	return Vector2(view.x, view.z).angle_to(Vector2(to.x, to.z))

func _update_escape_hud() -> void:
	evade_label.visible = game_state == "playing" and crime and not police.in_contact
	if evade_label.visible:
		if police.calm:
			evade_label.text = "NOT REPORTED YET  -  %d" % ceili(maxf(0.0, report_left))
		elif police.level > 1:
			evade_label.text = "OUT OF SIGHT  -  HEAT DROPS IN %d" % ceili(police.evade_left())
		else:
			evade_label.text = "OUT OF SIGHT"
	getaway_row.visible = game_state == "playing" and (getaway.active or on_foot and not left_cars.is_empty())
	if getaway_row.visible and not getaway.active:
		var spot: Vector3 = left_cars[-1]["at"].origin
		getaway_arrow.point(_screen_angle(spot), GetawayPoint.CLEAR_COLOR)
		getaway_label.text = "%s  %d m" % [left_cars[-1]["kind"].to_upper(), roundi(Vector2(spot.x - walker.global_position.x, spot.z - walker.global_position.z).length())]
		getaway_label.add_theme_color_override("font_color", GetawayPoint.CLEAR_COLOR)
	elif getaway_row.visible:
		var to: Vector3 = getaway.global_position - _player_at()
		var color: Color = GetawayPoint.SEEN_COLOR if police.in_contact else GetawayPoint.CLEAR_COLOR
		getaway_arrow.point(_screen_angle(getaway.global_position), color)
		getaway_label.text = "GETAWAY  %d m" % roundi(Vector2(to.x, to.z).length())
		getaway_label.add_theme_color_override("font_color", color)

func _update_camera(delta: float) -> void:
	if game_state == "menu":
		# Swings to and fro on the street side of the parked car.
		orbit_time += delta * 0.28
		var focus: Vector3 = PARKED_AT.lerp(START_AT, 0.4) + Vector3.UP
		var swing: float = sin(orbit_time) * 0.9
		cam_pos = focus + Vector3(sin(swing) * 13.0, 2.6 + sin(orbit_time * 1.4) * 0.8, cos(swing) * 13.0)
		_place_camera(focus, cam_pos, delta)
		chase_cam.look_at(focus, Vector3.UP)
		return
	look.step(delta)
	var cut: bool = look.behind != was_behind # Looking behind is a cut, not a swing round.
	was_behind = look.behind
	if cut:
		look_offset = Vector3.ZERO
	if on_foot:
		_update_foot_camera(delta, cut)
		return

	var mode: Dictionary = cam_modes[cam_mode_idx]
	# Follow the direction of travel more than the nose, so a drift is seen side-on.
	var cam_yaw: float = player.yaw - player.slide * 0.7 + look.yaw + (PI if look.behind else 0.0)
	var fwd := Vector3(sin(cam_yaw), 0.0, cos(cam_yaw))
	var zoom: float = minf(2.6, absf(player.forward_speed) * 0.075)
	var back: float = float(mode["dist"]) + zoom
	var target_pos: Vector3 = player.global_position - fwd * back * cos(look.pitch) + Vector3.UP * _cam_height(float(mode["height"]) + zoom * 0.25, back)
	cam_pos = target_pos if cut else cam_pos.lerp(target_pos, minf(1.0, delta * 6.5))
	var wanted: Vector3 = cam_pos

	if cam_shake > 0.0:
		wanted.x += randf_range(-0.4, 0.4) * cam_shake
		wanted.y += randf_range(-0.25, 0.25) * cam_shake
		cam_shake = maxf(0.0, cam_shake - delta * 2.8)

	_place_camera(player.global_position + Vector3(0.0, 1.6, 0.0), wanted, delta)

	var target_fov: float = base_fov + (12.0 if player.boosting else 0.0)
	chase_cam.fov = lerpf(chase_cam.fov, target_fov, minf(1.0, delta * 5.0))

	var look_tgt: Vector3 = player.global_position + fwd * float(mode["look"]) + Vector3(0.0, 1.1, 0.0)
	look_offset *= exp(-4.0 * delta)
	last_look = look_tgt + look_offset
	chase_cam.look_at(last_look, Vector3.UP)

## Camera height once the player's look up or down is added, kept off the road.
func _cam_height(height: float, back: float) -> float:
	return maxf(0.6, height + back * sin(look.pitch))

## Puts the camera at `wanted`, sliding it in towards `anchor` when a wall is between them.
func _place_camera(anchor: Vector3, wanted: Vector3, delta: float) -> void:
	var clear: float = _clear_fraction(anchor, wanted)
	# Ease back out slowly, but never spend a frame inside a wall on the way in.
	cam_arm = minf(clear, lerpf(cam_arm, 1.0, minf(1.0, delta * 2.5)))
	var pos: Vector3 = anchor.lerp(wanted, cam_arm)
	# Rise a little when close, to see over the car.
	pos.y += (1.0 - cam_arm) * 2.2
	chase_cam.global_position = pos

func _clear_fraction(from: Vector3, to: Vector3) -> float:
	var length: float = from.distance_to(to)
	if length < 0.01:
		return 1.0
	var clear: float = 1.0
	for box in cam_obstacles:
		var hit: Variant = box.intersects_segment(from, to)
		if hit != null:
			clear = minf(clear, from.distance_to(hit) / length)
	# Perimeter walls
	var limit: float = CityBuilder.ARENA_HALF - CAM_CLEARANCE
	for axis: int in [Vector3.AXIS_X, Vector3.AXIS_Z]:
		if absf(to[axis]) > limit and absf(from[axis]) < limit:
			clear = minf(clear, (signf(to[axis]) * limit - from[axis]) / (to[axis] - from[axis]))
	return clear


# --- On foot ---

func _setup_on_foot() -> void:
	walker = OnFoot.new()
	add_child(walker)
	walker.setup(ped_manager.nav)
	walker.climbing.connect(_on_climbing)
	prompt_label = alert_label.duplicate()
	prompt_label.set_anchors_and_offsets_preset(Control.PRESET_CENTER_BOTTOM)
	prompt_label.grow_horizontal = Control.GROW_DIRECTION_BOTH
	prompt_label.offset_top = -120.0
	prompt_label.add_theme_color_override("font_color", Color.WHITE)
	$HUD.add_child(prompt_label)
	$HUD.move_child(prompt_label, start_panel.get_index())

## Start of a run: no car, and nobody after you.
func _back_on_foot() -> void:
	getting_in = false
	target = null
	crime = false
	report_left = REPORT_TIME
	while not left_cars.is_empty():
		_remove_left_car(left_cars[0])
	if walker.get_parent() != self:
		walker.reparent(self)
	ride.reset()
	damage.top_level = false
	damage.transform = Transform3D.IDENTITY
	damage.reset()
	body_damage.reset()
	player.reset_pose(PARKED_AT, PARKED_YAW)
	_leave_car()
	walker.place(START_AT, PARKED_YAW)
	_walk_player()
	foot_cam_yaw = PARKED_YAW
	cam_pos = _foot_cam_spot()
	look_offset = Vector3.ZERO
	prompt_label.visible = false

func _player_at() -> Vector3:
	return walker.global_position if on_foot else player.global_position

func _car_transform(pos: Vector3, yaw: float) -> Transform3D:
	return Transform3D(Basis(Vector3.UP, yaw), Vector3(pos.x, 0.0, pos.z))

func _step_on_foot(delta: float) -> void:
	if walker.phase == OnFoot.Phase.LEAVING:
		walker.step_exit(delta)
	elif getting_in:
		if target is TrafficCar:
			target.hold()
		if walker.step_entry(delta, _clear_of_cars):
			_drive_off()
	else:
		var side: float = Input.get_action_strength("steer_right") - Input.get_action_strength("steer_left")
		var ahead: float = maxf(Input.get_action_strength("move_forward"), Input.get_action_strength("walk_forward")) \
				- maxf(Input.get_action_strength("move_back"), Input.get_action_strength("walk_back"))
		var fwd := Vector3(sin(foot_cam_yaw), 0.0, cos(foot_cam_yaw))
		var move: Vector3 = (fwd * ahead + TrafficCar.right_of(fwd) * side).limit_length(1.0)
		walker.walk(delta, move, Input.is_action_pressed("nitro"), _clear_of_cars, ped_manager.positions())
		_find_target()
		if target != null and interact:
			_get_in()
	if on_foot:
		_walk_player()
	var dist: float = INF
	if crime:
		elapsed += delta
		_step_report(delta)
		dist = police.step(delta, score)
		_step_arrest(delta, dist)
		if game_state == "playing":
			_update_getaway(delta)
	prompt_label.visible = game_state == "playing" and on_foot and target != null and not getting_in
	if prompt_label.visible:
		var used: bool = target is Dictionary and target["driven"]
		var kind: String = target.kind if target is TrafficCar else target["kind"]
		prompt_label.text = "%s  -  %s THE %s" % [_button_name(), "GET BACK IN" if used else "STEAL", kind.to_upper()]
	traffic.step(delta, true)
	body_damage.idle(delta)
	_update_hud(dist)
	audio.step_on_foot(delta, player, police.units)
	tire_marks.step(delta, police.units)

## The empty car node goes along with the player, so the police and traffic know where they are.
func _walk_player() -> void:
	player.global_position = Vector3(walker.global_position.x, 0.0, walker.global_position.z)
	player.yaw = walker.yaw
	player.forward_speed = 0.0
	player.velocity = Vector3(sin(walker.yaw), 0.0, cos(walker.yaw)) * walker.speed
	player.last_hit_strength = 0.0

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

## Whichever car is in reach. A driver with someone at the door stays put.
func _find_target() -> void:
	target = null
	var best: float = STEAL_REACH
	for car in left_cars:
		var local: Vector3 = car["at"].affine_inverse() * walker.global_position
		var gap: float = Vector2(maxf(0.0, absf(local.x) - BodyDamage.HALF.x), maxf(0.0, absf(local.z) - BodyDamage.HALF.y)).length()
		if gap < best:
			best = gap
			target = car
	var driven: TrafficCar = traffic.car_to_steal(walker.global_position, best)
	if driven != null:
		target = driven
		driven.hold()

func _get_in() -> void:
	getting_in = true
	if target is TrafficCar:
		walker.get_in(_car_transform(target.global_position, target.yaw), target.radius, CAR_SEAT)
	else:
		walker.get_in(target["at"], PARKED_RADIUS, CONVERTIBLE_SEAT if target["kind"] == StolenRide.CONVERTIBLE else CAR_SEAT)

## The driver is out before the player is in, on whichever side is free.
func _on_climbing() -> void:
	if not target is TrafficCar:
		return
	var car: TrafficCar = target
	var left: Vector3 = -TrafficCar.right_of(car.forward())
	if (walker.global_position - car.global_position).dot(left) > 0.0:
		left = -left
	ped_manager.eject_driver(car.global_position + left * (car.radius + 0.9), left)
	traffic.honk(car)

## Behind the wheel of `target`, whichever car that is.
func _drive_off() -> void:
	on_foot = false
	getting_in = false
	still_time = 0.0
	ride.reset()
	damage.top_level = false
	damage.transform = Transform3D.IDENTITY
	car_known = false
	if target is TrafficCar:
		var car: TrafficCar = target
		player.reset_pose(car.global_position, car.yaw)
		damage.restore(CarDamage.MAX_HEALTH)
		body_damage.restore({})
		ride.wear(car.kind, car.paint, traffic.copy_body(car.kind, car.paint))
		traffic.replace(car)
	else:
		var left: Dictionary = target
		car_known = left["known"]
		player.reset_pose(left["at"].origin, left["at"].basis.get_euler().y)
		damage.restore(left["health"])
		if left["kind"] == StolenRide.CONVERTIBLE:
			body_damage.restore(left["state"])
		else:
			body_damage.restore({})
			ride.wear(left["kind"], left["paint"], traffic.copy_body(left["kind"], left["paint"]), left["state"]["dents"])
		_remove_left_car(left)
	target = null
	player.model_root.visible = true
	player.reset_physics_interpolation()
	ped_manager.player_car = player
	ped_manager.walker = null
	traffic.walker = null
	police.on_foot = false
	prompt_label.visible = false
	walker.ride_in(player.chassis_node, player.chassis_node.position, ride.is_convertible())
	look_offset = last_look - (player.global_position + player.nose() * float(cam_modes[cam_mode_idx]["look"]) + Vector3(0.0, 1.1, 0.0))
	if not crime:
		crime = true
		_show_alert("GET CLEAR BEFORE IT'S REPORTED", ALERT_GOOD)
	elif not car_known and not police.calm and not police.in_contact:
		_clean_swap()

## A new car that nobody saw the player take.
func _clean_swap() -> void:
	if police.lose_trail():
		report_left = REPORT_TIME
		wanted_stars.set_level(0, false)
		_show_alert("CLEAN SWAP  -  THE POLICE LOST YOU", ALERT_GOOD)
	else:
		_show_alert("CLEAN SWAP  -  HEAT DOWN TO LEVEL %d" % police.level, ALERT_GOOD)

func _wants_out(delta: float) -> bool:
	var speed: float = absf(player.forward_speed)
	still_time = still_time + delta if speed < 1.5 else 0.0
	prompt_label.visible = still_time > 0.8
	if prompt_label.visible:
		prompt_label.text = "%s  -  GET OUT" % _button_name()
	if not interact:
		return false
	if speed > GET_OUT_SPEED:
		_show_alert("SLOW DOWN TO GET OUT", ALERT_BAD)
		return false
	return true

func _get_out() -> void:
	nitro.stop()
	Engine.time_scale = 1.0
	hitstop_timer = 0.0
	var at: Transform3D = _car_transform(player.global_position, player.yaw)
	walker.reparent(self) # So it isn't copied along with the car.
	_leave_car()
	walker.get_out(self, at, PARKED_RADIUS, _clear_of_cars)
	_walk_player()
	foot_cam_yaw = at.basis.get_euler().y
	look_offset = last_look - _foot_look()

## Leaves a copy of the player's car standing where it is, and hides the real one.
func _leave_car() -> void:
	on_foot = true
	target = null
	var at: Transform3D = _car_transform(player.global_position, player.yaw)
	var copy: Node3D = _copy_car()
	add_child(copy)
	copy.global_transform = at * player.model_root.transform
	var boxes: Array[AABB] = []
	for along in PARKED_CIRCLES:
		var half := Vector3(0.95, 0.0, 0.95)
		boxes.append(AABB(at * Vector3(0.0, 0.0, along) - half, half * 2.0 + Vector3.UP * 1.5))
	player.colliders.append_array(boxes)
	left_cars.append({
		"node": copy, "at": at, "boxes": boxes, "kind": ride.kind, "paint": ride.paint, "health": damage.health,
		"state": body_damage.save_state() if ride.is_convertible() else { "dents": ride.save_dents() },
		"known": crime and (car_known or not police.calm), "driven": crime,
	})
	# Tow the oldest one away once there are too many, but not from under the player's nose.
	if left_cars.size() > MAX_LEFT_CARS:
		for car in left_cars:
			if car["at"].origin.distance_to(at.origin) > 40.0:
				_remove_left_car(car)
				break
	_tell_traffic()
	damage.top_level = true # Any smoke stays with the car.
	damage.global_transform = at
	player.model_root.visible = false
	player.reset_pose(at.origin, player.yaw)
	ped_manager.player_car = null
	ped_manager.walker = walker
	traffic.walker = walker
	police.on_foot = true

func _remove_left_car(car: Dictionary) -> void:
	car["node"].queue_free()
	for box: AABB in car["boxes"]:
		player.colliders.erase(box)
	for i in left_cars.size():
		if left_cars[i]["node"] == car["node"]:
			left_cars.remove_at(i)
			break
	_tell_traffic()

func _tell_traffic() -> void:
	traffic.parked.clear()
	for car in left_cars:
		traffic.parked.append(car["at"].origin)

## The car as it looks now, damage and all, with the lights off.
func _copy_car() -> Node3D:
	var copy: Node3D = player.model_root.duplicate(0)
	copy.visible = true
	for node: Node in copy.find_children("*", "", true, false):
		if node is Light3D or node is CPUParticles3D or node is MeshInstance3D and node.layers == 0:
			node.free()
			continue
		if not node is MeshInstance3D:
			continue
		if node.name in ["Headlight_L", "Headlight_R", "Taillight_L", "Taillight_R"]:
			node.visible = false
		for i in node.mesh.get_surface_count():
			var mat := node.get_surface_override_material(i) as ShaderMaterial
			if mat == null:
				continue
			mat = mat.duplicate() # The dents are in the material.
			mat.set_shader_parameter("emission_energy", 0.0)
			if mat.get_shader_parameter("vertex_glow") == 1.0:
				mat.set_shader_parameter("vertex_glow", 0.1)
			node.set_surface_override_material(i, mat)
	return copy

func _clear_of_cars(pos: Vector3) -> Vector3:
	pos = traffic.push_out(pos, PedNav.BODY_RADIUS)
	for car in left_cars:
		pos = _clear_of(pos, car["at"])
	for unit in police.units:
		pos = _clear_of(pos, _car_transform(unit.global_position, unit.yaw))
	return pos

func _clear_of(pos: Vector3, car: Transform3D) -> Vector3:
	for along in PARKED_CIRCLES:
		var out: Vector3 = pos - car * Vector3(0.0, 0.0, along)
		out.y = 0.0
		var dist: float = out.length()
		var room: float = PARKED_RADIUS + PedNav.BODY_RADIUS
		if dist > 0.001 and dist < room:
			pos += out / dist * (room - dist)
	return pos

## Which way the view on foot faces. Walking still goes by foot_cam_yaw while looking behind.
func _foot_view() -> Vector3:
	var yaw: float = foot_cam_yaw + (PI if look.behind else 0.0)
	return Vector3(sin(yaw), 0.0, cos(yaw))

func _foot_cam_spot() -> Vector3:
	var back: float = FOOT_CAM["dist"]
	return walker.global_position - _foot_view() * back * cos(look.pitch) + Vector3.UP * _cam_height(FOOT_CAM["height"], back)

func _update_foot_camera(delta: float, cut: bool) -> void:
	foot_cam_yaw += look.take_yaw()
	# Swings round behind the player, but not when they walk towards the camera.
	var behind: float = angle_difference(foot_cam_yaw, walker.yaw)
	var pull: float = minf(1.0, walker.speed / OnFoot.WALK_SPEED) * (1.0 - smoothstep(2.0, 2.9, absf(behind)))
	if look.is_busy():
		pull = 0.0
	foot_cam_yaw += behind * pull * minf(1.0, delta * 1.7)
	cam_pos = _foot_cam_spot() if cut else cam_pos.lerp(_foot_cam_spot(), minf(1.0, delta * 9.0))
	_place_camera(walker.global_position + Vector3.UP * 1.5, cam_pos, delta)
	chase_cam.fov = lerpf(chase_cam.fov, base_fov, minf(1.0, delta * 5.0))
	look_offset *= exp(-4.0 * delta)
	last_look = _foot_look() + look_offset
	chase_cam.look_at(last_look, Vector3.UP)

func _foot_look() -> Vector3:
	return walker.global_position + _foot_view() * float(FOOT_CAM["look"]) + Vector3.UP * 1.2
