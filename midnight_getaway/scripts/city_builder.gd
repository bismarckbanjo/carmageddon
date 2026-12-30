extends Node3D
class_name CityBuilder

## Builds the dusk/night asphalt street grid, lane markings, sidewalks,
## streetlamps, perimeter walls, and places the building and bus GLBs
## grounded on the pavement with shared StaticBody3D + profiled AABB collision data.

const ARENA_HALF: float = 186.0
const CURB_HEIGHT: float = 0.24
const BUS_FACING: float = -PI * 0.5 ## The bus model is built along X; this turns its front to +Z.
const ROAD_CENTERS: Array[float] = [-150.0, -90.0, -30.0, 30.0, 90.0, 150.0]
const BLOCKS: Array[float] = [-120.0, -60.0, 0.0, 60.0, 120.0]
const PAD: float = 34.0 ## Across the raised pavement of a block.
const EDGE_PAD: float = 23.0 ## The blocks along the wall run from the outer road back to it.
const EDGE_WALK: float = 5.0 ## Clear pavement in front of the buildings there.

const CAR_GAP: float = 2.9 ## A car can't get into anything narrower.
const SET_BACK: float = 2.7 ## How far behind the building line a front can be and still count as closing it.
const BOLLARD_STEP: float = 1.9
const BOLLARD_HEIGHT: float = 1.0

const MODELS := "res://assets/city_expansion/%s.glb"
const BUS_MODEL := "res://assets/city/city_bus.glb"

# Which way a building's front looks.
const S: float = 0.0
const E: float = PI * 0.5
const N: float = PI
const W: float = -PI * 0.5

## What stands on each block: [model, left, back, right, front of its plot in metres from the
## middle of the block (X, then Z), which way it looks]. _place_in_plot() makes it fill the plot.
const DOWNTOWN := {
	Vector2(-120, -120): [["brownstone", -13.8, -13.8, 13.8, -1.0, N], ["brick_apartments", -13.8, 1.0, 13.8, 13.8, S]],
	Vector2(-60, -120): [["brick_apartments", -13.8, -13.8, 13.8, -1.0, N], ["deli", -13.8, 1.0, 13.8, 13.8, S]],
	Vector2(0, -120): [["tower", -13.8, -13.8, 13.8, -1.0, N], ["brownstone", -13.8, 1.0, 13.8, 13.8, S]],
	Vector2(60, -120): [["brownstone", -13.8, -13.8, 13.8, -1.0, N], ["corner", -13.8, 1.0, 13.8, 13.8, S]],
	Vector2(120, -120): [["brick_apartments", -13.8, -13.8, 13.8, -1.0, N], ["brownstone", -13.8, 1.0, 13.8, 13.8, S]],
	Vector2(-120, -60): [["corner", -13.8, -13.8, 13.8, -1.0, N], ["cafe", -13.8, 1.0, 13.8, 13.8, S]],
	Vector2(-60, -60): [["tower", -13.8, -13.8, 13.8, -1.0, N], ["deli", -13.8, 1.0, 13.8, 13.8, S]],
	Vector2(0, -60): [["hospital", -13.8, -13.8, 13.8, -1.0, N], ["cafe", -13.8, 1.0, 13.8, 13.8, S]],
	Vector2(60, -60): [["tower", -13.8, -13.8, 13.8, -1.0, N], ["pizzeria", -13.8, 1.0, 13.8, 13.8, S]],
	Vector2(120, -60): [["brownstone", -13.8, -13.8, 13.8, -1.0, N], ["liquor", -13.8, 1.0, 13.8, 13.8, S]],
	Vector2(-120, 0): [["auto_shop", -13.8, -13.8, 13.8, -1.0, N], ["gas", -13.8, 1.0, 13.8, 13.8, S]],
	Vector2(-60, 0): [["corner", -13.8, -13.8, 13.8, -1.0, N], ["liquor", -13.8, 1.0, 13.8, 13.8, S]],
	Vector2(0, 0): [["tower", -13.8, -13.8, 13.8, -1.0, N], ["corner", -13.8, 1.0, 13.8, 13.8, S]],
	Vector2(60, 0): [["pizzeria", -13.8, -13.8, 13.8, -1.0, N], ["cafe", -13.8, 1.0, 13.8, 13.8, S]],
	Vector2(120, 0): [["hospital", -13.8, -13.8, 13.8, -1.0, N]],
	Vector2(-120, 60): [["warehouse", -13.8, -13.8, 13.8, -1.0, N], ["auto_shop", -13.8, 1.0, 13.8, 13.8, S]],
	Vector2(-60, 60): [["gas", -13.8, -13.8, 13.8, -1.0, N], ["liquor", -13.8, 1.0, 13.8, 13.8, S]],
	Vector2(0, 60): [["corner", -13.8, -13.8, 13.8, -1.0, N], ["cafe", -13.8, 1.0, 13.8, 13.8, S]],
	Vector2(60, 60): [["brick_apartments", -13.8, -13.8, 13.8, -1.0, N], ["deli", -13.8, 1.0, 13.8, 13.8, S]],
	Vector2(120, 60): [["brownstone", -13.8, -13.8, 13.8, -1.0, N], ["pizzeria", -13.8, 1.0, 13.8, 13.8, S]],
	Vector2(-120, 120): [["warehouse", -13.8, -13.8, 13.8, -1.0, N], ["gas", -13.8, 1.0, 13.8, 13.8, S]],
	Vector2(-60, 120): [["auto_shop", -13.8, -13.8, 13.8, -1.0, N], ["warehouse", -13.8, 1.0, 13.8, 13.8, S]],
	Vector2(0, 120): [["warehouse", -13.8, -13.8, 13.8, -1.0, N], ["corner", -13.8, 1.0, 13.8, 13.8, S]],
	Vector2(60, 120): [["deli", -13.8, -13.8, 13.8, -1.0, N], ["brownstone", -13.8, 1.0, 13.8, 13.8, S]],
	Vector2(120, 120): [["brick_apartments", -13.8, -13.8, 13.8, -1.0, N], ["corner", -13.8, 1.0, 13.8, 13.8, S]],
}

const EDGE := {
 N: [[["brownstone", -16.0, 16.0]], [["brick_apartments", -16.0, 16.0]], [["hospital", -16.0, 16.0]], [["tower", -16.0, 16.0]], [["brownstone", -16.0, 16.0]]],
 E: [[["tower", -16.0, 16.0]], [["corner", -16.0, 16.0]], [["hospital", -16.0, 16.0]], [["brick_apartments", -16.0, 16.0]], [["deli", -16.0, 16.0]]],
 S: [[["warehouse", -16.0, 16.0]], [["auto_shop", -16.0, 16.0]], [["gas", -16.0, 16.0]], [["corner", -16.0, 16.0]], [["brick_apartments", -16.0, 16.0]]],
 W: [[["brownstone", -16.0, 16.0]], [["liquor", -16.0, 16.0]], [["auto_shop", -16.0, 16.0]], [["warehouse", -16.0, 16.0]], [["gas", -16.0, 16.0]]],
}
const STREET_ENDS := {
 N: ["deli", "brownstone", "tower", "brick_apartments", "corner", "hospital"],
 E: ["tower", "pizzeria", "hospital", "corner", "brownstone", "deli"],
 S: ["warehouse", "auto_shop", "gas", "liquor", "corner", "brick_apartments"],
 W: ["brownstone", "cafe", "auto_shop", "warehouse", "gas", "warehouse"],
}
const CORNERS := {
 Vector2(-1, -1): ["tower", E], Vector2(1, -1): ["tower", W],
 Vector2(1, 1): ["brick_apartments", W], Vector2(-1, 1): ["warehouse", E],
}
const SKYLINE := ["tower", "brick_apartments", "brownstone", "tower", "hospital"]
const SKYLINE_AT: Array[float] = [-150.0, -120.0, -90.0, -60.0, -30.0, 0.0, 30.0, 60.0, 90.0, 120.0, 150.0]
const SKYLINE_FRONT: float = ARENA_HALF + 5.0
const SKYLINE_WIDTH: float = 29.0
const SKYLINE_HEIGHT: float = 78.0
const STREET_PROPS := ["stop", "speed", "signal", "cone", "barrier", "street_sign"]
const BUILDING_HEIGHTS := {
	"brownstone": 26.0, "brick_apartments": 20.0, "deli": 24.0,
	"cafe": 10.0, "corner": 28.0, "gas": 6.0, "warehouse": 12.0,
	"pizzeria": 10.0, "tower": 64.0, "hospital": 30.0,
	"auto_shop": 7.0, "liquor": 10.0,
}


var colliders: Array[AABB] = [] ## Actual solid pieces, including elevated roofs
var _building_envelopes: Array[AABB] = [] ## Placement only: preserves existing bollard layout
var barriers: Array[AABB] = [] ## Rows of bollards: they stop cars, but not people or views
var sidewalks: Array[Rect2] = [] ## Raised pavement of each block, in XZ
var walks: Array[Rect2] = [] ## The part of each that people walk around
var lamp_posts := PackedVector2Array()
var _templates: Dictionary = {}
var _sizes: Dictionary = {} ## Model -> its size as it comes, front towards +Z

## Returns everything that stops a car.
func build_city() -> Array[AABB]:
	colliders.clear()
	_building_envelopes.clear()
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
	_place_street_props()
	for post in lamp_posts:
		_add_solid(AABB(Vector3(post.x - 0.19, 0.0, post.y - 0.19), Vector3(0.38, 8.2, 0.38)))
	_batch_street_meshes()
	return colliders + barriers

func _build_ground_and_markings() -> void:
	var ground := MeshInstance3D.new()
	var plane := PlaneMesh.new()
	plane.size = Vector2.ONE * (ARENA_HALF * 2.0 + 110.0)
	ground.mesh = plane

	var gmat := StandardMaterial3D.new()
	gmat.texture_filter = BaseMaterial3D.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS_ANISOTROPIC
	gmat.albedo_color = Color(0.68, 0.72, 0.79)
	gmat.albedo_texture = load("res://assets/surfaces/clean_asphalt.jpg")
	gmat.uv1_scale = Vector3.ONE * (ARENA_HALF * 2.0 + 110.0) / 6.0
	gmat.roughness = 0.88
	gmat.metallic = 0.08
	ground.material_override = gmat
	add_child(ground)

	# Hospital garden and grassy belt behind the perimeter skyline.
	var grass := StandardMaterial3D.new()
	grass.texture_filter = BaseMaterial3D.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS_ANISOTROPIC
	grass.albedo_texture = load("res://assets/surfaces/grass_ground.jpg")
	grass.albedo_color = Color(0.65, 0.72, 0.65)
	grass.roughness = 1.0
	grass.uv1_triplanar = true
	grass.uv1_world_triplanar = true
	grass.uv1_scale = Vector3.ONE / 4.0
	for bed: Rect2 in [Rect2(108.0, 2.0, 24.0, 10.0),
			Rect2(-241, -241, 482, 54), Rect2(-241, 187, 482, 54),
			Rect2(-241, -187, 54, 374), Rect2(187, -187, 54, 374)]:
		var lawn := MeshInstance3D.new()
		var lawn_mesh := PlaneMesh.new()
		lawn_mesh.size = bed.size
		lawn.mesh = lawn_mesh
		lawn.position = Vector3(bed.get_center().x, CURB_HEIGHT + 0.015 if bed.position.x == 108.0 else 0.015, bed.get_center().y)
		lawn.material_override = grass
		add_child(lawn)

	# Double yellow centerlines along the six avenues in each direction.
	var yellow_mat := StandardMaterial3D.new()
	yellow_mat.albedo_color = Color(0.98, 0.75, 0.15)
	yellow_mat.emission_enabled = true
	yellow_mat.emission = Color(0.98, 0.75, 0.15)
	yellow_mat.emission_energy_multiplier = 0.35

	var white_mat := StandardMaterial3D.new()
	white_mat.albedo_color = Color(0.88, 0.91, 0.94)
	white_mat.roughness = 0.8

	# Leave the junction boxes clear of centerlines.
	var endpoints: Array[float] = [-ARENA_HALF]
	endpoints.append_array(ROAD_CENTERS)
	endpoints.append(ARENA_HALF)
	for pos in ROAD_CENTERS:
		for segment in endpoints.size() - 1:
			var start: float = endpoints[segment] + 14.5
			var finish: float = endpoints[segment + 1] - 14.5
			for off in [-0.28, 0.28]:
				for horizontal in [false, true]:
					var line := MeshInstance3D.new()
					var mesh := BoxMesh.new()
					mesh.size = Vector3(finish - start, 0.02, 0.18) if horizontal else Vector3(0.18, 0.02, finish - start)
					line.mesh = mesh
					line.position = Vector3((start + finish) * 0.5, 0.012, pos + off) if horizontal else Vector3(pos + off, 0.012, (start + finish) * 0.5)
					line.material_override = yellow_mat
					add_child(line)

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
					var across := MeshInstance3D.new()
					across.mesh = sm
					across.rotation.y = PI * 0.5
					across.position = Vector3(rx + sdir * 12.8, 0.014, rz + i * 2.1)
					across.material_override = white_mat
					add_child(across)

func _build_sidewalks_and_lamps() -> void:
	var curb_mat := StandardMaterial3D.new()
	curb_mat.texture_filter = BaseMaterial3D.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS_ANISOTROPIC
	curb_mat.albedo_color = Color(0.62, 0.66, 0.73)
	curb_mat.albedo_texture = load("res://assets/surfaces/brick_pavement_03.jpg")
	curb_mat.uv1_triplanar = true
	curb_mat.uv1_world_triplanar = true
	curb_mat.uv1_scale = Vector3.ONE / 3.0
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
		if pad.get_center().x <= -60.0 and pad.get_center().y >= 60.0:
			var industrial := curb_mat.duplicate() as StandardMaterial3D
			industrial.albedo_texture = load("res://assets/surfaces/asphalt_06.jpg")
			curb.material_override = industrial
		add_child(curb)
		sidewalks.append(pad)

		for i in lamps.size():
			var at: Vector2 = lamps[i]
			var pole := MeshInstance3D.new()
			var pm := CylinderMesh.new()
			pm.top_radius = 0.14
			pm.bottom_radius = 0.19
			pm.height = 8.2
			pm.radial_segments = 8
			pm.rings = 1
			pole.mesh = pm
			pole.position = Vector3(at.x, 4.1, at.y)
			pole.material_override = pole_mat
			lamp_posts.append(at)
			add_child(pole)

			var bulb := MeshInstance3D.new()
			var bm := SphereMesh.new()
			bm.radius = 0.36
			bm.radial_segments = 8
			bm.rings = 4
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
			add_block.call(pad, lamps, 4 if middle == Vector2.ZERO else (1 if absf(bx) <= 60.0 and absf(bz) <= 60.0 else 0))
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
	keys.append_array(STREET_PROPS)
	for key: String in keys:
		if _templates.has(key):
			continue
		var path: String = BUS_MODEL if key == "city_bus" else MODELS % key
		var res := load(path) as PackedScene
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
	mat.albedo_color = Color(0.22, 0.25, 0.29)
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
	for box in _building_envelopes:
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
	tallest = minf(tallest, BUILDING_HEIGHTS.get(key, INF))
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
	inst.position = Vector3(xz.x - center.x, -scaled_box.position.y + (0.0 if key == "city_bus" else CURB_HEIGHT), xz.y - center.z)
	inst.name = key + "_" + str(get_child_count())
	for mesh: MeshInstance3D in inst.find_children("*", "MeshInstance3D", true, false):
		mesh.visibility_range_end = 260.0 if add_collider else 460.0
		mesh.visibility_range_end_margin = 20.0

	if add_collider:
		var wb: AABB = _compute_world_aabb(inst)
		var col_pos := Vector3(wb.position.x + shrink, 0.0, wb.position.z + shrink)
		var col_size := Vector3(maxf(0.5, wb.size.x - shrink * 2.0), maxf(1.0, wb.size.y), maxf(0.5, wb.size.z - shrink * 2.0))
		var col_aabb := AABB(col_pos, col_size)
		if key in STREET_PROPS:
			col_aabb = wb # No half-metre/minimum-height inflation on small props.
		_building_envelopes.append(col_aabb)
		var pieces := CityCollisionProfiles.boxes(key, raw_box, inst.transform)
		if pieces.is_empty():
			pieces.append(col_aabb)
		for piece in pieces:
			_add_solid(piece)
		inst.set_meta("collision_boxes", pieces)
		inst.set_meta("source_bounds", raw_box)

func _add_solid(box: AABB) -> void:
	colliders.append(box)
	var body := StaticBody3D.new()
	body.position = box.get_center()
	var shape := CollisionShape3D.new()
	var box_shape := BoxShape3D.new()
	box_shape.size = box.size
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


func _place_street_props() -> void:
	# Signs sit on pavement, clear of driving lanes and the pedestrian crossing links.
	for i in ROAD_CENTERS.size():
		for j in ROAD_CENTERS.size():
			var x: float = ROAD_CENTERS[i]
			var z: float = ROAD_CENTERS[j]
			if i < ROAD_CENTERS.size() - 1 and j < ROAD_CENTERS.size() - 1:
				_place_model("stop", Vector2(x + 14.2, z + 14.2), 2.6, N, true, 0.0)
				_place_model("signal", Vector2(x + 14.2, z + 45.8), 5.0, S, true, 0.0)
				if (i + j) % 2 == 0:
					_place_model("street_sign", Vector2(x + 45.8, z + 14.2), 3.2, W, true, 0.0)
	for z in BLOCKS:
		_place_model("speed", Vector2(-163.8, z), 2.8, S, true, 0.0)
		_place_model("speed", Vector2(163.8, z), 2.8, N, true, 0.0)
	# Roadworks occupy the industrial sidewalk rather than blocking an AI traffic lane.
	for n in 5:
		_place_model("cone", Vector2(-135.8, 110.0 + n * 3.8), 0.75, S, true, 0.0)
	_place_model("barrier", Vector2(-134.5, 120.0), 1.0, E, true, 0.0)


func _batch_street_meshes() -> void:
	# Share repeated markings and lamp geometry within 120m cells for useful culling.
	var groups: Dictionary = {}
	for node in get_children():
		if not node is MeshInstance3D:
			continue
		var instance := node as MeshInstance3D
		var mesh: Mesh = instance.mesh
		var shape: String
		if mesh is BoxMesh:
			shape = "box" + str(mesh.size)
		elif mesh is CylinderMesh:
			shape = "cylinder" + str([mesh.height, mesh.top_radius, mesh.bottom_radius])
		elif mesh is SphereMesh:
			shape = "sphere" + str([mesh.radius, mesh.height])
		else:
			continue
		var cell := Vector2i(floori(instance.position.x / 120.0), floori(instance.position.z / 120.0))
		var key: String = shape + str(instance.material_override.get_instance_id()) + str(cell)
		if not groups.has(key):
			groups[key] = []
		groups[key].append(instance)
	for instances: Array in groups.values():
		if instances.size() < 2:
			continue
		var batch := MultiMeshInstance3D.new()
		var multi := MultiMesh.new()
		multi.transform_format = MultiMesh.TRANSFORM_3D
		multi.mesh = instances[0].mesh
		multi.instance_count = instances.size()
		for i in instances.size():
			multi.set_instance_transform(i, instances[i].transform)
		batch.multimesh = multi
		batch.material_override = instances[0].material_override
		add_child(batch)
		for instance: MeshInstance3D in instances:
			instance.free()
