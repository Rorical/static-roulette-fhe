extends Button
## A native, focusable hit target projected onto a physical prop.

var _model: Node3D
var _highlighted := false


func _ready() -> void:
	mouse_default_cursor_shape = CURSOR_POINTING_HAND
	var transparent := StyleBoxEmpty.new()
	for state in ["normal", "hover", "pressed", "hover_pressed", "focus", "disabled"]:
		add_theme_stylebox_override(state, transparent)
	mouse_entered.connect(_update_tint)
	mouse_exited.connect(_clear_tint_on_exit)
	focus_entered.connect(_update_tint)
	focus_exited.connect(_update_tint)
	visibility_changed.connect(_update_tint)
	hide()


func project(model: Node3D, camera: Camera3D, shape: AABB) -> void:
	_model = model
	var frame := get_viewport_rect().size
	var scale_to_window := frame / camera.get_viewport().get_visible_rect().size
	var center := model.to_global(shape.get_center())
	if camera.is_position_behind(center):
		hide()
		return
	var bounds := Rect2(camera.unproject_position(center) * scale_to_window, Vector2.ZERO)
	for index in 8:
		var corner := model.to_global(shape.get_endpoint(index))
		if camera.is_position_behind(corner):
			hide()
			return
		bounds = bounds.expand(camera.unproject_position(corner) * scale_to_window)
	var minimum := 44.0 * frame.x / CssWindow.size(get_window()).x
	var target := bounds.size.max(Vector2.ONE * minimum)
	var viewport_bounds := Rect2(Vector2.ZERO, frame)
	var hit := Rect2(bounds.get_center() - target * 0.5, target).intersection(viewport_bounds)
	visible = hit.has_area() and viewport_bounds.has_point(bounds.get_center())
	if visible:
		position = hit.position
		size = hit.size


func _update_tint() -> void:
	_set_tint(is_visible_in_tree() and (is_hovered() or has_focus()))


func _clear_tint_on_exit() -> void:
	_set_tint(is_visible_in_tree() and has_focus())


func _set_tint(highlighted: bool) -> void:
	if not is_instance_valid(_model) or highlighted == _highlighted:
		return
	_highlighted = highlighted
	ModelTint.apply(_model, ModelTint.HIGHLIGHTED if highlighted else null)
