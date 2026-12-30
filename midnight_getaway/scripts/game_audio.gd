extends Node3D
class_name GameAudio

## Plays the recorded sounds in assets/audio. Loops follow the player's car each tick, every
## police car carries its own positioned siren, and hits are one-shots.

const DIR: String = "res://assets/audio/%s.ogg"
const SILENT: float = -60.0

## Engine recordings and the firing rate (Hz) each was made at.
const ENGINE: Dictionary = { "engine_idle": 27.9, "engine_mid": 67.0, "engine_high": 85.0 }
const IDLE_HZ: float = 28.0
const GEAR_SPEED: float = 11.0 ## Speed covered by each gear, in a car that does 36 m/s.
const GEAR_LOW_HZ: float = 52.0
const GEAR_HIGH_HZ: float = 108.0

const SIRENS: int = 5
const YELP_NEAR: float = 22.0 ## Sirens switch from wail to yelp this close...
const YELP_FAR: float = 34.0 ## ...and back again beyond this.

const HIT_MIN_SPEED: float = 5.0
const HIT_HEAVY_SPEED: float = 16.0
const HIT_COOLDOWN: float = 0.3

## One-shots and their volume in dB.
const SHOTS: Dictionary = {
	"crash_heavy": 0.0, "crash_light": 0.0, "glass": -7.0, "body_1": -1.0, "body_2": -1.0,
	"splat": -3.0, "barricade": 0.0, "repair": -9.0,
}

var _loops: Dictionary = {} ## name -> AudioStreamPlayer
var _shots: Dictionary = {} ## name -> AudioStreamPlayer
var _sirens: Array[AudioStreamPlayer3D] = []
var _wail: AudioStream
var _yelp: AudioStream
var _engine_hz: float = IDLE_HZ
var _hit_wait: float = 0.0


func _ready() -> void:
	for key: String in ENGINE.keys() + ["skid", "nitro"]:
		var player := AudioStreamPlayer.new()
		player.stream = _loop(key)
		player.volume_db = SILENT
		add_child(player)
		_loops[key] = player
	for key: String in SHOTS:
		var player := AudioStreamPlayer.new()
		player.stream = load(DIR % key)
		player.max_polyphony = 4
		add_child(player)
		_shots[key] = player
	_wail = _loop("siren_wail")
	_yelp = _loop("siren_yelp")
	for i in SIRENS:
		var siren := AudioStreamPlayer3D.new()
		siren.stream = _wail
		siren.unit_size = 13.0
		siren.max_db = -5.0
		siren.volume_db = -3.0
		siren.max_distance = 140.0
		siren.pitch_scale = 1.0 + 0.025 * (i - 2) # So several don't blur into one.
		add_child(siren)
		_sirens.append(siren)
	# Catches the peaks when everything goes off at once.
	if AudioServer.get_bus_effect_count(0) == 0:
		AudioServer.add_bus_effect(0, AudioEffectHardLimiter.new())


## One tick of the chase, after the cars have moved.
func step(delta: float, car: CarController, throttle: float, police: Array[PatrolAI]) -> void:
	_step_engine(delta, car, throttle)
	_fade("skid", car.skid * 0.55, delta, 12.0)
	_loops["skid"].pitch_scale = 0.88 + 0.2 * car.skid
	_fade("nitro", 0.65 if car.boosting else 0.0, delta, 9.0)
	_loops["nitro"].pitch_scale = 1.2

	_hit_wait -= delta
	if car.last_hit_strength > HIT_MIN_SPEED:
		hit(car.last_hit_strength)

	for i in _sirens.size():
		_step_siren(_sirens[i], police[i] if i < police.size() else null, car)


## The player is walking: no engine, but the sirens carry on.
func step_on_foot(delta: float, player: CarController, police: Array[PatrolAI]) -> void:
	for key: String in _loops:
		_fade(key, 0.0, delta, 5.0)
	for i in _sirens.size():
		_step_siren(_sirens[i], police[i] if i < police.size() else null, player)


## Fades out everything that loops, for the menus.
func idle(delta: float) -> void:
	for key: String in _loops:
		_fade(key, 0.0, delta, 5.0)
	for siren in _sirens:
		siren.stop()


## A collision at `speed` metres per second into the obstacle.
func hit(speed: float) -> void:
	if _hit_wait > 0.0:
		return
	_hit_wait = HIT_COOLDOWN
	var power: float = clampf(speed / 24.0, 0.45, 1.0)
	play("crash_heavy" if speed > HIT_HEAVY_SPEED else "crash_light", linear_to_db(power))


func pedestrian(is_shatter: bool, by_player: bool) -> void:
	var quieter: float = 0.0 if by_player else -10.0
	play("body_1" if randf() < 0.5 else "body_2", quieter)
	if is_shatter:
		play("splat", quieter)


func play(key: String, extra_db: float = 0.0) -> void:
	var player: AudioStreamPlayer = _shots[key]
	player.volume_db = float(SHOTS[key]) + extra_db
	player.pitch_scale = randf_range(0.92, 1.08)
	player.play()


func _step_engine(delta: float, car: CarController, throttle: float) -> void:
	var speed: float = absf(car.forward_speed)
	# Revs climb through each gear, then drop as the next one takes over.
	var gear: float = GEAR_SPEED * car.max_speed / 36.0
	var gear_part: float = fmod(speed, gear) / gear
	var hz: float = lerpf(GEAR_LOW_HZ, GEAR_HIGH_HZ, gear_part)
	if speed < gear:
		hz = lerpf(IDLE_HZ, GEAR_HIGH_HZ, gear_part)
	if car.boosting:
		hz *= 1.12
	hz *= car.engine_pitch
	_engine_hz = lerpf(_engine_hz, hz, minf(1.0, delta * 9.0))

	var load_level: float = 0.34 + 0.2 * absf(throttle) + 0.1 * minf(1.0, speed / car.max_speed)
	var high: float = smoothstep(68.0, 88.0, _engine_hz)
	var low: float = 1.0 - smoothstep(32.0, 52.0, _engine_hz)
	var blend: Dictionary = { "engine_idle": low, "engine_mid": (1.0 - low) * (1.0 - high), "engine_high": high }
	for key: String in ENGINE:
		_loops[key].pitch_scale = _engine_hz / float(ENGINE[key])
		_fade(key, sqrt(float(blend[key])) * load_level, delta, 14.0)


func _step_siren(siren: AudioStreamPlayer3D, unit: PatrolAI, car: CarController) -> void:
	if unit == null:
		siren.stop()
		return
	siren.global_position = unit.global_position + Vector3(0.0, 1.5, 0.0)
	var dist: float = unit.global_position.distance_to(car.global_position)
	var wanted: AudioStream = siren.stream
	if dist < YELP_NEAR:
		wanted = _yelp
	elif dist > YELP_FAR:
		wanted = _wail
	if siren.stream != wanted:
		siren.stop()
		siren.stream = wanted
	if not siren.playing:
		siren.play(randf() * wanted.get_length())


## Eases a loop to a linear volume, and stops it once it is silent.
func _fade(key: String, target: float, delta: float, rate: float) -> void:
	var player: AudioStreamPlayer = _loops[key]
	var now: float = db_to_linear(player.volume_db) if player.playing else 0.0
	now = lerpf(now, target, minf(1.0, delta * rate))
	if now < 0.002 and target <= 0.0:
		player.stop()
		return
	player.volume_db = linear_to_db(maxf(now, 0.0001))
	if not player.playing:
		player.play()


func _loop(key: String) -> AudioStream:
	var stream: AudioStreamOggVorbis = load(DIR % key)
	stream.loop = true
	return stream
