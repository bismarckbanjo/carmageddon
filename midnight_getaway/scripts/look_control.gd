extends Node
class_name LookControl

## Where the player wants to look: hold to look behind, drag the mouse or push the right
## stick to look around. The camera code in game_manager.gd reads the results.

const MOUSE_SPEED: float = 0.005 ## Radians per pixel.
const STICK_SPEED: float = 2.8 ## Radians per second.
const PITCH_MIN: float = -0.2
const PITCH_MAX: float = 0.8
const HOLD: float = 1.2 ## Seconds a free look lasts before the camera drifts back.
const RETURN_RATE: float = 3.5

var yaw: float = 0.0 ## Turn away from the usual view. Positive is to the left.
var pitch: float = 0.0 ## Positive looks down from higher up.
var behind: bool = false

var _idle: float = HOLD


func reset() -> void:
	yaw = 0.0
	pitch = 0.0
	behind = false
	_idle = HOLD


func step(delta: float) -> void:
	behind = Input.is_action_pressed("look_back")
	_idle += delta
	var stick: Vector2 = Input.get_vector("look_left", "look_right", "look_up", "look_down")
	if stick != Vector2.ZERO:
		_turn(stick * STICK_SPEED * delta)
	if not is_busy():
		var keep: float = exp(-RETURN_RATE * delta)
		yaw *= keep
		pitch *= keep


## True while the player is steering the view, and for a moment after.
func is_busy() -> bool:
	return _idle < HOLD


## Hands over the turn so far, for a camera that keeps its own heading.
func take_yaw() -> float:
	var turn: float = yaw
	yaw = 0.0
	return turn


## Only drags, so the mouse stays free for the buttons on screen.
func _unhandled_input(event: InputEvent) -> void:
	if event is InputEventMouseMotion and event.button_mask != 0:
		_turn(event.relative * MOUSE_SPEED)


func _turn(by: Vector2) -> void:
	yaw = wrapf(yaw - by.x, -PI, PI)
	pitch = clampf(pitch + by.y, PITCH_MIN, PITCH_MAX)
	_idle = 0.0
