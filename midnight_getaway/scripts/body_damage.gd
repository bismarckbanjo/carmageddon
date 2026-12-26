extends Node3D
class_name BodyDamage

## Makes crashes show on the player's car: dents and scraped paint where it was hit, broken
## lights, a cracked windshield, and bumpers, mirrors and hubcaps that come off. Which parts
## go depends on how hard each side has been hit; repairs undo it bit by bit.

signal broke(what: String) ## "glass" or "part"

enum Zone { FRONT, REAR, LEFT, RIGHT }

const HALF := Vector2(1.0, 2.55) ## Half the body's width and length.
const MIN_HIT: float = 5.0
const COOLDOWN: float = 0.2

# How hard a side must have been hit in all (m/s) before each part gives way.
const LIGHT_BREAKS: float = 20.0
const BUMPER_HANGS: float = 28.0
const BUMPER_FALLS: float = 52.0
const MIRROR_FALLS: float = 12.0
const HUBCAP_FALLS: float = 16.0
# Health at which the windshield starts to crack, and when it is gone.
const GLASS_CRACKS: float = 75.0
const GLASS_GONE: float = 30.0
const SOOT_BELOW: float = 35.0

const SPARK_SPEED: float = 7.0 ## A hanging bumper throws sparks above this.
const PART_LIFE: float = 15.0

var dents := Dents.new()
var beating: Array[float] = [0.0, 0.0, 0.0, 0.0] ## Total hits taken by each Zone.

var _car: CarController
var _damage: CarDamage
var _chassis: Node3D
var _parts: Dictionary = {} ## name -> { node, need, side, state, home }
var _lights: Array[Dictionary] = [] ## { side, x, box, lamp, lenses, broken }
var _tail_pairs: Array[Array] = [] ## [original material, dentable copy, light]
var _glass: MeshInstance3D
var _glass_mat: ShaderMaterial
var _glass_state: int = 0 ## 0 whole, 1 cracked, 2 gone
var _shards: CPUParticles3D
var _sparks: CPUParticles3D
var _loose: Array[Dictionary] = [] ## Parts on the ground: { node, velocity, spin, age, rest }
var _wait: float = 0.0
var _health: float = CarDamage.MAX_HEALTH
var _swing: float = 0.0


func setup(car: CarController, damage: CarDamage) -> void:
	_car = car
	_damage = damage
	_chassis = car.chassis_node
	_split_body()
	_take_hubcaps()
	for node: MeshInstance3D in _chassis.find_children("*", "MeshInstance3D", true, false):
		if node.name == "Windshield_Glass":
			_setup_glass(node)
		else:
			_make_dentable(node)
	_setup_lights()
	_shards = _make_burst(Color(0.8, 0.92, 0.95), 40, 0.025)
	_sparks = _make_burst(Color(1.0, 0.7, 0.25), 30, 0.03)
	_sparks.one_shot = false
	_sparks.explosiveness = 0.0
	_sparks.lifetime = 0.35
	reset()


func reset() -> void:
	beating.fill(0.0)
	_health = CarDamage.MAX_HEALTH
	_wait = 0.0
	dents.ease_out(0.0)
	for part in _loose:
		part["node"].queue_free()
	_loose.clear()
	_refresh(true)


## What is broken, so the car can be left behind and picked up again.
func save_state() -> Dictionary:
	return {
		"beating": beating.duplicate(), "health": _health, "glass": _glass_state, "dents": dents.save(),
		"parts": _parts.values().map(func(part: Dictionary) -> int: return part["state"]),
		"lights": _lights.map(func(light: Dictionary) -> Array: return [light["taken"], light["broken"]]),
	}


## Breaks the car just as it was in `state`, without the noise. Empty means like new.
func restore(state: Dictionary) -> void:
	var fresh: bool = state.is_empty()
	_wait = 0.0
	_health = CarDamage.MAX_HEALTH if fresh else state["health"]
	_glass_state = 0 if fresh else state["glass"]
	for i in beating.size():
		beating[i] = 0.0 if fresh else state["beating"][i]
	var parts: Array = _parts.values()
	for i in parts.size():
		parts[i]["state"] = 0 if fresh else state["parts"][i]
	for i in _lights.size():
		_lights[i]["taken"] = 0.0 if fresh else state["lights"][i][0]
		_lights[i]["broken"] = false if fresh else state["lights"][i][1]
	dents.restore([] if fresh else state["dents"])
	_refresh(true)


## Call once per tick, after the car's health has been updated.
func step(delta: float, bumped: bool, bump_speed: float, bump_from: Vector3) -> void:
	_wait -= delta
	if _damage.health > _health + 0.01:
		# Repaired: undo the same share of the damage.
		var kept: float = (CarDamage.MAX_HEALTH - _damage.health) / maxf(1.0, CarDamage.MAX_HEALTH - _health)
		dents.ease_out(kept)
		for i in beating.size():
			beating[i] *= kept
		_health = _damage.health
		_refresh(true)
	if bumped:
		impact(bump_speed + 4.0, bump_from)
	elif _car.last_hit_strength > MIN_HIT:
		impact(_car.last_hit_strength, _car.last_hit_from)
	if _damage.health < _health:
		_health = _damage.health
		_refresh(false)
	_hang(delta)
	for entry: Array in _tail_pairs:
		var on: bool = not entry[2]["broken"]
		entry[1].set_shader_parameter("emission_energy", entry[0].emission_energy_multiplier if on else 0.0)
	_step_loose(delta)


## Parts already in the air keep falling on the results screen.
func idle(delta: float) -> void:
	_sparks.emitting = false
	_step_loose(delta)


## A hit of `speed` m/s from a world direction pointing out of the car.
func impact(speed: float, from: Vector3) -> void:
	if _wait > 0.0 or from.length_squared() < 0.01:
		return
	_wait = COOLDOWN
	var spot: Vector3 = dents.crash(from.rotated(Vector3.UP, -_car.yaw), HALF, speed)
	var is_end: bool = absf(spot.z) > HALF.y - 0.01
	var side: Zone
	if is_end:
		side = Zone.FRONT if spot.z > 0.0 else Zone.REAR
	else:
		side = Zone.LEFT if spot.x > 0.0 else Zone.RIGHT # The car faces +Z, so its left is +X.
	beating[side] += speed
	# The lamp nearest the blow takes it.
	if is_end:
		for light in _lights:
			if light["side"] == side and signf(light["x"]) == signf(spot.x):
				light["taken"] += speed
	_refresh(false)


func is_off(part: String) -> bool:
	return _parts[part]["state"] == 2


func broken_lights() -> int:
	return _lights.filter(func(light: Dictionary) -> bool: return light["broken"]).size()


# --- What is broken ---

## Matches the parts to the damage. `mending` puts parts back; otherwise they only break.
func _refresh(mending: bool) -> void:
	for key: String in _parts:
		var part: Dictionary = _parts[key]
		var taken: float = beating[part["side"]]
		var state: int = 0
		if taken >= part["falls"]:
			state = 2
		elif taken >= part["hangs"]:
			state = 1
		if state > part["state"]:
			if state == 2:
				_drop(part)
			broke.emit("part")
			part["state"] = state
		elif mending:
			part["state"] = state
		part["node"].visible = part["state"] != 2
		if part.has("backing"):
			part["backing"].visible = part["state"] != 0
		if part["state"] == 0:
			part["node"].transform = part["home"]
	for light in _lights:
		if mending:
			light["taken"] = minf(light["taken"], beating[light["side"]])
		var broken: bool = light["taken"] >= LIGHT_BREAKS
		if broken and not light["broken"]:
			_burst_glass(Vector3(light["x"], 0.35, HALF.y if light["side"] == Zone.FRONT else -HALF.y), 12)
			broke.emit("glass")
		if broken or mending:
			light["broken"] = broken
		light["box"].visible = not light["broken"]
		if light["lamp"] != null:
			light["lamp"].visible = not light["broken"]
	var glass: int = 0
	if _health <= GLASS_GONE:
		glass = 2
	elif _health <= GLASS_CRACKS:
		glass = 1
	if glass > _glass_state:
		if glass == 2:
			_burst_glass(Vector3(0.0, 0.9, 0.65), 40)
		else:
			_glass_mat.set_shader_parameter("hit", Vector2(randf_range(-0.5, 0.5), randf_range(0.82, 0.96)))
		broke.emit("glass")
	_glass_state = glass
	_glass.visible = glass < 2
	var spread: float = clampf((GLASS_CRACKS - _health) / (GLASS_CRACKS - GLASS_GONE), 0.0, 1.0)
	_glass_mat.set_shader_parameter("cracks", 0.3 + 0.7 * spread if glass == 1 else 0.0)
	dents.set_all("soot", clampf((SOOT_BELOW - _health) / 25.0, 0.0, 1.0))


## A bumper hanging by one end drags on the road.
func _hang(delta: float) -> void:
	_sparks.emitting = false
	_swing += delta * (4.0 + absf(_car.forward_speed) * 0.7)
	for key: String in ["bumper_front", "bumper_rear"]:
		var part: Dictionary = _parts[key]
		if part["state"] != 1:
			continue
		var speed: float = absf(_car.forward_speed)
		var hold := Vector3(-0.85 * part["loose_end"], 0.1, 2.4 if key == "bumper_front" else -2.45)
		var angle: float = part["loose_end"] * -(0.15 + 0.025 * sin(_swing) * minf(1.0, speed / 10.0))
		var turn := Transform3D(Basis(Vector3.BACK, angle), Vector3.ZERO)
		part["node"].transform = _in_body(Transform3D(Basis.IDENTITY, hold) * turn * Transform3D(Basis.IDENTITY, -hold), part["home"])
		if speed > SPARK_SPEED:
			_sparks.position = Vector3(0.85 * part["loose_end"], -0.28, hold.z)
			_sparks.emitting = true


## A car-space movement applied to a node that sits inside the body.
func _in_body(move: Transform3D, home: Transform3D) -> Transform3D:
	var body: Transform3D = _body_space()
	return body.affine_inverse() * move * body * home


func _body_space() -> Transform3D:
	return (_parts["bumper_front"]["node"].get_parent() as Node3D).transform


# --- Loose parts ---

func _drop(part: Dictionary) -> void:
	var node: MeshInstance3D = part["node"]
	if not node.is_inside_tree():
		return
	var copy := MeshInstance3D.new()
	copy.mesh = node.mesh
	for s in node.mesh.get_surface_count():
		copy.set_surface_override_material(s, node.get_active_material(s).duplicate()) # Keeps its shape from now on
	# Turn about its own middle.
	var holder := Node3D.new()
	holder.top_level = true
	add_child(holder)
	var at: Transform3D = node.global_transform
	var middle: Vector3 = at * node.mesh.get_aabb().get_center()
	holder.global_position = middle
	holder.add_child(copy)
	copy.global_transform = at
	var size: Vector3 = (at.basis * node.mesh.get_aabb().size).abs()
	var out: Vector3 = (middle - _car.global_position) * Vector3(1.0, 0.0, 1.0)
	_loose.append({
		"node": holder,
		"velocity": _car.velocity * 0.65 + out.normalized() * randf_range(1.5, 3.5) + Vector3.UP * randf_range(2.0, 4.0),
		"spin": Vector3(randf_range(-6.0, 6.0), randf_range(-5.0, 5.0), randf_range(-4.0, 4.0)),
		"age": 0.0,
		"rest": maxf(0.04, minf(size.y, minf(size.x, size.z)) * 0.5),
	})


func _step_loose(delta: float) -> void:
	for i in range(_loose.size() - 1, -1, -1):
		var part: Dictionary = _loose[i]
		var node: Node3D = part["node"]
		part["age"] += delta
		if part["age"] > PART_LIFE:
			node.queue_free()
			_loose.remove_at(i)
			continue
		var velocity: Vector3 = part["velocity"]
		var spin: Vector3 = part["spin"]
		if velocity == Vector3.ZERO:
			continue
		velocity.y -= 14.0 * delta
		var next: Vector3 = node.global_position + velocity * delta
		for wall in _car.colliders:
			if wall.has_point(Vector3(next.x, wall.position.y + 0.1, next.z)):
				velocity.x *= -0.4
				velocity.z *= -0.4
				next = node.global_position
				break
		if next.y < part["rest"]:
			next.y = part["rest"]
			velocity.y = absf(velocity.y) * 0.35 if absf(velocity.y) > 1.2 else 0.0
			velocity.x *= 0.72
			velocity.z *= 0.72
			spin *= 0.6
			# Settle flat.
			var yaw_only := Basis(Vector3.UP, node.basis.get_euler().y)
			node.basis = node.basis.orthonormalized().slerp(yaw_only, 0.35)
			if velocity.length() < 0.4:
				velocity = Vector3.ZERO
				node.basis = yaw_only
		node.global_position = next
		if velocity != Vector3.ZERO and spin.length() > 0.01:
			node.basis = Basis(spin.normalized(), spin.length() * delta) * node.basis
		part["velocity"] = velocity
		part["spin"] = spin


func _burst_glass(at: Vector3, amount: int) -> void:
	if not is_inside_tree():
		return
	_shards.position = at
	_shards.amount = amount
	_shards.restart()


# --- Taking the model apart ---

## Cuts the bumpers and mirrors out of the body, which is modelled in one piece.
func _split_body() -> void:
	var body: MeshInstance3D = _chassis.find_child("Mesh", true, false)
	var to_car: Transform3D = _space_of(body)
	var arrays: Array = body.mesh.surface_get_arrays(0)
	var points: PackedVector3Array = to_car * (arrays[Mesh.ARRAY_VERTEX] as PackedVector3Array)
	var order: PackedInt32Array = arrays[Mesh.ARRAY_INDEX]
	var sorted: Dictionary = {}
	for key: String in ["body", "bumper_front", "bumper_rear", "mirror_left", "mirror_right"]:
		sorted[key] = PackedInt32Array()
	for i in range(0, order.size(), 3):
		var key: String = _part_at(points[order[i]], points[order[i + 1]], points[order[i + 2]])
		sorted[key].append_array(order.slice(i, i + 3))
	var mat: Material = body.get_active_material(0)
	var made: Dictionary = {}
	for key: String in sorted:
		made[key] = _submesh(arrays, sorted[key], mat)
	body.mesh = made["body"]
	_add_part("bumper_front", made["bumper_front"], body, Zone.FRONT, BUMPER_HANGS, BUMPER_FALLS)
	_add_part("bumper_rear", made["bumper_rear"], body, Zone.REAR, BUMPER_HANGS, BUMPER_FALLS)
	_add_part("mirror_left", made["mirror_left"], body, Zone.LEFT, MIRROR_FALLS, MIRROR_FALLS)
	_add_part("mirror_right", made["mirror_right"], body, Zone.RIGHT, MIRROR_FALLS, MIRROR_FALLS)
	# Something to see behind the bumpers once they are gone.
	for back: Array in [["bumper_front", Vector3(0.0, 0.07, 2.2), Vector3(1.7, 0.2, 0.08)], ["bumper_rear", Vector3(0.0, 0.17, -2.32), Vector3(1.6, 0.2, 0.06)]]:
		var bar := BoxMesh.new()
		bar.size = back[2]
		var dark := StandardMaterial3D.new()
		dark.albedo_color = Color(0.03, 0.03, 0.035)
		dark.roughness = 0.9
		bar.material = dark
		var node := MeshInstance3D.new()
		node.mesh = bar
		node.position = back[1]
		node.visible = false
		_parts[back[0]]["backing"] = node
		_chassis.add_child(node)


func _part_at(a: Vector3, b: Vector3, c: Vector3) -> String:
	var p: Vector3 = (a + b + c) / 3.0
	if p.y < 0.19 and p.z > 2.3:
		return "bumper_front"
	var is_exhaust: bool = p.y < 0.06 and absf(absf(p.x) - 0.51) < 0.07
	if p.y < 0.28 and p.z < -2.38 and not is_exhaust:
		return "bumper_rear"
	# All of the triangle has to be out past the door.
	if minf(absf(a.x), minf(absf(b.x), absf(c.x))) > 0.895 and p.y > 0.585 and p.y < 0.8 \
			and minf(a.z, minf(b.z, c.z)) > 0.12 and maxf(a.z, maxf(b.z, c.z)) < 0.62:
		return "mirror_left" if p.x > 0.0 else "mirror_right"
	return "body"


func _submesh(arrays: Array, order: PackedInt32Array, mat: Material) -> ArrayMesh:
	# Keep only the vertices in use, so the part's bounds are its own.
	var remap: Dictionary = {}
	var used := PackedInt32Array()
	var fresh := PackedInt32Array()
	for index in order:
		if not remap.has(index):
			remap[index] = used.size()
			used.append(index)
		fresh.append(remap[index])
	var out: Array = []
	out.resize(Mesh.ARRAY_MAX)
	for kind: int in [Mesh.ARRAY_VERTEX, Mesh.ARRAY_NORMAL, Mesh.ARRAY_TEX_UV]:
		var source: Variant = arrays[kind]
		var picked: Variant = PackedVector2Array() if kind == Mesh.ARRAY_TEX_UV else PackedVector3Array()
		for index in used:
			picked.append(source[index])
		out[kind] = picked
	var tangents: PackedFloat32Array = arrays[Mesh.ARRAY_TANGENT]
	var picked_tangents := PackedFloat32Array()
	for index in used:
		picked_tangents.append_array(tangents.slice(index * 4, index * 4 + 4))
	out[Mesh.ARRAY_TANGENT] = picked_tangents
	out[Mesh.ARRAY_INDEX] = fresh
	var mesh := ArrayMesh.new()
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, out)
	mesh.surface_set_material(0, mat)
	return mesh


func _add_part(key: String, mesh: Mesh, beside: MeshInstance3D, side: Zone, hangs: float, falls: float) -> void:
	var node := MeshInstance3D.new()
	node.name = key
	node.mesh = mesh
	node.transform = beside.transform
	beside.get_parent().add_child(node)
	_parts[key] = {
		"node": node, "side": side, "hangs": hangs, "falls": falls, "state": 0,
		"home": node.transform, "loose_end": 1.0 if side == Zone.FRONT else -1.0,
	}


## Lifts each hubcap off its wheel as a mesh of its own.
func _take_hubcaps() -> void:
	for wheel in _car.wheel_nodes:
		var node: MeshInstance3D = wheel.find_children("*", "MeshInstance3D", true, false)[0]
		var rest := ArrayMesh.new()
		var cap := ArrayMesh.new()
		for s in node.mesh.get_surface_count():
			var mat: Material = node.get_active_material(s)
			var target: ArrayMesh = cap if mat.resource_name == "Machined hubcap" else rest
			target.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, node.mesh.surface_get_arrays(s))
			target.surface_set_material(target.get_surface_count() - 1, mat)
		if cap.get_surface_count() == 0:
			continue
		node.mesh = rest
		var at: Vector3 = _car.global_transform.affine_inverse() * wheel.global_position
		# Front caps go first, then the back ones.
		var falls: float = HUBCAP_FALLS * (1.0 if at.z > 0.0 else 2.2)
		_add_part("hubcap_%d" % _parts.size(), cap, node, Zone.LEFT if at.x > 0.0 else Zone.RIGHT, falls, falls)


func _space_of(node: Node3D) -> Transform3D:
	return _chassis.global_transform.affine_inverse() * node.global_transform


func _make_dentable(node: MeshInstance3D) -> void:
	dents.add_mesh(node, _space_of(node))


func _setup_glass(node: MeshInstance3D) -> void:
	_glass = node
	_glass_mat = ShaderMaterial.new()
	_glass_mat.shader = preload("res://assets/shaders/cracked_glass.gdshader")
	_glass_mat.set_shader_parameter("to_car", _space_of(node))
	node.set_surface_override_material(0, _glass_mat)


func _setup_lights() -> void:
	var lamps: Array[Light3D] = [null, null, _car.brake_light_l, _car.brake_light_r]
	for spot in _car.headlights:
		lamps[0 if spot.position.x > 0.0 else 1] = spot
	var names: Array[String] = ["Headlight_L", "Headlight_R", "Taillight_L", "Taillight_R"]
	for i in names.size():
		var box: MeshInstance3D = _chassis.find_child(names[i], true, false)
		_lights.append({
			"side": Zone.FRONT if i < 2 else Zone.REAR, "x": box.position.x,
			"box": box, "lamp": lamps[i], "broken": false, "taken": 0.0,
		})
	# Brake lights are brightened on their original materials, so copy that across each tick.
	for entry: Dictionary in _car.tail_surfaces:
		var node: MeshInstance3D = entry["node"]
		var points: PackedVector3Array = node.mesh.surface_get_arrays(entry["surface"])[Mesh.ARRAY_VERTEX]
		var middle := Vector3.ZERO
		for p in points:
			middle += p / points.size()
		var on_left: bool = (_space_of(node) * middle).x > 0.0
		_tail_pairs.append([entry["material"], node.get_surface_override_material(entry["surface"]), _lights[2 if on_left else 3]])


func _make_burst(color: Color, amount: int, size: float) -> CPUParticles3D:
	var burst := CPUParticles3D.new()
	burst.emitting = false
	burst.one_shot = true
	burst.explosiveness = 0.95
	burst.amount = amount
	burst.lifetime = 0.8
	burst.local_coords = false
	burst.direction = Vector3.UP
	burst.spread = 75.0
	burst.initial_velocity_min = 1.5
	burst.initial_velocity_max = 5.0
	burst.gravity = Vector3(0.0, -12.0, 0.0)
	var chip := BoxMesh.new()
	chip.size = Vector3(size, size, size * 0.3)
	var mat := StandardMaterial3D.new()
	mat.albedo_color = color
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	chip.material = mat
	burst.mesh = chip
	_chassis.add_child(burst)
	return burst
