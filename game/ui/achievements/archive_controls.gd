extends Control
## Projects native buttons and readable type onto the cabinet's bays and reader.

signal entered
signal exited
signal inspected(id: int)
signal activated

const CATALOG := preload("res://ui/achievements/achievement_catalog.gd")
const PAPER := Color("#eee0be")
const AMBER := Color("#ffbf67")
const INK := Color("#1c1710")

var _slots: Dictionary[int, Button] = {}
var _names: Dictionary[int, Label] = {}
var _entry: Button
var _back: Button
var _heading: Label
var _count: Label
var _title: Label
var _condition: Label
var _rarity: Label
var _action: Button
var _detail: Control
var _selection := StyleBoxFlat.new()


func _ready() -> void:
	mouse_filter = MOUSE_FILTER_IGNORE
	_selection.bg_color = Color(0, 0, 0, 0)
	_selection.border_color = AMBER
	_selection.set_border_width_all(1)
	_entry = _key(self, true)
	_entry.pressed.connect(entered.emit)
	_detail = Control.new()
	_detail.mouse_filter = MOUSE_FILTER_IGNORE
	add_child(_detail)
	_detail.set_anchors_and_offsets_preset(PRESET_FULL_RECT)
	_heading = _label(_detail, PAPER)
	_count = _label(_detail, AMBER)
	_count.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_back = _key(_detail)
	_back.text = "←"
	_back.pressed.connect(exited.emit)
	for id: int in CATALOG.ENTRIES:
		var slot := _key(_detail, true)
		slot.pressed.connect(inspected.emit.bind(id))
		_slots[id] = slot
		var label := _label(_detail, INK)
		_names[id] = label
	_title = _label(_detail, PAPER)
	_condition = _label(_detail, Color("#d4cbb1"))
	_condition.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_rarity = _label(_detail, AMBER)
	_action = _key(_detail)
	_action.pressed.connect(activated.emit)
	_detail.hide()


func update_display(
	open: bool, selected: int, items: Dictionary, owned_count: int, action_key: String,
	action_disabled: bool
) -> void:
	_detail.visible = open
	_entry.visible = not open
	_entry.tooltip_text = tr("ACHIEVEMENTS_ARCHIVE")
	_entry.accessibility_name = _entry.tooltip_text
	_heading.text = _entry.tooltip_text
	_back.tooltip_text = tr("ACHIEVEMENTS_BACK")
	_back.accessibility_name = _back.tooltip_text
	_count.text = "%02d / %02d" % [owned_count, CATALOG.ENTRIES.size()]
	for id: int in _slots:
		var slot := _slots[id]
		var item: Dictionary = items.get(id, {})
		var title := tr(CATALOG.title_key(id))
		slot.accessibility_name = title
		slot.set_pressed_no_signal(id == selected)
		var label := _names[id]
		label.text = title if item.get("owned", false) or item.get("claimable", false) else ""
		label.add_theme_color_override("font_color", INK if item.get("owned", false) else PAPER)
	_title.text = tr(CATALOG.title_key(selected))
	_condition.text = tr(CATALOG.condition_key(selected))
	var rarity: String = CATALOG.ENTRIES[selected].rarity
	_rarity.text = tr("ACHIEVEMENTS_" + rarity.to_upper())
	_rarity.add_theme_color_override("font_color", CATALOG.INKS[rarity])
	_action.visible = not action_key.is_empty()
	_action.text = tr(action_key) if _action.visible else ""
	_action.disabled = action_disabled


func project(rack: Node3D, camera: Camera3D, open: bool) -> void:
	var unit := size.x / float(get_window().size.x)
	if not open:
		_project_entry(rack, camera, unit)
		return
	var rack_rect := _project_rect(rack, camera, Vector3(0, -0.060, 0.06), Vector2(1.10, 0.92))
	var scale_factor := rack_rect.size.x / (362.0 * unit)
	_place(_heading, _project_rect(rack, camera, Vector3(-0.146, 0.311, 0.052), Vector2(0.639, 0.09)))
	_place(_count, _project_rect(rack, camera, Vector3(0.306, 0.311, 0.052), Vector2(0.153, 0.07)))
	var back_rect := _project_rect(rack, camera, Vector3(0.452, 0.311, 0.052), Vector2(0.106, 0.084))
	_place(_back, _minimum_touch_rect(back_rect, unit))
	_font(_heading, 20, unit, scale_factor)
	_font(_count, 13, unit, scale_factor)
	_font(_back, 23, unit, scale_factor)

	for id: int in _slots:
		var center: Vector3 = rack.tape_center(id)
		_place(_slots[id], _project_rect(rack, camera, center, Vector2(0.235, 0.125)))
		var caption := _project_rect(rack, camera, center + Vector3(0, 0.013, 0), Vector2(0.192, 0.073))
		_place_caption(_names[id], caption, unit, scale_factor)
	_layout_reader(rack, camera, unit, scale_factor)


func _place_caption(label: Label, rect: Rect2, unit: float, scale_factor: float) -> void:
	_font(label, 12, unit, scale_factor)
	var width := label.get_theme_font("font").get_string_size(
		label.text, HORIZONTAL_ALIGNMENT_LEFT, -1, label.get_theme_font_size("font_size")
	).x
	# These are printed strips. Keep a 12px baseline and condense wide titles in narrow bays.
	var typeset_width := maxf(rect.size.x, ceilf(width) + 2.0)
	label.scale.x = rect.size.x / typeset_width
	_place(label, Rect2(rect.position, Vector2(typeset_width, rect.size.y)))


func _project_entry(rack: Node3D, camera: Camera3D, unit: float) -> void:
	var center := rack.to_global(Vector3(0, -0.060, 0.06))
	var facing_camera := rack.global_basis.z.dot(camera.global_position - center) > 0.0
	_entry.visible = facing_camera and not camera.is_position_behind(center)
	if not _entry.visible:
		return
	var hit_box := _project_rect(rack, camera, Vector3(0, -0.060, 0.06), Vector2(1.10, 0.92))
	hit_box = _minimum_touch_rect(hit_box, unit)
	_entry.visible = Rect2(Vector2.ZERO, size).has_point(hit_box.get_center())
	_place(_entry, hit_box)


func _layout_reader(rack: Node3D, camera: Camera3D, unit: float, scale_factor: float) -> void:
	var reader := _project_rect(rack, camera, Vector3(0, -0.330, 0.063), Vector2(0.918, 0.26))
	var width := reader.size.x
	var top := reader.position
	var title_height := 21.0 * unit * scale_factor
	var action_height := maxf(44.0, 32.0 * scale_factor) * unit
	var action_width := minf(width * 0.47, 146.0 * unit * scale_factor)
	var action_top := reader.end.y - action_height + 3.0 * unit
	_place(_title, Rect2(top, Vector2(width, title_height)))
	_place(_condition, Rect2(top + Vector2(0, title_height), Vector2(width, action_top - top.y - title_height + 5.0 * unit)))
	_place(_rarity, Rect2(Vector2(top.x, action_top), Vector2(width - action_width, action_height)))
	_place(_action, Rect2(Vector2(reader.end.x - action_width, action_top), Vector2(action_width, action_height)))
	_font(_title, 19, unit, scale_factor)
	_font(_condition, 14, unit, scale_factor)
	_font(_rarity, 13, unit, scale_factor)
	_font(_action, 15, unit, scale_factor)


func _project_rect(rack: Node3D, camera: Camera3D, center: Vector3, span: Vector2) -> Rect2:
	var frame := camera.get_viewport().get_visible_rect().size
	var half_span := Vector3(span.x, -span.y, 0) * 0.5
	var top_left := camera.unproject_position(rack.to_global(center - half_span)) * size / frame
	var bottom_right := camera.unproject_position(rack.to_global(center + half_span)) * size / frame
	return Rect2(top_left, bottom_right - top_left).abs()


func _minimum_touch_rect(rect: Rect2, unit: float) -> Rect2:
	var target_size := rect.size.max(Vector2.ONE * 44.0 * unit)
	return Rect2(rect.get_center() - target_size * 0.5, target_size)


func _place(control: Control, rect: Rect2) -> void:
	control.position = rect.position.round()
	control.size = rect.size.round()


func _font(control: Control, pixels: int, unit: float, scale_factor: float) -> void:
	var points := maxi(1, roundi(pixels * unit * clampf(scale_factor, 0.90, 1.36)))
	if control.get_theme_font_size("font_size") != points:
		control.add_theme_font_size_override("font_size", points)


func _label(parent: Control, ink: Color) -> Label:
	var label := Label.new()
	label.mouse_filter = MOUSE_FILTER_IGNORE
	label.clip_text = true
	label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	label.add_theme_color_override("font_color", ink)
	parent.add_child(label)
	return label


func _key(parent: Control, transparent := false) -> Button:
	var button := Button.new()
	button.mouse_default_cursor_shape = CURSOR_POINTING_HAND
	button.toggle_mode = transparent and parent == _detail
	button.add_theme_color_override("font_color", PAPER)
	button.add_theme_color_override("font_hover_color", AMBER)
	button.add_theme_color_override("font_pressed_color", AMBER)
	button.add_theme_color_override("font_disabled_color", Color("#ab9680"))
	button.add_theme_stylebox_override("focus", _selection)
	button.add_theme_stylebox_override("normal", StyleBoxEmpty.new() if transparent else _key_face(Color("#201b13")))
	button.add_theme_stylebox_override("pressed", _selection if transparent else _key_face(Color("#4b3521")))
	button.add_theme_stylebox_override("hover_pressed", _selection if transparent else _key_face(Color("#4b3521")))
	button.add_theme_stylebox_override("hover", _selection if transparent else _key_face(Color("#38291a")))
	button.add_theme_stylebox_override("disabled", _key_face(Color("#191811")))
	parent.add_child(button)
	return button


func _key_face(color: Color) -> StyleBoxFlat:
	var style := StyleBoxFlat.new()
	style.bg_color = color
	style.border_color = Color("#856b45")
	style.set_border_width_all(1)
	return style
