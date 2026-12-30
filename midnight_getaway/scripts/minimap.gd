extends Control
class_name Minimap

## Round map of the streets nearby, turned so that up is the way the player is heading. While the
## player is out of sight it also shows what each patrol car can see, by the same rules as
## PoliceManager._player_in_sight(). It only reads the game, never changes it.

const RANGE: float = 90.0 ## Metres from the middle to the rim.
const RADIUS: float = 90.0
const RIM: float = 2.0
const TURN_RATE: float = 12.0
const RAY_STEP: float = PI / 24.0

const ROAD := Color(0.22, 0.27, 0.35, 0.92)
const PAVEMENT := Color(0.13, 0.17, 0.23)
const BUILDING := Color(0.05, 0.07, 0.11)
const OUTSIDE := Color(0.04, 0.05, 0.08)
const RIM_COLOR := Color(0.55, 0.6, 0.68)
const POLICE := GameHud.ALERT_BAD
const SIGHT := Color(1.0, 0.69, 0.23)

var game: GameManager
var showing_sight: bool = false

var _walls: Array[AABB] = [] ## Buildings and buses, without the roadblocks that come and go.
var _yaw: float = 0.0
var _map := Node2D.new() ## Drawn in metres; moving it moves the city under the player.
var _sight := Node2D.new()
var _marks := Node2D.new()
var _top := Node2D.new()


func setup(new_game: GameManager) -> void:
	game = new_game
	_walls = game.city_builder.colliders.duplicate()
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	set_anchors_preset(Control.PRESET_BOTTOM_RIGHT)
	var across: float = (RADIUS + RIM) * 2.0
	offset_right = -16.0
	offset_left = offset_right - across
	offset_bottom = -106.0 # Just above the police panel.
	offset_top = offset_bottom - across

	var disc := Node2D.new()
	disc.position = Vector2.ONE * (RADIUS + RIM)
	disc.clip_children = CanvasItem.CLIP_CHILDREN_AND_DRAW
	disc.draw.connect(func() -> void: disc.draw_circle(Vector2.ZERO, RADIUS, ROAD, true, -1.0, true))
	add_child(disc)
	disc.add_child(_map)
	var ground := Node2D.new()
	ground.draw.connect(_draw_ground.bind(ground))
	var buildings := Node2D.new()
	buildings.draw.connect(_draw_buildings.bind(buildings))
	for layer: Node2D in [ground, _sight, buildings, _marks]:
		_map.add_child(layer)
	_sight.draw.connect(_draw_sight)
	_marks.draw.connect(_draw_marks)
	_top.position = disc.position
	_top.draw.connect(_draw_top)
	add_child(_top)
	visible = false


func update(delta: float) -> void:
	visible = game.game_state != "menu"
	if not visible:
		return
	_yaw = lerp_angle(_yaw, game.chase_cam.heading(game.theft.on_foot), 1.0 - exp(-TURN_RATE * delta))
	var turn := Transform2D(_yaw + PI, Vector2.ZERO).scaled(Vector2.ONE * RADIUS / RANGE)
	_map.transform = turn * Transform2D(0.0, -_flat(game.theft.where()))
	showing_sight = not game.police.calm and not game.police.in_contact
	_sight.visible = showing_sight
	if showing_sight:
		_sight.queue_redraw()
	_marks.queue_redraw()
	_top.queue_redraw()


## Where something in the world falls on the map, in pixels from its middle.
func spot(pos: Vector3) -> Vector2:
	return _map.transform * _flat(pos)


## The same, kept on the rim when it's out of range.
func pinned(pos: Vector3) -> Vector2:
	return spot(pos).limit_length(RADIUS)


## Outline of what can be seen from `from`, in metres, starting straight behind. Distances are
## `ahead` in front and `behind` to the rear, cut short by buildings.
func sight_shape(from: Vector3, yaw: float, ahead: float, behind: float) -> PackedVector2Array:
	var eye: Vector3 = Vector3(from.x, PoliceManager.EYE_HEIGHT.y, from.z)
	var centre: Vector2 = _flat(from)
	var near: Array[AABB] = []
	var turns := PackedFloat32Array([-PI * 0.5 - 0.001, -PI * 0.5 + 0.001, PI * 0.5 - 0.001, PI * 0.5 + 0.001])
	for i in roundi(TAU / RAY_STEP) + 1:
		turns.append(-PI + i * RAY_STEP)
	for wall in _walls:
		var box := Rect2(wall.position.x, wall.position.z, wall.size.x, wall.size.z)
		if centre.distance_to(centre.clamp(box.position, box.end)) > ahead:
			continue
		near.append(wall)
		for corner: Vector2 in [box.position, box.end, Vector2(box.position.x, box.end.y), Vector2(box.end.x, box.position.y)]:
			# Just either side of each corner, so shadows have straight edges.
			var to: Vector2 = corner - centre
			var turn: float = wrapf(atan2(to.x, to.y) - yaw, -PI, PI)
			turns.append(turn - 0.001)
			turns.append(turn + 0.001)
	turns.sort()
	var shape := PackedVector2Array()
	for turn in turns:
		var way := Vector3(sin(yaw + turn), 0.0, cos(yaw + turn))
		var end: Vector3 = eye + way * (ahead if absf(turn) < PI * 0.5 else behind)
		for wall in near:
			var hit: Variant = wall.intersects_segment(eye, end)
			if hit != null:
				end = hit
		shape.append(_flat(end))
	return shape


func _flat(pos: Vector3) -> Vector2:
	return Vector2(pos.x, pos.z)


func _draw_ground(layer: Node2D) -> void:
	var half: float = CityBuilder.ARENA_HALF
	var far: float = RANGE * 2.0
	for side: Rect2 in [
		Rect2(-half - far, -half - far, half * 2.0 + far * 2.0, far),
		Rect2(-half - far, half, half * 2.0 + far * 2.0, far),
		Rect2(-half - far, -half, far, half * 2.0),
		Rect2(half, -half, far, half * 2.0),
	]:
		layer.draw_rect(side, OUTSIDE)
	for block in game.city_builder.sidewalks:
		layer.draw_rect(block, PAVEMENT)


func _draw_buildings(layer: Node2D) -> void:
	for wall in _walls:
		layer.draw_rect(Rect2(wall.position.x, wall.position.z, wall.size.x, wall.size.z), BUILDING)


func _draw_sight() -> void:
	for unit in game.police.units:
		_draw_view(unit.global_position, unit.yaw, PoliceManager.SIGHT_AHEAD, PoliceManager.SIGHT_BEHIND)
	for block in game.police.standing_roadblocks():
		_draw_view(block, 0.0, PoliceManager.SIGHT_ROADBLOCK, PoliceManager.SIGHT_ROADBLOCK)


func _draw_view(from: Vector3, yaw: float, ahead: float, behind: float) -> void:
	if _flat(from).distance_to(_flat(game.theft.where())) > RANGE + ahead:
		return
	var shape: PackedVector2Array = sight_shape(from, yaw, ahead, behind)
	var points := PackedVector2Array([_flat(from)])
	points.append_array(shape)
	var fan := PackedInt32Array()
	for i in range(1, points.size() - 1):
		fan.append_array([0, i, i + 1])
	RenderingServer.canvas_item_add_triangle_array(_sight.get_canvas_item(), fan, points, PackedColorArray([Color(SIGHT, 0.3)]))
	_sight.draw_polyline(shape, Color(SIGHT, 0.4), 1.0, true)


func _draw_marks() -> void:
	for car in game.theft.left_cars.slice(-1):
		if game.theft.on_foot:
			_square(_flat(car["at"].origin))
	if game.hud.repair_row.visible:
		var repair: Vector2 = _flat(game.repairs.nearest(game.player.global_position))
		_marks.draw_circle(repair, 5.5, OUTSIDE)
		_marks.draw_circle(repair, 4.5, RepairPickups.COLOR)
	for block in game.police.roadblock_lines():
		_marks.draw_line(_flat(block[0]), _flat(block[1]), POLICE, 4.5)
	for unit in game.police.units:
		_arrow(_marks, _flat(unit.global_position), PI - unit.yaw, 7.0, POLICE)


func _square(at: Vector2) -> void:
	_marks.draw_set_transform(at, -_map.rotation)
	_marks.draw_rect(Rect2(-5.0, -5.0, 10.0, 10.0), OUTSIDE)
	_marks.draw_rect(Rect2(-4.0, -4.0, 8.0, 8.0), Color.WHITE)
	_marks.draw_set_transform(Vector2.ZERO)


func _draw_top() -> void:
	_top.draw_circle(Vector2.ZERO, RADIUS, RIM_COLOR, false, RIM, true)
	if game.getaway.active:
		var goal: Vector2 = pinned(game.getaway.global_position)
		_top.draw_circle(goal, 7.0, OUTSIDE, true, -1.0, true)
		_top.draw_circle(goal, 5.5, GetawayPoint.SEEN_COLOR if game.police.in_contact else GetawayPoint.CLEAR_COLOR, true, -1.0, true)
	var facing: float = game.theft.walker.yaw if game.theft.on_foot else game.player.yaw
	_arrow(_top, Vector2.ZERO, _yaw - facing, 9.0, Color.WHITE)


func _arrow(layer: Node2D, at: Vector2, angle: float, length: float, color: Color) -> void:
	var points := PackedVector2Array([Vector2(0.0, -1.0), Vector2(0.7, 0.75), Vector2(0.0, 0.35), Vector2(-0.7, 0.75)])
	for i in points.size():
		points[i] = at + points[i].rotated(angle) * length
	layer.draw_colored_polygon(points, color)
	points.append(points[0])
	layer.draw_polyline(points, OUTSIDE, 1.0, true)
