extends Label
## Track the current ray so a GUI popup or an exited viewport cannot leave a tag behind.

const DESK_PROPS := 1 | 2

var view: SubViewportContainer
var camera: SeatCamera


func _ready() -> void:
	texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	add_theme_font_size_override("font_size", 15)


func _physics_process(_delta: float) -> void:
	if get_viewport().gui_get_hovered_control() != view:
		hide()
		return

	var world := camera.get_viewport()
	var viewport_size := world.get_visible_rect().size
	var to_canvas := view.size / viewport_size
	var pointer := view.get_local_mouse_position() / to_canvas
	var start := camera.project_ray_origin(pointer)
	var end := start + camera.project_ray_normal(pointer) * camera.far
	var query := PhysicsRayQueryParameters3D.create(start, end, DESK_PROPS)
	query.collide_with_bodies = false
	query.collide_with_areas = true
	var hit := camera.get_world_3d().direct_space_state.intersect_ray(query)
	var prop := hit.get("collider") as ClickableProp
	if prop == null or not prop.is_visible_in_tree():
		hide()
		return

	var units := view.size.x / CssWindow.size(get_window()).x
	scale = Vector2.ONE * units
	text = prop.tag_text
	reset_size()
	var anchor := camera.unproject_position(prop.global_position) * to_canvas
	var footprint := size * units
	position = (anchor + Vector2(-footprint.x / 2.0, 10.0 * units)).clamp(Vector2.ZERO, view.size - footprint)
	show()
