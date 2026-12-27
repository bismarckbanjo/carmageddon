extends Node3D
class_name CityBuilder

## Builds the dusk/night asphalt street grid, lane markings, sidewalks,
## streetlamps, perimeter walls, and places the building and bus GLBs
## grounded squarely at Y = 0.0 with matching StaticBody3D + AABB collision data.

const ARENA_HALF: float = 126.0
const CURB_HEIGHT: float = 0.24
const BUS_FACING: float = -PI * 0.5 ## The bus model is built along X; this turns its front to +Z.
const ROAD_CENTERS: Array[float] = [-90.0, -30.0, 30.0, 90.0]
const BLOCKS: Array[float] = [-60.0, 0.0, 60.0]
const PAD: float = 34.0 ## Across the raised pavement of a block.
const EDGE_PAD: float = 23.0 ## The blocks along the wall run from the outer road back to it.
const EDGE_WALK: float = 5.0 ## Clear pavement in front of the buildings there.

const CAR_GAP: float = 2.9 ## A car can't get into anything narrower.
const SET_BACK: float = 2.7 ## How far behind the building line a front can be and still count as closing it.
const BOLLARD_STEP: float = 1.9
const BOLLARD_HEIGHT: float = 1.0

const MODELS := "res://assets/city/%s.glb"

# Which way a building's front looks.
const S: float = 0.0
const E: float = PI * 0.5
const N: float = PI
const W: float = -PI * 0.5

## What stands on each block: [model, left, back, right, front of its plot in metres from the
## middle of the block (X, then Z), which way it looks]. _place_in_plot() makes it fill the plot.
const DOWNTOWN := {
	Vector2(-60, -60): [
		["high_rise", -13.8, -13.8, 13.8, 0.4, N],
		["tenement", -13.8, 2.4, -3.9, 13.8, S],
		["market", 1.0, 2.4, 13.8, 13.8, E],
	],
	Vector2(0, -60): [
		["offices", -13.8, -13.8, -0.9, -4.0, N],
		["town_station", 0.9, -13.8, 13.8, -4.0, N],
		["city_hall", -13.8, -1.0, 13.8, 11.5, S],
	],
	Vector2(60, -60): [
		["worn_flats", -13.8, -13.8, 8.0, -2.8, N],
		["cinema", -13.8, -1.6, 1.6, 13.8, W],
		["corner_flats", 3.4, -1.6, 13.8, 13.8, S],
	],
	Vector2(-60, 0): [
		["corner_shop", -13.8, -13.8, -7.4, -4.8, N],
		["mini_mart", -4.5, -13.8, 4.5, -4.8, N],
		["night_shop", 5.0, -13.8, 13.8, -4.8, N],
		["police_station", -13.8, -3.4, 13.8, 13.8, S],
	],
	Vector2(0, 0): [
		["empire_state", -13.8, -13.8, 13.8, 1.0, N],
		["clinic", -13.8, 3.0, 0.6, 13.8, S],
		["small_clinic", 2.6, 3.0, 13.8, 13.8, S],
	],
	Vector2(60, 0): [
		["hotel", -13.8, -13.8, 3.6, 13.8, W],
		["night_shop", 5.4, -13.8, 13.8, -5.4, E],
		["corner_shop", 5.4, -3.2, 13.8, 3.2, E],
		["market", 5.4, 5.0, 13.8, 13.8, E],
	],
	Vector2(-60, 60): [
		["bank", -13.8, -13.8, 0.6, 5.0, N],
		["tile_offices", -13.8, 6.6, 0.6, 13.8, S],
		["balcony_flats", 3.0, -13.8, 13.8, -0.8, E],
		["tenement", 3.0, 0.8, 13.8, 13.8, E],
	],
	Vector2(0, 60): [
		["parking_garage", -13.8, -13.8, 13.8, 3.4, N],
		["grocery", -13.8, 5.0, -5.0, 13.8, S],
		["mini_mart", -4.4, 5.0, 4.4, 13.8, S],
		["small_clinic", 5.0, 5.0, 13.8, 13.8, S],
	],
	Vector2(60, 60): [
		["brick_flats", -13.8, -13.8, 3.0, -0.6, N],
		["red_flats", 4.4, -13.8, 13.8, -0.6, E],
		["panel_flats", -13.8, 1.2, -0.6, 13.8, W],
		["balcony_flats", 1.4, 1.2, 13.8, 13.8, S],
	],
}

## The blocks along the wall, seen from the road with the city behind you, left to right:
## [model, left, right]. Listed by the side of town they stand on, then by block.
const EDGE := {
	N: [
		[["hospital", -16.0, 1.0], ["balcony_flats", 3.0, 16.0]],
		[["fire_station", -16.0, 16.0]],
		[["panel_flats", -16.0, -0.5], ["red_flats", 1.0, 16.0]],
	],
	E: [
		[["corner_flats", -16.0, -4.5], ["hospital", -2.0, 16.0]],
		[["high_rise", -16.0, 16.0]],
		[["town_station", -16.0, 1.0], ["tenement", 3.0, 16.0]],
	],
	S: [
		[["brick_towers", -16.0, 0.0], ["offices", 1.5, 16.0]],
		[["worn_flats", -16.0, 16.0]],
		[["gas_station", -16.0, 1.0], ["corner_flats", 4.0, 16.0]],
	],
	W: [
		[["tile_offices", -16.0, 1.0], ["panel_flats", 2.0, 16.0]],
		[["warehouse", -16.0, 0.5], ["grocery", 1.5, 16.0]],
		[["brick_flats", -16.0, 1.0], ["red_flats", 2.0, 16.0]],
	],
}
## Between those blocks, where each street meets the outer road, left to right.
const STREET_ENDS := {
	N: ["brick_flats", "gas_station", "worn_flats", "parking_garage"],
	E: ["warehouse", "hotel", "brick_towers", "hospital"],
	S: ["red_flats", "parking_garage", "town_station", "high_rise"],
	W: ["hospital", "worn_flats", "brick_flats", "fire_station"],
}
const CORNERS := {
	Vector2(-1, -1): ["hotel_tower", E],
	Vector2(1, -1): ["brick_towers", W],
	Vector2(1, 1): ["hotel_tower", W],
	Vector2(-1, 1): ["offices", E],
}

## Behind the wall, along each side.
const SKYLINE := ["brick_towers", "hotel_tower", "tall_flats", "empire_state", "high_rise", "hotel_tower", "panel_flats"]
const SKYLINE_AT: Array[float] = [-90.0, -60.0, -30.0, 0.0, 30.0, 60.0, 90.0]
const SKYLINE_FRONT: float = 131.0
const SKYLINE_WIDTH: float = 29.0
const SKYLINE_HEIGHT: float = 78.0


var colliders: Array[AABB] = [] ## Buildings and buses
var barriers: Array[AABB] = [] ## Rows of bollards: they stop cars, but not people or views
var sidewalks: Array[Rect2] = [] ## Raised pavement of each block, in XZ
var walks: Array[Rect2] = [] ## The part of each that people walk around
var lamp_posts := PackedVector2Array()
var _templates: Dictionary = {}
var _sizes: Dictionary = {} ## Model -> its size as it comes, front towards +Z

## Returns everything that stops a car.
func build_city() -> Array[AABB]:
	colliders.clear()
	barriers.clear()
	sidewalks.clear()
	walks.clear()
	lamp_posts.clear()
	_build_ground_and_markings()
	_build_sidewalks_and_lamps()
	_build_perimeter_walls()
	_load_templates()
	_fill_blocks()
	_fill_edge()
	_close_gaps()
	_place_skyline()
	_park_buses()
	return colliders + barriers

func _build_ground_and_markings() -> void:
	var ground := MeshInstance3D.new()
	var plane := PlaneMesh.new()
	plane.size = Vector2.ONE * (ARENA_HALF * 2.0 + 110.0)
	ground.mesh = plane

	var gmat := StandardMaterial3D.new()
	gmat.albedo_color = Color(0.11, 0.13, 0.18)
	gmat.roughness = 0.88
	gmat.metallic = 0.08
	ground.material_override = gmat
	add_child(ground)

	# Double yellow centerlines along the 4x4 avenues
	var yellow_mat := StandardMaterial3D.new()
	yellow_mat.albedo_color = Color(0.98, 0.75, 0.15)
	yellow_mat.emission_enabled = true
	yellow_mat.emission = Color(0.98, 0.75, 0.15)
	yellow_mat.emission_energy_multiplier = 0.35

	var white_mat := StandardMaterial3D.new()
	white_mat.albedo_color = Color(0.88, 0.91, 0.94)
	white_mat.roughness = 0.8

	for pos in ROAD_CENTERS:
		for off in [-0.28, 0.28]:
			var ns := MeshInstance3D.new()
			var nsm := BoxMesh.new()
			nsm.size = Vector3(0.18, 0.02, ARENA_HALF * 2.0)
			ns.mesh = nsm
			ns.position = Vector3(pos + off, 0.01, 0.0)
			ns.material_override = yellow_mat
			add_child(ns)

			var ew := MeshInstance3D.new()
			var ewm := BoxMesh.new()
			ewm.size = Vector3(ARENA_HALF * 2.0, 0.02, 0.18)
			ew.mesh = ewm
			ew.position = Vector3(0.0, 0.012, pos + off)
			ew.material_override = yellow_mat
			add_child(ew)

	# Crosswalk stripes at intersections
	for rx in ROAD_CENTERS:
		for rz in ROAD_CENTERS:
			for i in range(-3, 4):
				for sdir in [-1.0, 1.0]:
					var stripe := MeshInstance3D.new()
					var sm := BoxMesh.new()
					sm.size = Vector3(0.68, 0.02, 3.0)
					stripe.mesh = sm
					stripe.position = Vector3(rx + i * 2.1, 0.014, rz + sdir * 12.8)
					stripe.material_override = white_mat
					add_child(stripe)

func _build_sidewalks_and_lamps() -> void:
	var curb_mat := StandardMaterial3D.new()
	curb_mat.albedo_color = Color(0.20, 0.25, 0.33)
	curb_mat.roughness = 0.9

	var pole_mat := StandardMaterial3D.new()
	pole_mat.albedo_color = Color(0.28, 0.33, 0.41)
	pole_mat.metallic = 0.65
	pole_mat.roughness = 0.4

	var bulb_mat := StandardMaterial3D.new()
	bulb_mat.albedo_color = Color(1.0, 0.92, 0.62)
	bulb_mat.emission_enabled = true
	bulb_mat.emission = Color(1.0, 0.88, 0.55)
	bulb_mat.emission_energy_multiplier = 2.6

	var add_block := func(pad: Rect2, lamps: Array, lights: int) -> void:
		var curb := MeshInstance3D.new()
		var cm := BoxMesh.new()
		cm.size = Vector3(pad.size.x, CURB_HEIGHT, pad.size.y)
		curb.mesh = cm
		curb.position = Vector3(pad.get_center().x, CURB_HEIGHT * 0.5, pad.get_center().y)
		curb.material_override = curb_mat
		add_child(curb)
		sidewalks.append(pad)

		for i in lamps.size():
			var at: Vector2 = lamps[i]
			var pole := MeshInstance3D.new()
			var pm := CylinderMesh.new()
			pm.top_radius = 0.14
			pm.bottom_radius = 0.19
			pm.height = 8.2
			pole.mesh = pm
			pole.position = Vector3(at.x, 4.1, at.y)
			pole.material_override = pole_mat
			lamp_posts.append(at)
			add_child(pole)

			var bulb := MeshInstance3D.new()
			var bm := SphereMesh.new()
			bm.radius = 0.36
			bm.height = 0.72
			bulb.mesh = bm
			bulb.position = Vector3(at.x, 8.3, at.y)
			bulb.material_override = bulb_mat
			add_child(bulb)

			# Only a few really give light, to keep the light count down
			if i < lights:
				var lamp := OmniLight3D.new()
				lamp.position = Vector3(at.x, 7.8, at.y)
				lamp.light_color = Color(1.0, 0.85, 0.56)
				lamp.light_energy = 1.6
				lamp.omni_range = 18.0
				add_child(lamp)

	for bx in BLOCKS:
		for bz in BLOCKS:
			var middle := Vector2(bx, bz)
			var pad := Rect2(middle - Vector2.ONE * PAD * 0.5, Vector2.ONE * PAD)
			var lamps: Array = [Vector2(-1, -1), Vector2(-1, 1), Vector2(1, -1), Vector2(1, 1)].map(
					func(corner: Vector2) -> Vector2: return middle + corner * (PAD * 0.5 - 1.0))
			add_block.call(pad, lamps, 4 if middle == Vector2.ZERO else 1)
			walks.append(pad)

	var front: float = ARENA_HALF - EDGE_PAD
	for side: float in EDGE:
		for along in BLOCKS:
			add_block.call(_on_edge(side, along - PAD * 0.5, along + PAD * 0.5, front, ARENA_HALF),
					[-1.0, 1.0].map(func(end: float) -> Vector2:
						return _on_edge(side, along + end * 16.0, along + end * 16.0, front + 1.0, front + 1.0).position), 0)
			walks.append(_on_edge(side, along - PAD * 0.5, along + PAD * 0.5, front, front + EDGE_WALK))
		for along in ROAD_CENTERS:
			var half: float = (60.0 - PAD) * 0.5
			add_block.call(_on_edge(side, along - half, along + half, front, ARENA_HALF), [], 0)
	for corner: Vector2 in CORNERS:
		var middle: Vector2 = corner * (front + EDGE_PAD * 0.5)
		add_block.call(Rect2(middle - Vector2.ONE * EDGE_PAD * 0.5, Vector2.ONE * EDGE_PAD), [corner * (front + 1.0)], 0)


## A box on one side of town: from `left` to `right` as seen looking out from the middle,
## and from `near` to `far` out from it.
func _on_edge(side: float, left: float, right: float, near: float, far: float) -> Rect2:
	var out := Vector2(roundf(sin(side)), roundf(cos(side)))
	var across := Vector2(-out.y, out.x)
	var a: Vector2 = across * left + out * near
	var b: Vector2 = across * right + out * far
	return Rect2(a, b - a).abs()

func _build_perimeter_walls() -> void:
	var wall_mat := StandardMaterial3D.new()
	wall_mat.albedo_color = Color(0.12, 0.16, 0.23)
	wall_mat.roughness = 0.7

	var strip_mat := StandardMaterial3D.new()
	strip_mat.albedo_color = Color(0.96, 0.62, 0.04)
	strip_mat.emission_enabled = true
	strip_mat.emission = Color(0.96, 0.62, 0.04)
	strip_mat.emission_energy_multiplier = 1.8

	var wall_len: float = ARENA_HALF * 2.0 + 4.0
	var walls := [
		[Vector3(0, 1.2, -ARENA_HALF - 1.5), Vector3(wall_len, 2.4, 3.0)],
		[Vector3(0, 1.2,  ARENA_HALF + 1.5), Vector3(wall_len, 2.4, 3.0)],
		[Vector3(-ARENA_HALF - 1.5, 1.2, 0), Vector3(3.0, 2.4, wall_len)],
		[Vector3( ARENA_HALF + 1.5, 1.2, 0), Vector3(3.0, 2.4, wall_len)],
	]
	for w in walls:
		var wi := MeshInstance3D.new()
		var wm := BoxMesh.new()
		wm.size = w[1]
		wi.mesh = wm
		wi.position = w[0]
		wi.material_override = wall_mat
		add_child(wi)

		var si := MeshInstance3D.new()
		var sm := BoxMesh.new()
		sm.size = Vector3(w[1].x + 0.1, 0.25, w[1].z + 0.1)
		si.mesh = sm
		si.position = Vector3(w[0].x, 2.35, w[0].z)
		si.material_override = strip_mat
		add_child(si)

func _load_templates() -> void:
	var keys: Array = ["city_bus"]
	for plots: Array in DOWNTOWN.values():
		keys.append_array(plots.map(func(plot: Array) -> String: return plot[0]))
	for blocks: Array in EDGE.values():
		for plots: Array in blocks:
			keys.append_array(plots.map(func(plot: Array) -> String: return plot[0]))
	keys.append_array(CORNERS.values().map(func(plot: Array) -> String: return plot[0]))
	for ends: Array in STREET_ENDS.values():
		keys.append_array(ends)
	keys.append_array(SKYLINE)
	for key: String in keys:
		if _templates.has(key):
			continue
		var res := load(MODELS % key) as PackedScene
		if res == null:
			push_warning("CityBuilder: Could not load %s" % key)
			continue
		_templates[key] = res
		var sample := res.instantiate() as Node3D
		add_child(sample)
		_sizes[key] = _compute_world_aabb(sample).size
		sample.free()


func _fill_blocks() -> void:
	for middle: Vector2 in DOWNTOWN:
		for plot: Array in DOWNTOWN[middle]:
			var from := Vector2(plot[1], plot[2])
			_place_in_plot(plot[0], Rect2(middle + from, Vector2(plot[3], plot[4]) - from), plot[5], true)


func _fill_edge() -> void:
	var front: float = ARENA_HALF - EDGE_PAD + EDGE_WALK
	var back: float = ARENA_HALF - 0.4
	for side: float in EDGE:
		for i in BLOCKS.size():
			for plot: Array in EDGE[side][i]:
				_place_in_plot(plot[0], _on_edge(side, BLOCKS[i] + float(plot[1]), BLOCKS[i] + float(plot[2]), front, back), side + PI, true)
		for i in ROAD_CENTERS.size():
			_place_in_plot(STREET_ENDS[side][i], _on_edge(side, ROAD_CENTERS[i] - 12.4, ROAD_CENTERS[i] + 12.4, front, back), side + PI, true)
	for corner: Vector2 in CORNERS:
		var plot := Rect2(corner * front, corner * (back - front)).abs()
		_place_in_plot(CORNERS[corner][0], plot, CORNERS[corner][1], true)


## Puts bollards across every opening between buildings that a car could get stuck in.
func _close_gaps() -> void:
	var spots: Array[Vector3] = []
	for middle: Vector2 in DOWNTOWN:
		var built := Rect2(middle - Vector2.ONE * 13.8, Vector2.ONE * 27.6)
		_close_side(spots, built.position, Vector2.RIGHT, 27.6)
		_close_side(spots, built.position + Vector2(27.6, 0.0), Vector2.DOWN, 27.6)
		_close_side(spots, built.end, Vector2.LEFT, 27.6)
		_close_side(spots, built.position + Vector2(0.0, 27.6), Vector2.UP, 27.6)
	var front: float = ARENA_HALF - EDGE_PAD + EDGE_WALK
	for side: float in EDGE:
		var out := Vector2(roundf(sin(side)), roundf(cos(side)))
		var across := Vector2(-out.y, out.x)
		_close_side(spots, (out - across) * front, across, front * 2.0)

	var post := CylinderMesh.new()
	post.top_radius = 0.13
	post.bottom_radius = 0.15
	post.height = BOLLARD_HEIGHT
	post.radial_segments = 10
	post.rings = 1
	var mat := StandardMaterial3D.new()
	mat.albedo_color = Color(0.78, 0.62, 0.2)
	mat.roughness = 0.6
	post.material = mat
	var row := MultiMesh.new()
	row.transform_format = MultiMesh.TRANSFORM_3D
	row.mesh = post
	row.instance_count = spots.size()
	for i in spots.size():
		row.set_instance_transform(i, Transform3D(Basis.IDENTITY, spots[i]))
	var posts := MultiMeshInstance3D.new()
	posts.multimesh = row
	add_child(posts)


## Closes the openings along one side of a block, walking `length` metres from `from`.
func _close_side(spots: Array[Vector3], from: Vector2, along: Vector2, length: float) -> void:
	const STEP: float = 0.2
	var steps: int = roundi(length / STEP)
	var opened: int = 0
	for i in steps + 1:
		if i < steps and not _built_near(from + along * (i + 0.5) * STEP, along):
			continue
		var wide: float = (i - opened) * STEP
		if wide > CAR_GAP:
			var a: Vector2 = from + along * opened * STEP
			var b: Vector2 = from + along * i * STEP
			var box := Rect2(a, b - a).abs().grow(0.15)
			barriers.append(AABB(Vector3(box.position.x, 0.0, box.position.y), Vector3(box.size.x, BOLLARD_HEIGHT + CURB_HEIGHT, box.size.y)))
			var posts: int = ceili(wide / BOLLARD_STEP)
			for n in posts:
				var at: Vector2 = a.lerp(b, (n + 0.5) / posts)
				spots.append(Vector3(at.x, CURB_HEIGHT + BOLLARD_HEIGHT * 0.5, at.y))
		opened = i + 1


## Whether a building stands at this point of a side, or just behind it.
func _built_near(at: Vector2, along: Vector2) -> bool:
	var set_back: Vector2 = Vector2(absf(along.y), absf(along.x)) * SET_BACK
	for box in colliders:
		if Rect2(box.position.x, box.position.z, box.size.x, box.size.z).grow_individual(set_back.x, set_back.y, set_back.x, set_back.y).has_point(at):
			return true
	return false


func _place_skyline() -> void:
	var turn: int = 0
	for side: float in EDGE:
		for i in SKYLINE_AT.size():
			var key: String = SKYLINE[(i + turn) % SKYLINE.size()]
			_place_in_plot(key, _on_edge(side, SKYLINE_AT[i] - SKYLINE_WIDTH * 0.5, SKYLINE_AT[i] + SKYLINE_WIDTH * 0.5, SKYLINE_FRONT, SKYLINE_FRONT + 40.0),
					side + PI, false, SKYLINE_HEIGHT)
		turn += 2


## Makes a building as big as its plot allows, up against the front of it.
func _place_in_plot(key: String, plot: Rect2, facing: float, add_collider: bool, tallest: float = INF) -> void:
	if not _sizes.has(key):
		return
	var size: Vector3 = _sizes[key]
	var front := Vector2(roundf(sin(facing)), roundf(cos(facing)))
	var sideways: bool = front.x != 0.0
	var room: Vector2 = Vector2(plot.size.y, plot.size.x) if sideways else plot.size
	var grow: float = minf(minf(room.x / size.x, room.y / size.z), tallest / size.y)
	var spare: float = room.y - size.z * grow
	_place_model(key, plot.get_center() + front * spare * 0.5, size.y * grow, facing, add_collider, 0.3)


func _park_buses() -> void:
	# Buses parked along the curb, clear of the junctions and lanes (~3.95m tall / ~11.4m long relative to ~5.2m cars)
	var buses := [
		[Vector2(40.2,  -8), PI],
		[Vector2(-40.2,   8), 0.0],
		[Vector2(  8,  40.2), PI * 0.5],
		[Vector2(-70, -40.2), -PI * 0.5],
	]
	for b in buses:
		_place_model("city_bus", b[0], 3.95, float(b[1]) + BUS_FACING, true, 0.15)

func _place_model(key: String, xz: Vector2, target_height: float, rot_y: float, add_collider: bool, shrink: float) -> void:
	if not _templates.has(key):
		return
	var packed: PackedScene = _templates[key] as PackedScene
	var inst := packed.instantiate() as Node3D
	add_child(inst)

	var raw_box: AABB = _compute_world_aabb(inst)
	var s: float = target_height / maxf(raw_box.size.y, 0.01)
	inst.scale = Vector3(s, s, s)
	inst.rotation = Vector3(0.0, rot_y, 0.0)

	var scaled_box: AABB = _compute_world_aabb(inst)
	var center: Vector3 = scaled_box.position + scaled_box.size * 0.5
	inst.position = Vector3(xz.x - center.x, -scaled_box.position.y, xz.y - center.z)

	if add_collider:
		var wb: AABB = _compute_world_aabb(inst)
		var col_pos := Vector3(wb.position.x + shrink, 0.0, wb.position.z + shrink)
		var col_size := Vector3(maxf(0.5, wb.size.x - shrink * 2.0), maxf(1.0, wb.size.y), maxf(0.5, wb.size.z - shrink * 2.0))
		var col_aabb := AABB(col_pos, col_size)
		colliders.append(col_aabb)

		# Also attach a real StaticBody3D + BoxShape3D for Godot physics/raycasts
		var body := StaticBody3D.new()
		body.position = col_pos + col_size * 0.5
		var shape := CollisionShape3D.new()
		var box_shape := BoxShape3D.new()
		box_shape.size = col_size
		shape.shape = box_shape
		body.add_child(shape)
		add_child(body)

func _compute_world_aabb(root: Node3D) -> AABB:
	var has_box: bool = false
	var combined := AABB()
	var stack: Array[Node] = [root]
	while not stack.is_empty():
		var cur: Node = stack.pop_back()
		if cur is MeshInstance3D:
			var mi := cur as MeshInstance3D
			if mi.mesh != null:
				var local_box: AABB = mi.mesh.get_aabb()
				var xf: Transform3D = mi.global_transform
				var transformed: AABB = xf * local_box
				if not has_box:
					combined = transformed
					has_box = true
				else:
					combined = combined.merge(transformed)
		for child in cur.get_children():
			stack.append(child)
	return combined if has_box else AABB(Vector3(-1, 0, -1), Vector3(2, 2, 2))
