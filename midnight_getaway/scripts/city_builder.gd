extends Node3D
class_name CityBuilder

## Builds the dusk/night asphalt street grid, lane markings, sidewalks,
## streetlamps, perimeter walls, and places the building and bus GLBs
## grounded squarely at Y = 0.0 with matching StaticBody3D + AABB collision data.

const ARENA_HALF: float = 126.0
const CURB_HEIGHT: float = 0.24
const BUS_FACING: float = PI * 0.5 ## The bus model is built along X; this turns its front to +Z.
const ROAD_CENTERS: Array[float] = [-90.0, -30.0, 30.0, 90.0]
const CITY_PATHS := {
	"empire_state": "res://assets/city/empire_state.glb",
	"sunlit_brick": "res://assets/city/sunlit_brick.glb",
	"tall_flats": "res://assets/city/tall_flats.glb",
	"city_hall": "res://assets/city/city_hall.glb",
	"cinema": "res://assets/city/cinema.glb",
	"hotel": "res://assets/city/hotel.glb",
	"bank": "res://assets/city/bank.glb",
	"parking_garage": "res://assets/city/parking_garage.glb",
	"brick_flats": "res://assets/city/brick_flats.glb",
	"city_bus": "res://assets/city/city_bus.glb",
}

var colliders: Array[AABB] = []
var sidewalks: Array[Rect2] = [] ## Raised pavement around each block, in XZ
var lamp_posts := PackedVector2Array()
var _templates: Dictionary = {}

func build_city() -> Array[AABB]:
	colliders.clear()
	sidewalks.clear()
	lamp_posts.clear()
	_build_ground_and_markings()
	_build_sidewalks_and_lamps()
	_build_perimeter_walls()
	_load_templates()
	_place_buildings_and_buses()
	return colliders

func _build_ground_and_markings() -> void:
	var ground := MeshInstance3D.new()
	var plane := PlaneMesh.new()
	plane.size = Vector2(ARENA_HALF * 2.0 + 60.0, ARENA_HALF * 2.0 + 60.0)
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

	var block_coords := [-60.0, 0.0, 60.0]
	for bx in block_coords:
		for bz in block_coords:
			var is_center: bool = (bx == 0.0 and bz == 0.0)
			var pad_size: float = 22.0 if is_center else 34.0
			var curb := MeshInstance3D.new()
			var cm := BoxMesh.new()
			cm.size = Vector3(pad_size, CURB_HEIGHT, pad_size)
			curb.mesh = cm
			curb.position = Vector3(bx, CURB_HEIGHT * 0.5, bz)
			curb.material_override = curb_mat
			add_child(curb)
			sidewalks.append(Rect2(bx - pad_size * 0.5, bz - pad_size * 0.5, pad_size, pad_size))

			var lo: float = 10.2 if is_center else 16.0
			for ox in [-lo, lo]:
				for oz in [-lo, lo]:
					var pole := MeshInstance3D.new()
					var pm := CylinderMesh.new()
					pm.top_radius = 0.14
					pm.bottom_radius = 0.19
					pm.height = 8.2
					pole.mesh = pm
					pole.position = Vector3(bx + ox, 4.1, bz + oz)
					pole.material_override = pole_mat
					lamp_posts.append(Vector2(bx + ox, bz + oz))
					add_child(pole)

					var bulb := MeshInstance3D.new()
					var bm := SphereMesh.new()
					bm.radius = 0.36
					bm.height = 0.72
					bulb.mesh = bm
					bulb.position = Vector3(bx + ox, 8.3, bz + oz)
					bulb.material_override = bulb_mat
					add_child(bulb)

					# Soft warm pool on inner corners to keep light count crisp
					if (ox < 0.0 and oz < 0.0) or is_center:
						var lamp := OmniLight3D.new()
						lamp.position = Vector3(bx + ox, 7.8, bz + oz)
						lamp.light_color = Color(1.0, 0.85, 0.56)
						lamp.light_energy = 1.6
						lamp.omni_range = 18.0
						add_child(lamp)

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
	for key in CITY_PATHS.keys():
		var res := load(CITY_PATHS[key]) as PackedScene
		if res != null:
			_templates[key] = res
		else:
			push_warning("CityBuilder: Could not load %s" % CITY_PATHS[key])

func _place_buildings_and_buses() -> void:
	# Central plaza landmark
	_place_model("empire_state", Vector2(0, 0), 62.0, 0.0, true, 0.4)

	# 8 city blocks inside the arena, fronts turned towards the middle of town
	var inner_placements := [
		["tall_flats",     Vector2(-60, -60), 42.0, 0.0],
		["city_hall",      Vector2(  0, -60), 30.0, 0.0],
		["cinema",         Vector2( 60, -60), 36.0, -PI * 0.5],
		["sunlit_brick",   Vector2(-60,   0), 28.0, PI * 0.5],
		["hotel",          Vector2( 60,   0), 30.0, -PI * 0.5],
		["bank",           Vector2(-60,  60), 17.0, PI],
		["parking_garage", Vector2(  0,  60), 27.0, PI],
		["brick_flats",    Vector2( 60,  60), 29.0, PI],
	]
	for p in inner_placements:
		_place_model(p[0], p[1], p[2], p[3], true, 0.6)

	# Distant skyline horizon accents outside the barrier (no colliders needed)
	var skyline := [
		["empire_state", Vector2(-142, -90), 74.0, 0.2],
		["tall_flats",   Vector2( 144, -65), 58.0, -PI * 0.5],
		["hotel",        Vector2(-144,  55), 42.0, PI * 0.5],
		["sunlit_brick", Vector2( 144,  75), 52.0, 0.0],
		["brick_flats",  Vector2( -60,-145), 44.0, 0.0],
		["empire_state", Vector2(  65,-145), 68.0, PI * 0.5],
		["tall_flats",   Vector2(  45, 145), 54.0, PI],
		["sunlit_brick", Vector2( -55, 145), 48.0, PI * 0.5],
	]
	for s in skyline:
		_place_model(s[0], s[1], s[2], s[3], false, 0.0)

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
