extends RefCounted

const PATH := "user://static_roulette_training.cfg"


static func lamp_active(has_checkpoint: bool, path := PATH) -> bool:
	return not has_checkpoint and not FileAccess.file_exists(path)


static func mark_visited(path := PATH) -> void:
	if FileAccess.file_exists(path):
		return
	var marker := FileAccess.open(path, FileAccess.WRITE)
	if marker != null:
		marker.store_8(1)
