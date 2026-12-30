extends CanvasLayer
class_name GameHud

## Everything written on the screen. It reads the state of the run from `game` and never changes it.

const ALERT_BAD := Color(1.0, 0.35, 0.32)
const ALERT_GOOD := Color(0.35, 1.0, 0.6)
const RETRY_FOCUS_DELAY: float = 0.7 ## So a tap of drift as you crash doesn't skip the results
const PAD_HELP: String = "On foot   Left stick: Walk   RB: Run   B: Get in / out\nDriving   Triggers: Gas / Brake   A: Drift   X or RB: Nitro\nRight stick: Look around   LB: Look behind\nSteal the convertible, or step in front of a car to stop it.\nLose the police, then reach the getaway to escape."

@onready var time_label: Label = $TopLeft/Stats/TimeVal
@onready var score_label: Label = $TopLeft/Stats/ScoreVal
@onready var best_label: Label = $TopLeft/Stats/BestVal
@onready var hits_label: Label = $TopLeft/Stats/HitsVal
@onready var combo_label: Label = $ComboPopup
@onready var wanted_stars: WantedStars = $Wanted/Row/Stars
@onready var alert_label: Label = $WantedAlert
@onready var evade_label: Label = $EvadeLabel
@onready var getaway_row: Control = $Getaway
@onready var getaway_arrow: PointerArrow = $Getaway/Arrow
@onready var getaway_label: Label = $Getaway/Label
@onready var speed_panel: Control = $BottomLeft
@onready var threat_panel: Control = $BottomRight
@onready var speed_label: Label = $BottomLeft/VBox/SpeedRow/SpeedNum
@onready var health_bar: ProgressBar = $BottomLeft/VBox/CarRow/Bar
@onready var nitro_bar: ProgressBar = $BottomLeft/VBox/NitroRow/Bar
@onready var repair_row: Control = $BottomLeft/VBox/Repair
@onready var repair_arrow: PointerArrow = $BottomLeft/VBox/Repair/Arrow
@onready var repair_label: Label = $BottomLeft/VBox/Repair/Label
@onready var badge_label: Label = $BottomLeft/VBox/Badge
@onready var dist_label: Label = $BottomRight/VBox/ThreatHead/DistVal
@onready var bust_bar: ProgressBar = $BottomRight/VBox/BustBar
@onready var bust_pct: Label = $BottomRight/VBox/BustPct
@onready var sound_btn: Button = $TopRight/SoundBtn
@onready var cam_btn: Button = $TopRight/CamBtn
@onready var restart_btn: Button = $TopRight/RestartBtn
@onready var pause_btn: Button = $TopRight/PauseBtn
@onready var start_panel: Control = $StartOverlay
@onready var start_btn: Button = $StartOverlay/Card/StartBtn
@onready var start_help: Label = $StartOverlay/Card/Subtitle
@onready var gameover_panel: Control = $GameOverOverlay
@onready var go_title: Label = $GameOverOverlay/Card/Title
@onready var go_summary: Label = $GameOverOverlay/Card/Summary
@onready var retry_btn: Button = $GameOverOverlay/Card/RetryBtn

var game: GameManager
var prompt_label: Label
var minimap := Minimap.new()

var _nitro_fill := StyleBoxFlat.new()
var _health_fill := StyleBoxFlat.new()
var _popup_left: float = 0.0
var _alert_left: float = 0.0
var _keyboard_help: String = ""


func setup(new_game: GameManager) -> void:
	game = new_game
	_health_fill.set_corner_radius_all(3)
	health_bar.add_theme_stylebox_override("fill", _health_fill)
	_nitro_fill.set_corner_radius_all(3)
	nitro_bar.add_theme_stylebox_override("fill", _nitro_fill)
	prompt_label = alert_label.duplicate()
	prompt_label.set_anchors_and_offsets_preset(Control.PRESET_CENTER_BOTTOM)
	prompt_label.grow_horizontal = Control.GROW_DIRECTION_BOTH
	prompt_label.offset_top = -120.0
	prompt_label.add_theme_color_override("font_color", Color.WHITE)
	add_child(prompt_label)
	move_child(prompt_label, start_panel.get_index())
	add_child(minimap)
	move_child(minimap, start_panel.get_index())
	minimap.setup(game)
	_keyboard_help = start_help.text
	Input.joy_connection_changed.connect(func(_device: int, _connected: bool) -> void: _show_help())
	_show_help()


func reset() -> void:
	wanted_stars.set_level(0, false)
	alert_label.visible = false
	_alert_left = 0.0
	combo_label.visible = false
	_popup_left = 0.0
	prompt_label.visible = false


func _process(delta: float) -> void:
	if _alert_left > 0.0:
		_alert_left -= delta
		if _alert_left <= 0.0:
			alert_label.visible = false
	if _popup_left > 0.0:
		_popup_left -= delta
		if _popup_left <= 0.0:
			combo_label.visible = false


## Big message near the top, for what the police are up to.
func alert(text: String, color: Color) -> void:
	alert_label.text = text
	alert_label.add_theme_color_override("font_color", color)
	alert_label.visible = true
	_alert_left = 2.8


func is_alerting() -> bool:
	return _alert_left > 0.0


## Short message for points just earned.
func popup(text: String, seconds: float = 1.45) -> void:
	combo_label.text = text
	combo_label.visible = true
	_popup_left = seconds


## What the get in / out button would do now. Empty hides it.
func prompt(text: String) -> void:
	prompt_label.visible = not text.is_empty()
	if prompt_label.visible:
		prompt_label.text = text


func show_playing() -> void:
	start_panel.visible = false
	gameover_panel.visible = false


func show_results(title: String, color: Color, summary: String) -> void:
	go_title.text = title
	go_title.add_theme_color_override("font_color", color)
	best_label.text = str(game.best_score)
	go_summary.text = summary
	_update_car()
	_update_getaway()
	gameover_panel.visible = true
	await get_tree().create_timer(RETRY_FOCUS_DELAY).timeout
	if gameover_panel.visible:
		retry_btn.grab_focus()


func _show_help() -> void:
	start_help.text = PAD_HELP if PauseMenu.has_pad() else _keyboard_help


## `dist`: how far off the nearest police car is.
func update(dist: float) -> void:
	var mins: int = int(game.elapsed) / 60
	var secs: int = int(game.elapsed) % 60
	time_label.text = "%02d:%02d" % [mins, secs]
	score_label.text = str(int(floor(game.score)))
	best_label.text = str(maxi(game.best_score, int(floor(game.score))))
	hits_label.text = "HITS %d" % game.ped_manager.get_total_hits()

	var mph: int = game.player.get_speed_mph()
	speed_label.text = str(mph)

	if game.player.boosting:
		badge_label.text = "NITRO"
		badge_label.visible = true
	elif game.player.is_drifting and absf(game.player.forward_speed) > 8.0:
		badge_label.text = "DRIFT"
		badge_label.visible = true
	elif dist < 13.0 and game.game_state == "playing":
		badge_label.text = "DANGER"
		badge_label.visible = true
	else:
		badge_label.visible = false

	_update_car()
	_update_getaway()
	speed_panel.visible = not game.theft.on_foot
	threat_panel.visible = not game.police.calm
	if is_finite(dist):
		dist_label.text = "%d m" % roundi(dist)
	bust_bar.value = clampf(game.bust_meter, 0.0, 100.0)
	bust_pct.text = "%d%%" % roundi(game.bust_meter)
	minimap.update(get_physics_process_delta_time())


func _update_car() -> void:
	nitro_bar.value = game.nitro.amount
	_nitro_fill.bg_color = Color(0.75, 0.92, 1.0) if game.nitro.burning else Color(0.25, 0.6, 1.0)
	health_bar.value = game.damage.health
	var ratio: float = game.damage.health / CarDamage.MAX_HEALTH
	_health_fill.bg_color = Color(0.95, 0.25, 0.2).lerp(Color(0.3, 0.85, 0.45), clampf((ratio - 0.2) / 0.6, 0.0, 1.0))
	var nearest: Vector3 = game.repairs.nearest(game.player.global_position)
	repair_row.visible = game.game_state == "playing" and not game.theft.on_foot and game.damage.health < CarDamage.WEAR_BELOW and nearest != Vector3.INF
	if repair_row.visible:
		repair_arrow.point(game.chase_cam.screen_angle(game.player.global_position, nearest), RepairPickups.COLOR)
		repair_label.text = "REPAIR %d m" % roundi(Vector2(nearest.x - game.player.global_position.x, nearest.z - game.player.global_position.z).length())


func _update_getaway() -> void:
	evade_label.visible = game.game_state == "playing" and game.theft.crime and not game.police.in_contact
	if evade_label.visible:
		if game.police.calm:
			evade_label.text = "NOT REPORTED YET  -  %d" % ceili(maxf(0.0, game.report_left))
		elif game.police.level > 1:
			evade_label.text = "OUT OF SIGHT  -  HEAT DROPS IN %d" % ceili(game.police.evade_left())
		else:
			evade_label.text = "OUT OF SIGHT"
	getaway_row.visible = game.game_state == "playing" and (game.getaway.active or game.theft.on_foot and not game.theft.left_cars.is_empty())
	if getaway_row.visible and not game.getaway.active:
		var spot: Vector3 = game.theft.left_cars[-1]["at"].origin
		getaway_arrow.point(game.chase_cam.screen_angle(game.theft.where(), spot), GetawayPoint.CLEAR_COLOR)
		getaway_label.text = "%s  %d m" % [game.theft.left_cars[-1]["kind"].to_upper(), roundi(Vector2(spot.x - game.theft.walker.global_position.x, spot.z - game.theft.walker.global_position.z).length())]
		getaway_label.add_theme_color_override("font_color", GetawayPoint.CLEAR_COLOR)
	elif getaway_row.visible:
		var to: Vector3 = game.getaway.global_position - game.theft.where()
		var color: Color = GetawayPoint.SEEN_COLOR if game.police.in_contact else GetawayPoint.CLEAR_COLOR
		getaway_arrow.point(game.chase_cam.screen_angle(game.theft.where(), game.getaway.global_position), color)
		getaway_label.text = "GETAWAY  %d m" % roundi(Vector2(to.x, to.z).length())
		getaway_label.add_theme_color_override("font_color", color)
