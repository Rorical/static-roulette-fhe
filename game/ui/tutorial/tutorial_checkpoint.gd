extends RefCounted
## The fixed script only needs the index of the next instruction.

const PATH := "user://static_roulette_tutorial_v1.cfg"
const SECTION := "tutorial"
const KEY := "next_unseen_lesson"


static func load_next() -> int:
	var config := ConfigFile.new()
	if config.load(PATH) != OK:
		return -1
	var saved: Variant = config.get_value(SECTION, KEY, -1)
	if not config.has_section_key(SECTION, KEY):
		# Older builds saved before playing the scene. Replay the last click.
		var legacy: Variant = config.get_value(SECTION, "next_lesson", -1)
		if legacy is int and legacy >= 0:
			return maxi(legacy - 1, 0)
	return saved if saved is int else -1


static func save_next(lesson_index: int) -> void:
	var config := ConfigFile.new()
	config.set_value(SECTION, KEY, lesson_index)
	var error := config.save(PATH)
	if error != OK:
		push_warning("Could not save tutorial checkpoint: %s" % error_string(error))


static func clear() -> void:
	if not FileAccess.file_exists(PATH):
		return
	var error := DirAccess.remove_absolute(PATH)
	if error != OK:
		push_warning("Could not clear tutorial checkpoint: %s" % error_string(error))
