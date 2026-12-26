extends Control
class_name PointerArrow

## HUD arrow pointing at something in the world, relative to the camera.

var angle: float = 0.0
var color: Color = GetawayPoint.CLEAR_COLOR


func point(new_angle: float, new_color: Color) -> void:
	angle = new_angle
	color = new_color
	queue_redraw()


func _draw() -> void:
	var points := PackedVector2Array([Vector2(0, -15), Vector2(11, 11), Vector2(0, 5), Vector2(-11, 11)])
	for i in points.size():
		points[i] = size * 0.5 + points[i].rotated(angle)
	draw_colored_polygon(points, color)
