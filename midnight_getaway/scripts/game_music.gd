extends AudioStreamPlayer
class_name GameMusic

## One looping song that opens up as the police close in: muffled and quiet with nobody
## looking, clear and loud at wanted level 5. Plays through the pause menu, so its slider can
## be heard, and stops while the window is in the background.

const SONG: String = "res://assets/audio/space_city.ogg"
const BUS: StringName = &"Music"

const CAUGHT: int = -1 ## Mood for a run that ended badly.
## Each mood's low-pass cutoff (Hz) and volume (dB). 0 is nobody chasing, 1-5 are wanted levels.
const MOODS: Dictionary = {
	CAUGHT: [220.0, -5.0],
	0: [600.0, -8.0],
	1: [1100.0, -8.0],
	2: [2000.0, -8.0],
	3: [4000.0, -7.5],
	4: [9000.0, -7.0],
	5: [20000.0, -6.0],
}
const RISE: float = 1.6 ## How fast it opens up...
const FALL: float = 0.6 ## ...and sinks back.
const CUT: float = 9.0 ## Being caught is sudden.

var mood: int = 0
var _filter: AudioEffectLowPassFilter


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	var index: int = AudioServer.get_bus_index(BUS)
	if index < 0:
		index = AudioServer.bus_count
		AudioServer.add_bus(index)
		AudioServer.set_bus_name(index, BUS)
		AudioServer.add_bus_effect(index, AudioEffectLowPassFilter.new())
	_filter = AudioServer.get_bus_effect(index, 0)
	_filter.db = AudioEffectFilter.FILTER_12DB
	_filter.cutoff_hz = MOODS[mood][0]
	var song: AudioStreamOggVorbis = load(SONG)
	song.loop = true
	stream = song
	volume_db = MOODS[mood][1]
	bus = BUS
	play()


func _process(delta: float) -> void:
	var cutoff: float = MOODS[mood][0]
	var rate: float = CUT if mood == CAUGHT else RISE if cutoff > _filter.cutoff_hz else FALL
	var step: float = 1.0 - exp(-rate * delta)
	# Pitch is heard as ratios, so the cutoff moves by ratio too.
	_filter.cutoff_hz *= pow(cutoff / _filter.cutoff_hz, step)
	volume_db = lerpf(volume_db, MOODS[mood][1], step)


## `value` is the slider, 0..1.
func set_level(value: float) -> void:
	var index: int = AudioServer.get_bus_index(BUS)
	AudioServer.set_bus_mute(index, value <= 0.0)
	AudioServer.set_bus_volume_db(index, linear_to_db(maxf(value, 0.0001)))


func _notification(what: int) -> void:
	if what == NOTIFICATION_APPLICATION_FOCUS_OUT:
		stream_paused = true
	elif what == NOTIFICATION_APPLICATION_FOCUS_IN:
		stream_paused = false
