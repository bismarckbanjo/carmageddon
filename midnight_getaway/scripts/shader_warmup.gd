extends Node3D
class_name ShaderWarmup

## Draws everything in the game once behind a loading screen. The graphics driver builds a
## shader the first time a material is drawn under each mix of lights, which used to freeze
## the game for around 0.1 s at a time in the middle of a chase.

const FAR_BELOW := Vector3(0.0, -600.0, 0.0) ## Out of reach of the city's own lights.
const SPACING: float = 250.0
const VIEW_FROM := Vector3(0.0, 1.0, 9.0)
## Which lights reach each spot: lamp, headlight.
const SPOTS: Array = [[false, false], [true, false], [false, true], [true, true]]

var _camera: Camera3D
var _game_camera: Camera3D
var _cover: ColorRect
var _seen: Dictionary = {} ## [kind, shadow, mesh, materials...] of everything drawn


## `root` is searched for things to draw, hidden ones too. `effects` are nodes that only exist
## later in a run; they are freed afterwards. `dentable` cars swap materials when first hit.
func run(root: Node, hud: CanvasLayer, game_camera: Camera3D, effects: Array[Node3D], dentable: Array[Node]) -> void:
	_game_camera = game_camera
	_show_cover(hud)
	var samples: Array[Node3D] = []
	for node: Node in root.find_children("*", "GeometryInstance3D", true, false):
		_sample(node, samples)
	for effect in effects:
		_sample(effect, samples)
		for node: Node in effect.find_children("*", "GeometryInstance3D", true, false):
			_sample(node, samples)
		effect.free()
	for car in dentable:
		for node: MeshInstance3D in car.find_children("*", "MeshInstance3D", true, false):
			var copy: MeshInstance3D = _copy_mesh(node)
			Dents.new().add_mesh(copy, Transform3D.IDENTITY)
			samples.append(copy)
	for i in SPOTS.size():
		_build_spot(FAR_BELOW + Vector3(i * SPACING, 0.0, 0.0), SPOTS[i], samples)
	for sample in samples:
		sample.free()
	_camera = Camera3D.new()
	add_child(_camera)
	await get_tree().process_frame # Shows the cover before the first long frame.
	for i in SPOTS.size():
		_camera.global_position = FAR_BELOW + Vector3(i * SPACING, 0.0, 0.0) + VIEW_FROM
		_camera.make_current()
		# Moving things are drawn a tick late, so give each spot a few frames.
		for _frame in 3:
			await get_tree().process_frame
	_game_camera.make_current()
	_cover.queue_free()
	# This node stays, because _seen holds the materials: Godot discards a shader once no
	# material uses it, and would have to build it again for the next hit.
	for child in get_children():
		child.queue_free()


func _show_cover(hud: CanvasLayer) -> void:
	_cover = ColorRect.new()
	_cover.color = Color(0.03, 0.05, 0.1)
	hud.add_child(_cover)
	_cover.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	var label := Label.new()
	label.text = "LOADING"
	label.add_theme_font_size_override("font_size", 28)
	label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	_cover.add_child(label)
	label.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)


## Adds a stand-in for `node`, unless one with the same mesh and materials is there already.
func _sample(node: Node, samples: Array[Node3D]) -> void:
	if not node is GeometryInstance3D:
		return
	var made: Node3D
	var key: Array = [node.get_class(), node.cast_shadow]
	if node is MeshInstance3D and node.mesh != null:
		key.append(node.mesh)
		for s in node.mesh.get_surface_count():
			key.append(node.get_active_material(s))
		if not _seen.has(key):
			# People bend, which is drawn differently, so those come with their skeleton.
			made = node.get_parent().duplicate() if node.skin != null else _copy_mesh(node)
	elif node is CPUParticles3D and node.mesh != null:
		key.append(node.mesh)
		if not _seen.has(key):
			made = _one_of_many(node.mesh, true)
	elif node is MultiMeshInstance3D and node.multimesh != null:
		key.append(node.multimesh)
		if not _seen.has(key):
			made = _one_of_many(node.multimesh.mesh, node.multimesh.use_colors)
	if made != null:
		if made is GeometryInstance3D:
			made.cast_shadow = node.cast_shadow
		_seen[key] = true
		samples.append(made)


func _copy_mesh(node: MeshInstance3D) -> MeshInstance3D:
	var copy := MeshInstance3D.new()
	copy.mesh = node.mesh
	for s in node.mesh.get_surface_count():
		copy.set_surface_override_material(s, node.get_active_material(s))
	return copy


## Particles and tire marks are drawn as many copies at once, which takes a different shader.
func _one_of_many(mesh: Mesh, colors: bool) -> MultiMeshInstance3D:
	var many := MultiMesh.new()
	many.transform_format = MultiMesh.TRANSFORM_3D
	many.use_colors = colors
	many.use_custom_data = true
	many.mesh = mesh
	many.instance_count = 1
	many.set_instance_transform(0, Transform3D.IDENTITY)
	many.set_instance_custom_data(0, Color(0.0, 1.0, 0.0, 0.0))
	var holder := MultiMeshInstance3D.new()
	holder.multimesh = many
	return holder


func _build_spot(at: Vector3, lights: Array, samples: Array[Node3D]) -> void:
	var spot := Node3D.new()
	add_child(spot)
	spot.global_position = at
	if lights[0]:
		var lamp := OmniLight3D.new()
		lamp.omni_range = 12.0
		lamp.position = Vector3(0.0, 2.0, 2.0)
		spot.add_child(lamp)
	if lights[1]:
		var beam := SpotLight3D.new()
		beam.spot_range = 30.0
		beam.position = Vector3(0.0, 1.0, 8.0) # Shines along -Z, onto the samples.
		spot.add_child(beam)
	for sample in samples:
		spot.add_child(sample.duplicate())
