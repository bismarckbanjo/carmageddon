extends RefCounted
class_name PedAnimator

## Procedural full-body animation for a PedRig skeleton.
##
## Locomotion is distance-driven: planted feet travel backwards at exactly the body's
## ground speed and two-bone IK solves the legs, so feet do not slide at any speed.
## Walk and run are two parameter sets blended continuously by speed.
##
## Rotations are authored in the canonical stance (see PedRig). About +X, a positive
## angle leans the torso forwards, swings a limb backwards and flexes a knee.

const B := PedRig.Bone
const HEEL: float = 0.05
const SPEED_WALK: float = 2.4 ## Pure walk at or below this speed.
const SPEED_RUN: float = 4.6 ## Pure run at or above this speed.

var skeleton: Skeleton3D
var rig: PedRig

var _phase: float = 0.0 ## Gait cycles, 0..1. Left heel strikes at 0.
var _time: float = 0.0
var _look: float = 0.0
var _bank: float = 0.0
var _hip_height: float = 0.0 ## Smoothed; 0 until the first update.
var _go: float = 1.0 ## 0 = standing still, 1 = in full stride.
var _pelvis_rest: Vector3
var _thigh_len: float
var _shin_len: float
var _ankle_h: float

# Per-pedestrian personality.
var _stride_scale: float = randf_range(0.94, 1.06)
var _arm_scale: float = randf_range(0.75, 1.2)
var _posture: float = randf_range(-0.03, 0.06)
var _sway_scale: float = randf_range(0.7, 1.3)
var _elbow_bias: float = randf_range(-0.05, 0.16)
var _flail_seed: float = randf() * TAU

# Animated canonical-space global rotations, then local pose rotations.
var _anim: Array[Quaternion] = []
var _tumble_from: Array[Quaternion] = []
var _tumble_from_pos: Vector3


func _init(ped_rig: PedRig, skel: Skeleton3D) -> void:
	rig = ped_rig
	skeleton = skel
	_phase = randf()
	_time = randf() * 20.0
	_anim.resize(PedRig.BONE_COUNT)
	_anim.fill(Quaternion.IDENTITY)
	var j: PackedVector3Array = rig.joints
	_pelvis_rest = j[B.HIPS]
	_thigh_len = (j[B.THIGH_L].distance_to(j[B.SHIN_L]) + j[B.THIGH_R].distance_to(j[B.SHIN_R])) * 0.5
	_shin_len = (j[B.SHIN_L].distance_to(j[B.FOOT_L]) + j[B.SHIN_R].distance_to(j[B.FOOT_R])) * 0.5
	_ankle_h = j[B.FOOT_L].y


## `turn_rate` is yaw speed (rad/s); `look_yaw` is where to look relative to the body.
func locomote(delta: float, speed: float, turn_rate: float, look_yaw: float) -> void:
	_time += delta
	var run: float = smoothstep(SPEED_WALK, SPEED_RUN, speed)
	_go = smoothstep(0.0, 0.9, speed)

	# Steps shorten towards zero as the ped slows, so it settles into a standing pose.
	var stride: float = lerpf(1.15 * pow(clampf(speed, 0.02, SPEED_WALK), 0.42), 2.85, run) * _stride_scale
	if rig.is_skirt:
		stride *= lerpf(0.82, 0.66, run)
	_phase = fposmod(_phase + speed / stride * delta, 1.0)
	var duty: float = lerpf(0.60, 0.29, pow(run, 0.6))

	_look = lerpf(_look, clampf(look_yaw, -1.0, 1.0), 1.0 - exp(-7.0 * delta))
	_bank = lerpf(_bank, clampf(turn_rate * speed * 0.018, -0.16, 0.16), 1.0 - exp(-8.0 * delta))

	var cyc: float = _phase * TAU
	var lead: float = cos(cyc) * _go # +1 when the left foot is furthest forward.
	var breath: float = sin(_time * lerpf(1.7, 4.5, run)) * 0.012

	# --- Pelvis: rotates with the lead leg, lists towards the swing side, shifts over
	# the planted foot.
	var pelvis_yaw: float = -lead * lerpf(0.10, 0.15, run)
	var support: float = sin(cyc + 0.25) * _go # +1 while the left leg carries the weight.
	var pelvis_list: float = support * lerpf(0.045, 0.06, run) * _sway_scale
	var lean: float = lerpf(0.025 * _go, 0.17, run) + _posture * 0.5
	_anim[B.HIPS] = _rot(lean * 0.55, pelvis_yaw, pelvis_list - _bank)

	var leg_len: float = _thigh_len + _shin_len
	var pelvis := Vector3(support * lerpf(0.022, 0.012, run) * _sway_scale, 0.0, _pelvis_rest.z)

	# --- Feet.
	var ankles: Array[Vector3] = []
	var pitches: Array[float] = []
	for i in 2:
		var p: float = fposmod(_phase + 0.5 * i, 1.0)
		var foot: Vector3 = _foot_path(p, duty, stride, run)
		var side: float = 1.0 if i == 0 else -1.0
		var width: float = lerpf(lerpf(0.095, 0.075, _go), 0.05, run)
		ankles.append(Vector3(width * side, foot.y, foot.z + _pelvis_rest.z))
		pitches.append(foot.x)

	# --- Pelvis height: vault over the planted leg when walking, compress and rebound
	# when running, and never outreach either leg.
	var bounce: float = -cos(cyc * 2.0 - lerpf(0.35, 2.1, run)) * lerpf(0.016, 0.034, run) * _go
	var hip_h: float = _ankle_h + leg_len * lerpf(lerpf(0.992, 0.968, _go), 0.93, run) + bounce
	for i in 2:
		var hip_rel: Vector3 = _hip_offset(i)
		var dz: float = ankles[i].z - (pelvis.z + hip_rel.z)
		var dx: float = ankles[i].x - (pelvis.x + hip_rel.x)
		var reach: float = leg_len * 0.992
		# Only the planted leg holds the pelvis down; a leg in mid-swing just folds.
		var u: float = maxf(0.0, (fposmod(_phase + 0.5 * i, 1.0) - duty) / (1.0 - duty))
		var slack: float = 0.2 * smoothstep(0.0, 0.3, u) * (1.0 - smoothstep(0.7, 1.0, u))
		var limit: float = ankles[i].y + sqrt(maxf(0.04, reach * reach - dz * dz - dx * dx)) + slack
		hip_h = _soft_min(hip_h, limit - hip_rel.y + rig.joints[B.THIGH_L].y - _pelvis_rest.y, 0.03)
	if _hip_height <= 0.0:
		_hip_height = hip_h
	_hip_height = lerpf(_hip_height, hip_h, 1.0 - exp(-32.0 * delta))
	pelvis.y = _hip_height - (rig.joints[B.THIGH_L].y - _pelvis_rest.y)

	for i in 2:
		_solve_leg(i, pelvis + _hip_offset(i), ankles[i], pitches[i])

	# --- Spine: counter-rotates against the pelvis; the head stays level and steady.
	var chest_yaw: float = lead * lerpf(0.09, 0.17, run)
	_anim[B.SPINE] = _rot(lean * 0.8 + _posture * 0.4, lerpf(pelvis_yaw, chest_yaw, 0.45), pelvis_list * 0.2 - _bank * 0.8)
	_anim[B.CHEST] = _rot(lean + _posture + breath, chest_yaw, -pelvis_list * 0.45 - _bank * 0.6)
	var nod: float = sin(cyc * 2.0 + 0.6) * lerpf(0.012, 0.03, run) * _go
	_anim[B.NECK] = _rot(lean * 0.55 + nod * 0.5, chest_yaw * 0.4 + _look * 0.4, -_bank * 0.4)
	_anim[B.HEAD] = _rot(lean * 0.15 + nod, _look, -_bank * 0.15)

	_pose_arm(B.CLAV_L, 1.0, -cos(cyc - 0.25) * _go, run)
	_pose_arm(B.CLAV_R, -1.0, cos(cyc - 0.25) * _go, run)
	_apply(pelvis)


func _pose_arm(clav: int, side: float, forward: float, run: float) -> void:
	var chest: Quaternion = _anim[B.CHEST]
	_anim[clav] = chest * _rot(0.0, -forward * side * 0.05, 0.0)
	if rig.hands_in_pockets:
		# Elbows only rock a little; the hands stay put.
		var rock: float = -forward * lerpf(0.05, 0.11, run)
		_anim[clav + 1] = _anim[clav] * _rot(rock, 0.0, side * 0.02)
		_anim[clav + 2] = _anim[clav + 1] * _rot(-rock * 0.8, 0.0, 0.0)
		_anim[clav + 3] = _anim[clav + 2]
		return
	# People swing further forwards than back, and the elbow folds on the way up.
	var swing: float = forward * lerpf(0.36, 0.72, run) * lerpf(_arm_scale, 1.0, run * 0.6) + lerpf(0.03, -0.12, run)
	var fold: float = 0.5 + 0.5 * forward
	var elbow: float = lerpf(0.20 + 0.26 * fold * _go + _elbow_bias, 1.35 + 0.35 * fold, run)
	var out: float = rig.arm_clearance + lerpf(0.0, 0.07, run)
	# Forearms angle in across the body on the forward swing.
	var turn_in: float = -side * lerpf(0.12, 0.38, run) * fold
	_anim[clav + 1] = _anim[clav] * Quaternion(Vector3.BACK, side * out) * _rot(-swing, turn_in, 0.0)
	_anim[clav + 2] = _anim[clav + 1] * _rot(-elbow, 0.0, -side * out * 0.35)
	_anim[clav + 3] = _anim[clav + 2] * _rot(-0.08 + 0.10 * forward * _go, 0.0, -side * 0.05)


## Foot trajectory relative to the pelvis. Returns (pitch, ankle height, ankle z);
## positive pitch points the toes down.
func _foot_path(p: float, duty: float, stride: float, run: float) -> Vector3:
	var travel: float = stride * duty
	var front: float = travel * 0.5 - lerpf(0.075, 0.09, run) * _go
	var back: float = front - travel
	var strike: float = lerpf(-0.32, -0.06, run) * _go
	var push: float = lerpf(0.88, 0.95, run) * _go
	var z: float
	var lift: float = 0.0
	var pitch: float
	if p < duty:
		var s: float = p / duty
		z = lerpf(front, back, s)
		pitch = strike * (1.0 - smoothstep(0.0, 0.2, s)) + push * _ease_in(clampf((s - 0.55) / 0.45, 0.0, 1.0))
	else:
		var u: float = (p - duty) / (1.0 - duty)
		# Hermite: leaves and meets the ground at ground speed, so there is no snap.
		var m: float = -stride * (1.0 - duty)
		var u2: float = u * u
		var u3: float = u2 * u
		z = (2.0 * u3 - 3.0 * u2 + 1.0) * back + (u3 - 2.0 * u2 + u) * m + (3.0 * u2 - 2.0 * u3) * front + (u3 - u2) * m
		var peak: float = sin(PI * pow(u, lerpf(0.75, 0.8, run)))
		lift = peak * peak * lerpf(0.055, 0.30, run) * _go
		var tuck: float = lerpf(0.1, 0.35, run) * sin(PI * u) * (1.0 - u)
		pitch = lerpf(push, strike, smoothstep(0.0, 0.85, u)) + tuck * _go

	# Roll about the ball when the heel is up, or about the heel when the toes are up.
	var pivot: float = PedRig.BALL_OFFSET if pitch > 0.0 else -HEEL
	var c: float = cos(pitch)
	var s2: float = sin(pitch)
	return Vector3(pitch, _ankle_h * c + pivot * s2 + lift, z + pivot + _ankle_h * s2 - pivot * c)


func _ease_in(t: float) -> float:
	return t * t


func _hip_offset(i: int) -> Vector3:
	return _anim[B.HIPS] * (rig.joints[B.THIGH_L if i == 0 else B.THIGH_R] - _pelvis_rest)


func _solve_leg(i: int, hip: Vector3, ankle: Vector3, foot_pitch: float) -> void:
	var thigh: int = B.THIGH_L if i == 0 else B.THIGH_R
	var side: float = 1.0 if i == 0 else -1.0
	var d: Vector3 = ankle - hip
	var splay: float = atan2(d.x, -d.y)
	var drop: float = Vector2(d.x, d.y).length()
	var dist: float = clampf(sqrt(drop * drop + d.z * d.z), absf(_thigh_len - _shin_len) + 0.02, (_thigh_len + _shin_len) * 0.999)
	var aim: float = atan2(d.z, drop)
	var at_hip: float = acos(clampf((_thigh_len * _thigh_len + dist * dist - _shin_len * _shin_len) / (2.0 * _thigh_len * dist), -1.0, 1.0))
	var at_knee: float = PI - acos(clampf((_thigh_len * _thigh_len + _shin_len * _shin_len - dist * dist) / (2.0 * _thigh_len * _shin_len), -1.0, 1.0))
	var out := Quaternion(Vector3.BACK, splay)
	_anim[thigh] = out * Quaternion(Vector3.RIGHT, -(aim + at_hip))
	_anim[thigh + 1] = out * Quaternion(Vector3.RIGHT, at_knee - aim - at_hip)
	var toe_out := Quaternion(Vector3.UP, side * 0.09)
	_anim[thigh + 2] = toe_out * Quaternion(Vector3.RIGHT, foot_pitch)
	# Toes stay flat on the ground while the heel peels off.
	_anim[thigh + 3] = toe_out * Quaternion(Vector3.RIGHT, foot_pitch * (0.25 if foot_pitch > 0.0 else 1.0))


# --- Tumbling --------------------------------------------------------------------------

func begin_tumble() -> void:
	_time = 0.0
	_remember_pose()


func _remember_pose() -> void:
	_tumble_from.clear()
	for b in PedRig.BONE_COUNT:
		_tumble_from.append(skeleton.get_bone_pose_rotation(b))
	_tumble_from_pos = skeleton.get_bone_pose_position(B.HIPS)


## `energy` 1 = flung through the air with limbs trailing, 0 = lying limp.
func tumble(delta: float, energy: float) -> void:
	_time += delta * lerpf(0.25, 1.0, energy)
	var t: float = _time * 8.5 + _flail_seed
	_anim[B.HIPS] = Quaternion.IDENTITY
	_anim[B.SPINE] = _rot(sin(t * 0.7) * 0.22 * energy, sin(t * 0.5) * 0.18 * energy + 0.08, 0.05)
	_anim[B.CHEST] = _anim[B.SPINE] * _rot(sin(t * 0.7 - 0.5) * 0.2 * energy, 0.06, 0.04)
	_anim[B.NECK] = _anim[B.CHEST] * _rot(sin(t * 0.7 - 1.0) * 0.25 * energy, 0.18, 0.05)
	_anim[B.HEAD] = _anim[B.NECK] * _rot(sin(t * 0.7 - 1.4) * 0.2 * energy, 0.25, 0.06)
	for i in 2:
		var side: float = 1.0 if i == 0 else -1.0
		var o: float = t + 2.1 * i
		var arm: int = B.CLAV_L if i == 0 else B.CLAV_R
		_anim[arm] = _anim[B.CHEST]
		if rig.hands_in_pockets:
			_anim[arm + 1] = _anim[arm] * _rot(sin(o) * 0.1 * energy, 0.0, 0.0)
			_anim[arm + 2] = _anim[arm + 1]
			_anim[arm + 3] = _anim[arm + 2]
		else:
			var raise: float = 0.55 + 0.35 * i + (0.55 + 0.4 * sin(o)) * energy
			_anim[arm + 1] = _anim[arm] * Quaternion(Vector3.BACK, side * raise) * _rot(cos(o * 0.9) * 0.6 * energy, 0.0, 0.0)
			_anim[arm + 2] = _anim[arm + 1] * _rot(-0.35 - (0.35 + 0.35 * sin(o - 0.9)) * energy, 0.0, 0.0)
			_anim[arm + 3] = _anim[arm + 2] * _rot(sin(o - 1.6) * 0.3 * energy, 0.0, 0.0)
		var thigh: int = B.THIGH_L if i == 0 else B.THIGH_R
		var limit: float = 0.5 if rig.is_skirt else 1.0
		_anim[thigh] = Quaternion(Vector3.BACK, side * (0.14 + 0.12 * energy) * limit) * _rot((-0.12 + sin(o * 0.8 + 1.0) * 0.65 * energy) * limit, 0.0, 0.0)
		_anim[thigh + 1] = _anim[thigh] * _rot((0.12 + 0.2 * i + (0.5 + 0.45 * sin(o * 0.8)) * energy) * limit, 0.0, 0.0)
		_anim[thigh + 2] = _anim[thigh + 1] * _rot(0.35, side * 0.2, 0.0)
		_anim[thigh + 3] = _anim[thigh + 2]
	_apply(_pelvis_rest)

	# Ease out of whatever stride pose the impact interrupted.
	_ease_from_pose(smoothstep(0.0, 0.18, _time))


func _ease_from_pose(blend: float) -> void:
	if blend >= 1.0:
		return
	var hips: Vector3 = skeleton.get_bone_pose_position(B.HIPS)
	for b in PedRig.BONE_COUNT:
		skeleton.set_bone_pose_rotation(b, _tumble_from[b].slerp(skeleton.get_bone_pose_rotation(b), blend))
	skeleton.set_bone_pose_position(B.HIPS, _tumble_from_pos.lerp(hips, blend))


# --- Driving ---------------------------------------------------------------------------

## Straightens up out of the seat, `part` 0..1 of the way.
func stand_up(delta: float, part: float) -> void:
	locomote(delta, 0.0, 0.0, 0.0)
	_ease_from_pose(smoothstep(0.0, 1.0, part))


func begin_sit() -> void:
	_time = 0.0
	_remember_pose()


## At the wheel. `steer` is -1 (right) to 1 (left).
func sit(delta: float, steer: float) -> void:
	_time += delta
	_look = lerpf(_look, steer * 0.45, 1.0 - exp(-6.0 * delta))
	_anim[B.HIPS] = _rot(-0.2, 0.0, 0.0)
	_anim[B.SPINE] = _rot(-0.16, 0.0, 0.0)
	_anim[B.CHEST] = _rot(-0.08 + sin(_time * 1.7) * 0.01, 0.0, -_look * 0.1)
	_anim[B.NECK] = _rot(0.0, _look * 0.4, 0.0)
	_anim[B.HEAD] = _rot(0.02, _look, 0.0)
	for i in 2:
		var side: float = 1.0 if i == 0 else -1.0
		# Hands ride up and down the wheel as it turns.
		var lift: float = -side * _look * 0.45
		var arm: int = B.CLAV_L if i == 0 else B.CLAV_R
		_anim[arm] = _anim[B.CHEST]
		_anim[arm + 1] = Quaternion(Vector3.BACK, side * 0.16) * _rot(-0.55 - lift * 0.5, 0.0, 0.0)
		_anim[arm + 2] = _rot(-1.45 - lift, -side * 0.12, 0.0)
		_anim[arm + 3] = _rot(-1.35 - lift, -side * 0.12, 0.0)
		var thigh: int = B.THIGH_L if i == 0 else B.THIGH_R
		_anim[thigh] = Quaternion(Vector3.UP, side * 0.1) * _rot(-1.45, 0.0, 0.0)
		_anim[thigh + 1] = _rot(-0.6, 0.0, 0.0)
		_anim[thigh + 2] = _rot(-0.35, 0.0, 0.0)
		_anim[thigh + 3] = _anim[thigh + 2]
	_apply(_pelvis_rest)
	_ease_from_pose(smoothstep(0.0, 0.4, _time))


# --- Shared ----------------------------------------------------------------------------

## World transform for a debris piece's body: centred on the limb and aligned with it.
func piece_transform(piece: Dictionary) -> Transform3D:
	var bone: int = piece["anchor"]
	var pose: Transform3D = skeleton.get_bone_global_pose(bone)
	pose.basis = pose.basis * Basis(rig.align[bone].inverse())
	return skeleton.global_transform * pose * Transform3D(Basis.IDENTITY, piece["offset"])


## A detached copy of one debris piece, frozen in the current pose.
func freeze_piece(piece: Dictionary) -> Skeleton3D:
	var copy: Skeleton3D = rig.create_skeleton(piece["mesh"])
	for b in PedRig.BONE_COUNT:
		copy.set_bone_pose_rotation(b, skeleton.get_bone_pose_rotation(b))
	copy.set_bone_pose_position(B.HIPS, skeleton.get_bone_pose_position(B.HIPS))
	return copy


func _apply(pelvis: Vector3) -> void:
	skeleton.set_bone_pose_position(B.HIPS, pelvis)
	skeleton.set_bone_pose_rotation(B.HIPS, _anim[B.HIPS] * rig.align[B.HIPS])
	for b in range(1, PedRig.BONE_COUNT):
		var p: int = PedRig.PARENTS[b]
		skeleton.set_bone_pose_rotation(b, (_anim[p] * rig.align[p]).inverse() * _anim[b] * rig.align[b])


static func _rot(pitch: float, yaw: float, roll: float) -> Quaternion:
	return Quaternion.from_euler(Vector3(pitch, yaw, roll))


static func _soft_min(a: float, b: float, k: float) -> float:
	var h: float = maxf(k - absf(a - b), 0.0) / k
	return minf(a, b) - h * h * k * 0.25
