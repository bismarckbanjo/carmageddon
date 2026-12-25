extends Control
class_name WantedStars

## Row of stars showing the wanted level; new stars flash.

const RADIUS: float = 11.0
const SPACING: float = 27.0
const LIT := Color(1.0, 0.8, 0.2)
const UNLIT := Color(0.58, 0.64, 0.72, 0.3)

var level: int = 1
var _flash: float = 0.0


func _ready() -> void:
	custom_minimum_size = Vector2(SPACING * PoliceManager.MAX_LEVEL, RADIUS * 2.2)


func set_level(value: int, flash: bool) -> void:
	level = value
	_flash = 2.4 if flash else 0.0
	queue_redraw()


func _process(delta: float) -> void:
	if _flash > 0.0:
		_flash = maxf(0.0, _flash - delta)
		queue_redraw()


func _draw() -> void:
	for i in PoliceManager.MAX_LEVEL:
		var color: Color = LIT if i < level else UNLIT
		if _flash > 0.0 and i == level - 1 and int(_flash * 7.0) % 2 == 1:
			color = Color.WHITE
		var center := Vector2((i + 0.5) * SPACING, size.y * 0.5)
		var points := PackedVector2Array()
		for p in 10:
			var r: float = RADIUS if p % 2 == 0 else RADIUS * 0.42
			points.append(center + Vector2.UP.rotated(p * PI / 5.0) * r)
		draw_colored_polygon(points, color)
