extends ColorRect
class_name PauseMenu

## Freezes the game and offers resume, restart, sound and quit. Keeps running while the rest
## of the scene tree is paused, so it also handles the keys that work during a pause.

signal restart_wanted
signal sound_toggled
signal volume_changed(value: float) ## 0..1, sent as the slider moves.
signal music_changed(value: float) ## The same, for the music slider.
signal volume_saved ## Sent once when the menu closes, if either slider moved.

const KEYS: Array = [
	["Walk / drive", "WASD / Arrows"], ["Get in / out", "E"], ["Run / nitro", "Shift"], ["Drift", "Space"],
	["Look behind", "Hold Q"], ["Look around", "Drag mouse"], ["Camera", "C"], ["Sound", "M"], ["Restart", "Hold R"], ["Pause", "Esc / P"],
]
const PAD: Array = [
	["Walk / steer", "Left stick / D-pad"], ["Get in / out", "B / Circle"], ["Run", "RB / R1"], ["Gas", "Right trigger"], ["Brake", "Left trigger"], ["Drift", "A / Cross"],
	["Nitro", "X / Square or RB / R1"], ["Look behind", "LB / L1"], ["Look around", "Right stick"], ["Camera", "Y / Triangle"], ["Pause", "Start / Options"],
]

## Asked before opening: only a run in progress can be paused.
var can_pause: Callable = func() -> bool: return true

var _resume: Button
var _sound: Button
var _slider: HSlider
var _music: HSlider
var _controls: GridContainer
var _blip: AudioStreamPlayer
var _volume_moved: bool = false


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	color = Color(0.03, 0.05, 0.1, 0.78)
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	visible = false
	_bind_pad("ui_accept", JOY_BUTTON_A)
	_bind_pad("ui_cancel", JOY_BUTTON_B)

	var centre := CenterContainer.new()
	add_child(centre)
	centre.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	var card := VBoxContainer.new()
	card.custom_minimum_size.x = 400.0
	card.add_theme_constant_override("separation", 12)
	centre.add_child(card)

	var title := Label.new()
	title.text = "PAUSED"
	title.add_theme_font_size_override("font_size", 34)
	title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	card.add_child(title)

	_resume = _button(card, "RESUME", close)
	_button(card, "RESTART", _restart)
	_sound = _button(card, "", func() -> void: sound_toggled.emit())

	_slider = _add_slider(card, "VOLUME", _on_volume)
	_music = _add_slider(card, "MUSIC", _on_music)

	_button(card, "QUIT GAME", func() -> void: get_tree().quit())

	_controls = GridContainer.new()
	_controls.columns = 2
	_controls.add_theme_constant_override("h_separation", 24)
	_controls.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	card.add_child(_controls)
	_list_controls()

	_blip = AudioStreamPlayer.new()
	_blip.stream = load("res://assets/audio/horn_2.ogg")
	_blip.volume_db = -8.0
	add_child(_blip)
	Input.joy_connection_changed.connect(_on_joy_changed)


## Godot's menu actions have no controller button for confirm or back.
func _bind_pad(action: String, button: JoyButton) -> void:
	var press := InputEventJoypadButton.new()
	press.device = -1 # Any controller
	press.button_index = button
	if not InputMap.action_has_event(action, press):
		InputMap.action_add_event(action, press)


static func has_pad() -> bool:
	return not Input.get_connected_joypads().is_empty()


func show_sound(enabled: bool, volume: float, music: float) -> void:
	_sound.text = "SOUND: ON" if enabled else "SOUND: OFF"
	_slider.set_value_no_signal(volume)
	_music.set_value_no_signal(music)


func open() -> void:
	if visible or not can_pause.call():
		return
	visible = true
	get_tree().paused = true
	_resume.grab_focus()


func close() -> void:
	if not visible:
		return
	visible = false
	get_tree().paused = false
	if _volume_moved:
		_volume_moved = false
		volume_saved.emit()


func _input(event: InputEvent) -> void:
	if event.is_echo():
		return
	if event.is_action_pressed("pause"):
		if visible:
			close()
		elif can_pause.call():
			open()
		else:
			return
	elif not visible:
		return
	elif event.is_action_pressed("ui_cancel"):
		close()
	elif event.is_action_pressed("toggle_sound"):
		sound_toggled.emit()
	else:
		return
	get_viewport().set_input_as_handled()


func _notification(what: int) -> void:
	# Don't let the chase carry on in a window nobody is looking at.
	if what == NOTIFICATION_APPLICATION_FOCUS_OUT and is_node_ready():
		open()


func _exit_tree() -> void:
	if _volume_moved: # Quit from the menu
		volume_saved.emit()


func _on_joy_changed(_device: int, connected: bool) -> void:
	_list_controls()
	if not connected:
		open()


func _on_volume(value: float) -> void:
	_volume_moved = true
	volume_changed.emit(value)
	_blip.play()


## No sample sound: the song itself is playing.
func _on_music(value: float) -> void:
	_volume_moved = true
	music_changed.emit(value)


func _restart() -> void:
	close()
	restart_wanted.emit()


func _button(parent: Control, text: String, action: Callable) -> Button:
	var button := Button.new()
	button.text = text
	button.add_theme_font_size_override("font_size", 18)
	button.pressed.connect(action)
	parent.add_child(button)
	return button


func _add_slider(parent: Control, text: String, action: Callable) -> HSlider:
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 12)
	parent.add_child(row)
	var name_label := Label.new()
	name_label.text = text
	name_label.custom_minimum_size.x = 80.0 # So the sliders line up.
	row.add_child(name_label)
	var slider := HSlider.new()
	slider.max_value = 1.0
	slider.step = 0.05
	slider.custom_minimum_size.y = 28.0
	slider.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	slider.value_changed.connect(action)
	# The slider barely shows focus by itself.
	slider.focus_entered.connect(func() -> void: name_label.add_theme_color_override("font_color", Color(0.22, 0.74, 0.97)))
	slider.focus_exited.connect(func() -> void: name_label.remove_theme_color_override("font_color"))
	row.add_child(slider)
	return slider


## Shows the controller layout while one is plugged in, otherwise the keyboard.
func _list_controls() -> void:
	for child in _controls.get_children():
		child.free()
	for entry: Array in PAD if has_pad() else KEYS:
		for i in 2:
			var label := Label.new()
			label.text = entry[i]
			label.add_theme_font_size_override("font_size", 14)
			label.add_theme_color_override("font_color", Color(0.58, 0.64, 0.72) if i == 0 else Color(0.85, 0.9, 0.96))
			_controls.add_child(label)
