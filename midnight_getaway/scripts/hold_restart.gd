extends VBoxContainer
class_name HoldRestart

## Restarts on the R key. During a run it has to be held, because R sits right next to E
## (get in / out). Also works while the game is paused.

signal wanted

const HOLD_TIME: float = 0.8

## Whether there is a run to lose. If not, a tap is enough.
var must_hold: Callable = func() -> bool: return true

var _held: float = 0.0
var _bar: ProgressBar


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	set_anchors_and_offsets_preset(Control.PRESET_CENTER)
	grow_horizontal = Control.GROW_DIRECTION_BOTH
	offset_top = 70.0
	visible = false
	var label := Label.new()
	label.text = "HOLD R TO RESTART"
	label.add_theme_font_size_override("font_size", 20)
	label.add_theme_constant_override("outline_size", 6)
	label.add_theme_color_override("font_outline_color", Color.BLACK)
	add_child(label)
	_bar = ProgressBar.new()
	_bar.max_value = HOLD_TIME
	_bar.step = 0.0
	_bar.show_percentage = false
	_bar.custom_minimum_size.y = 8.0
	_bar.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(_bar)


func _process(delta: float) -> void:
	if Input.is_action_just_pressed("restart"):
		if not must_hold.call():
			wanted.emit()
			return
		_held = 0.0
		visible = true
	if not visible:
		return
	if not Input.is_action_pressed("restart") or not must_hold.call():
		visible = false
		return
	_held += delta / maxf(Engine.time_scale, 0.05) # Hitstop shouldn't make the hold longer.
	_bar.value = _held
	if _held >= HOLD_TIME:
		visible = false
		wanted.emit()
