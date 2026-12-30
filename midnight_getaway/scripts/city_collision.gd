extends RefCounted
class_name CityCollision

## Query live boxes each movement, so deployed/removed roadblocks need no cache
## invalidation. Only local candidates pay for oriented collision/substeps.
static func nearby(pos: Vector3, reach: float, boxes: Array[AABB]) -> Array[AABB]:
	var found: Array[AABB] = []
	for box in boxes:
		if pos.x + reach <= box.position.x or pos.x - reach >= box.end.x:
			continue
		if pos.z + reach <= box.position.z or pos.z - reach >= box.end.z:
			continue
		found.append(box)
	return found

## Oriented vehicle footprint with 20cm rounded bumper corners. Full width and
## length are retained; small corner contacts slide instead of catching on SAT
## axis changes. Four axes handle overlap, closest features handle round corners.
static func push_out(pos: Vector3, yaw: float, half: Vector2, height: float, box: AABB) -> Vector3:
	if box.position.y >= height + CityBuilder.CURB_HEIGHT or box.end.y <= 0.0:
		return Vector3.ZERO
	var side := Vector2(cos(yaw), -sin(yaw))
	var nose := Vector2(sin(yaw), cos(yaw))
	var delta := Vector2(pos.x - box.get_center().x, pos.z - box.get_center().z)
	var wall_half := Vector2(box.size.x, box.size.z) * 0.5
	# Cheap broad phase before SAT.
	var extent := side.abs() * half.x + nose.abs() * half.y
	if absf(delta.x) >= wall_half.x + extent.x or absf(delta.y) >= wall_half.y + extent.y:
		return Vector3.ZERO
	var depth: float = INF
	var normal := Vector2.ZERO
	var rounding: float = minf(.2, half.x * .2)
	var core := half - Vector2.ONE * rounding
	var separated: bool = false
	for axis: Vector2 in [Vector2.RIGHT, Vector2.DOWN, side, nose]:
		var overlap: float = core.x * absf(side.dot(axis)) + core.y * absf(nose.dot(axis)) + wall_half.dot(axis.abs()) - absf(delta.dot(axis))
		if overlap + rounding <= 0.0:
			return Vector3.ZERO
		separated = separated or overlap <= 0.0
		if overlap < depth:
			depth = overlap
			normal = axis * (1.0 if delta.dot(axis) >= 0.0 else -1.0)
	if separated:
		var closest := Vector2.INF
		for corner: Vector2 in [Vector2(-1, -1), Vector2(-1, 1), Vector2(1, -1), Vector2(1, 1)]:
			var car_corner := delta + side * core.x * corner.x + nose * core.y * corner.y
			var gap := car_corner - car_corner.clamp(-wall_half, wall_half)
			if gap.length_squared() < closest.length_squared():
				closest = gap
			var wall_corner := wall_half * corner
			var local := wall_corner - delta
			var on_car := delta + side * clampf(local.dot(side), -core.x, core.x) + nose * clampf(local.dot(nose), -core.y, core.y)
			gap = on_car - wall_corner
			if gap.length_squared() < closest.length_squared():
				closest = gap
		var distance: float = closest.length()
		if distance >= rounding:
			return Vector3.ZERO
		normal = closest / distance if distance > .00001 else normal
		depth = -distance
	return Vector3(normal.x, 0.0, normal.y) * (depth + rounding + .001)
