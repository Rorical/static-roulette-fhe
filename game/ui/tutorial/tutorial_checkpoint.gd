extends RefCounted
## The fixed script only needs the index of the next instruction.

const PATH := "user://static_roulette_tutorial_v1.cfg"
const SECTION := "tutorial"
const KEY := "next_lesson"


static func load_next() -> int:
	var config := ConfigFile.new()
	if config.load(PATH) != OK:
		return 0
	var saved: Variant = config.get_value(SECTION, KEY, 0)
	return maxi(saved, 0) if saved is int else 0


static func save_next(lesson_index: int) -> void:
	var config := ConfigFile.new()
	config.set_value(SECTION, KEY, lesson_index)
	var error := config.save(PATH)
	if error != OK:
		push_warning("Could not save tutorial checkpoint: %s" % error_string(error))
