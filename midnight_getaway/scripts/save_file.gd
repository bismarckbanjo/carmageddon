extends RefCounted
class_name SaveFile

## The best score and sound settings, kept in one small file between games.

const PATH: String = "user://save.cfg"


static func read() -> ConfigFile:
	var save := ConfigFile.new()
	save.load(PATH) # Stays empty when there is nothing saved yet.
	return save


static func write(section: String, key: String, value: Variant) -> void:
	var save: ConfigFile = read() # Keep any other saved values
	save.set_value(section, key, value)
	var err: int = save.save(PATH)
	if err != OK:
		push_warning("Could not save %s (error %d)" % [key, err])
