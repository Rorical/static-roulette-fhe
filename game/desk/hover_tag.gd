extends Label
## Names the desk prop under the pointer, in the instrument overlay.

## Height above the prop's base at which the tag sits, clear of the prop itself.
const GAP_ABOVE_PROP := 0.25

@export var desk: Desk
@export var camera: Camera3D


func _process(_delta: float) -> void:
	var prop := desk.hovered_prop
	visible = prop != null
	if prop == null:
		return
	text = tr(prop.tag_text)
	reset_size()
	# The camera renders into a low-resolution viewport; this label does not.
	var screen_size := get_viewport_rect().size
	var viewport_to_screen := screen_size / Vector2(camera.get_viewport().size)
	var anchor := camera.unproject_position(prop.global_position + Vector3.UP * GAP_ABOVE_PROP)
	var top_left := anchor * viewport_to_screen - Vector2(size.x / 2.0, size.y)
	position = top_left.clamp(Vector2.ZERO, screen_size - size)
