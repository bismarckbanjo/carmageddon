extends RefCounted
class_name PedNav

## Where pedestrians can walk: sidewalk corners linked along each block and across the
## crosswalks, plus the walls and lamp posts to stay out of.

const BODY_RADIUS: float = 0.35
const POST_RADIUS: float = 0.2
const CELL: float = 12.0
const CELL_MARGIN: float = 4.0 ## Longest look-ahead that _near() covers.

var _pads: Array[Rect2] = []
var _walks: Array[Rect2] = []
var _curb_height: float = 0.0
var _obstacles: Array[Rect2] = []
var _all := PackedInt32Array()
var _cells: Dictionary = {} ## Vector2i -> obstacle indices within CELL_MARGIN of the cell.
var _block_corner := PackedVector2Array() ## Unit corner (+-1, +-1) of each node.
var _links: Array[PackedInt32Array] = []


func _init(city: CityBuilder) -> void:
	_pads = city.sidewalks
	_walks = city.walks
	_curb_height = city.CURB_HEIGHT
	for box in city.colliders:
		if box.position.y >= 1.8 + city.CURB_HEIGHT:
			continue
		_obstacles.append(Rect2(box.position.x, box.position.z, box.size.x, box.size.z))
	for post in city.lamp_posts:
		_obstacles.append(Rect2(post - Vector2.ONE * POST_RADIUS, Vector2.ONE * POST_RADIUS * 2.0))
	_index_obstacles()
	_link_corners()


func ground_height(pos: Vector3) -> float:
	var p := Vector2(pos.x, pos.z)
	for pad in _pads:
		if pad.has_point(p):
			return _curb_height
	return 0.0


## World point of a corner; `inset` is how far in from the curb this ped likes to walk.
func corner_point(node: int, inset: float) -> Vector3:
	var pad: Rect2 = _walks[node / 4]
	var p: Vector2 = pad.get_center() + _block_corner[node] * (pad.size * 0.5 - Vector2.ONE * inset)
	return Vector3(p.x, 0.0, p.y)


## A stretch of sidewalk to start on: [from node, to node].
func random_sidewalk() -> Array[int]:
	var from: int = randi() % _links.size()
	var options: Array[int] = []
	for n in _links[from]:
		if not _is_crossing(from, n):
			options.append(n)
	return [from, options[randi() % options.size()]]


func next_node(previous: int, current: int, cross_chance: float) -> int:
	var walks: Array[int] = []
	var crossings: Array[int] = []
	for n in _links[current]:
		if n == previous:
			continue
		if _is_crossing(current, n):
			crossings.append(n)
		else:
			walks.append(n)
	if not crossings.is_empty() and (walks.is_empty() or randf() < cross_chance):
		return crossings[randi() % crossings.size()]
	return walks[randi() % walks.size()]


## Closest corner that can be walked to in a straight line (or just the closest).
func nearest_node(pos: Vector3, inset: float) -> int:
	var best: int = 0
	var best_score: float = INF
	for n in _links.size():
		var to: Vector3 = corner_point(n, inset) - pos
		var dist: float = to.length()
		if dist >= best_score:
			continue
		var score: float = dist
		if dist > 0.1 and _first_hit(pos, to / dist, dist, _all) >= 0:
			score += 60.0
		if score < best_score:
			best_score = score
			best = n
	return best


## Bends a heading along any wall within `reach`. `side` remembers which way round the
## obstacle was chosen (0 = none, +-1 along X, +-2 along Z) so the ped doesn't dither.
## Returns [heading, side].
func steer_around(pos: Vector3, heading: Vector3, reach: float, side: float) -> Array:
	var hit: int = _first_hit(pos, heading, minf(reach, CELL_MARGIN - BODY_RADIUS), _near(pos))
	if hit < 0:
		return [heading, 0.0]
	var box: Rect2 = _obstacles[hit].grow(BODY_RADIUS)
	# Run along the face being approached: the one this position is furthest out from.
	var out_x: float = maxf(box.position.x - pos.x, pos.x - box.end.x)
	var out_z: float = maxf(box.position.y - pos.z, pos.z - box.end.y)
	var face: float = 2.0 if out_x > out_z else 1.0
	var along: Vector3 = Vector3(0.0, 0.0, 1.0) if face == 2.0 else Vector3(1.0, 0.0, 0.0)
	if absf(side) != face:
		var lean: float = heading.dot(along)
		if absf(lean) > 0.25:
			side = signf(lean) * face
		else:
			# Head-on: take the shorter way round.
			var past_middle: bool = (pos - Vector3(box.get_center().x, 0.0, box.get_center().y)).dot(along) >= 0.0
			side = face if past_middle else -face
	return [along * signf(side), side]


## Moves a position out of any obstacle it overlaps.
func push_out(pos: Vector3, radius: float = BODY_RADIUS) -> Vector3:
	for i in _near(pos):
		var box: Rect2 = _obstacles[i].grow(radius)
		if not box.has_point(Vector2(pos.x, pos.z)):
			continue
		var left: float = pos.x - box.position.x
		var right: float = box.end.x - pos.x
		var near: float = pos.z - box.position.y
		var far: float = box.end.y - pos.z
		var least: float = minf(minf(left, right), minf(near, far))
		if least == left:
			pos.x = box.position.x
		elif least == right:
			pos.x = box.end.x
		elif least == near:
			pos.z = box.position.y
		else:
			pos.z = box.end.y
	return pos


func _index_obstacles() -> void:
	for i in _obstacles.size():
		_all.append(i)
		var box: Rect2 = _obstacles[i].grow(CELL_MARGIN)
		for cx in range(floori(box.position.x / CELL), floori(box.end.x / CELL) + 1):
			for cz in range(floori(box.position.y / CELL), floori(box.end.y / CELL) + 1):
				var cell := Vector2i(cx, cz)
				var found: PackedInt32Array = _cells.get(cell, PackedInt32Array())
				found.append(i)
				_cells[cell] = found


func _near(pos: Vector3) -> PackedInt32Array:
	return _cells.get(Vector2i(floori(pos.x / CELL), floori(pos.z / CELL)), PackedInt32Array())


## Index of the first of `candidates` crossed within `reach`, or -1.
func _first_hit(pos: Vector3, dir: Vector3, reach: float, candidates: PackedInt32Array) -> int:
	var origin := Vector2(pos.x, pos.z)
	var step := Vector2(dir.x, dir.z)
	var hit: int = -1
	var nearest: float = reach
	for i in candidates:
		var box: Rect2 = _obstacles[i].grow(BODY_RADIUS - 0.01)
		var enter: float = 0.0
		var leave: float = nearest
		for axis in 2:
			if absf(step[axis]) < 0.0001:
				if origin[axis] <= box.position[axis] or origin[axis] >= box.end[axis]:
					leave = -1.0
				continue
			var a: float = (box.position[axis] - origin[axis]) / step[axis]
			var b: float = (box.end[axis] - origin[axis]) / step[axis]
			enter = maxf(enter, minf(a, b))
			leave = minf(leave, maxf(a, b))
		if enter < leave:
			nearest = enter
			hit = i
	return hit


func _link_corners() -> void:
	const CORNERS: Array[Vector2] = [Vector2(-1, -1), Vector2(1, -1), Vector2(1, 1), Vector2(-1, 1)]
	for pad in _walks.size():
		for c in 4:
			_block_corner.append(CORNERS[c])
			_links.append(PackedInt32Array([pad * 4 + (c + 1) % 4, pad * 4 + (c + 3) % 4]))
	# Join facing corners of neighbouring blocks, where the crosswalks are painted.
	for a in _links.size():
		for b in range(a + 1, _links.size()):
			if a / 4 == b / 4:
				continue
			var gap: Vector3 = corner_point(b, 0.0) - corner_point(a, 0.0)
			var ca: Vector2 = _block_corner[a]
			var cb: Vector2 = _block_corner[b]
			var across_x: bool = absf(gap.x) < 36.0 and absf(gap.z) < 7.0 and ca.x * gap.x > 0.0 and ca.x == -cb.x and ca.y == cb.y
			var across_z: bool = absf(gap.z) < 36.0 and absf(gap.x) < 7.0 and ca.y * gap.z > 0.0 and ca.y == -cb.y and ca.x == cb.x
			if across_x or across_z:
				_links[a].append(b)
				_links[b].append(a)


func _is_crossing(a: int, b: int) -> bool:
	return a / 4 != b / 4

