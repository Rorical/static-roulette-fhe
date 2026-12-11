extends Control
## Projects native buttons and readable type onto the cabinet's bays and reader.

signal entered
signal exited
signal inspected(id: int)
signal activated

const RACK := preload("res://props/achievements/archive_rack.gd")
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
		label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		label.add_theme_constant_override("line_spacing", 0)
		_names[id] = label
	_title = _label(_detail, PAPER)
	_condition = _label(_detail, Color("#d4cbb1"))
	_condition.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_rarity = _label(_detail, AMBER)
	_action = _key(_detail)
	_action.pressed.connect(activated.emit)
	_detail.hide()


func update_display(
	open: bool, selected: int, items: Dictionary, owned_count: int, status_key: String,
	action_key: String,
	action_disabled: bool
) -> void:
	_detail.visible = open
	_entry.visible = not open
	_entry.tooltip_text = tr("ACHIEVEMENTS_ARCHIVE")
	_entry.accessibility_name = _entry.tooltip_text
	_heading.text = _entry.tooltip_text
	_back.tooltip_text = tr("ACHIEVEMENTS_BACK")
	_back.accessibility_name = _back.tooltip_text
	var owned_text := "%02d" % owned_count if owned_count >= 0 else "–"
	_count.text = "%s / %02d" % [owned_text, CATALOG.ENTRIES.size()]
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
	_condition.text = tr(CATALOG.condition_key(selected) if status_key.is_empty() else status_key)
	var rarity: String = CATALOG.ENTRIES[selected].rarity
	_rarity.text = tr("ACHIEVEMENTS_" + rarity.to_upper())
	_rarity.add_theme_color_override("font_color", CATALOG.INKS[rarity])
	_action.visible = not action_key.is_empty()
	_action.text = tr(action_key) if _action.visible else ""
	_action.disabled = action_disabled


func project(rack: RACK, camera: Camera3D, open: bool) -> void:
	var unit := size.x / float(get_window().size.x)
	var cabinet := rack.face_bounds("Cabinet")
	if not open:
		_project_entry(rack, camera, cabinet, unit)
		return
	var rack_rect := _project_rect(rack, camera, cabinet)
	var scale_factor := rack_rect.size.x / (362.0 * unit)
	_layout_header(_project_rect(rack, camera, rack.face_bounds("Header")), unit, scale_factor)
	for id: int in _slots:
		_place(_slots[id], _project_rect(rack, camera, rack.face_bounds("Bay%d" % id)))
		var paper := _project_rect(rack, camera, rack.paper_bounds(id))
		_place_caption(_names[id], paper, unit, scale_factor)
	_layout_reader(_project_rect(rack, camera, rack.face_bounds("ReaderGlass")), unit, scale_factor)


func _place_caption(label: Label, paper: Rect2, unit: float, scale_factor: float) -> void:
	var inset := paper.grow_individual(-4.0 * unit, -1.0 * unit, -4.0 * unit, -1.0 * unit)
	var rect := Rect2(inset.position.ceil(), inset.end.floor() - inset.position.ceil())
	var points := maxi(1, roundi(12.0 * unit * clampf(scale_factor, 0.90, 1.36)))
	var font := label.get_theme_font("font")
	# Reserve two lines for long names without changing the proportions of the glyphs.
	while points > 1 and 2.0 * font.get_height(points) > rect.size.y:
		points -= 1
	_set_font_size(label, points)
	_place(label, rect)


func _layout_header(bounds: Rect2, unit: float, scale_factor: float) -> void:
	var row := bounds.grow(-6.0 * unit)
	var gap := 10.0 * unit
	var back_width := 44.0 * unit
	var count_width := 62.0 * unit * scale_factor
	var count_left := row.end.x - back_width - gap - count_width
	_font(_heading, 20, unit, scale_factor)
	_font(_count, 14, unit, scale_factor)
	_font(_back, 22, unit, scale_factor)
	_place(_heading, Rect2(row.position, Vector2(count_left - row.position.x - gap, row.size.y)))
	_place(_count, Rect2(Vector2(count_left, row.position.y), Vector2(count_width, row.size.y)))
	var back_origin := Vector2(row.end.x - back_width, row.get_center().y - back_width / 2.0)
	_place(_back, Rect2(back_origin, Vector2.ONE * back_width))


func _project_entry(rack: RACK, camera: Camera3D, cabinet: AABB, unit: float) -> void:
	var center := rack.to_global(cabinet.get_center())
	var facing_camera := rack.global_basis.z.dot(camera.global_position - center) > 0.0
	_entry.visible = facing_camera and not camera.is_position_behind(center)
	if not _entry.visible:
		return
	var hit_box := _minimum_touch_rect(_project_rect(rack, camera, cabinet), unit)
	_entry.visible = Rect2(Vector2.ZERO, size).has_point(hit_box.get_center())
	_place(_entry, hit_box)


func _layout_reader(bounds: Rect2, unit: float, scale_factor: float) -> void:
	var reader := bounds.grow(-9.0 * unit)
	var title_height := 24.0 * unit * clampf(scale_factor, 1.0, 1.36)
	var action_height := maxf(44.0, 33.0 * scale_factor) * unit
	var action_width := minf(reader.size.x * 0.58, 164.0 * unit * clampf(scale_factor, 1.0, 1.36))
	var action_top := reader.end.y - action_height
	var condition_top := reader.position.y + title_height + 4.0 * unit
	_font(_title, 21, unit, scale_factor)
	_font(_condition, 15, unit, scale_factor)
	_font(_rarity, 13, unit, scale_factor)
	_font(_action, 15, unit, scale_factor)
	_place(_title, Rect2(reader.position, Vector2(reader.size.x, title_height)))
	_place(_condition, Rect2(
		Vector2(reader.position.x, condition_top),
		Vector2(reader.size.x, action_top - condition_top - 4.0 * unit)
	))
	_place(_rarity, Rect2(Vector2(reader.position.x, action_top), Vector2(reader.size.x - action_width, action_height)))
	_place(_action, Rect2(Vector2(reader.end.x - action_width, action_top), Vector2(action_width, action_height)))


func _project_rect(rack: RACK, camera: Camera3D, bounds: AABB) -> Rect2:
	var frame := camera.get_viewport().get_visible_rect().size
	var top_left := camera.unproject_position(rack.to_global(Vector3(bounds.position.x, bounds.end.y, bounds.end.z)))
	var bottom_right := camera.unproject_position(rack.to_global(Vector3(bounds.end.x, bounds.position.y, bounds.end.z)))
	return Rect2(top_left * size / frame, (bottom_right - top_left) * size / frame).abs()


func _minimum_touch_rect(rect: Rect2, unit: float) -> Rect2:
	var target_size := rect.size.max(Vector2.ONE * 44.0 * unit)
	return Rect2(rect.get_center() - target_size * 0.5, target_size)


func _place(control: Control, rect: Rect2) -> void:
	control.position = rect.position.round()
	control.size = rect.size.round()


func _font(control: Control, pixels: int, unit: float, scale_factor: float) -> void:
	var points := maxi(1, roundi(pixels * unit * clampf(scale_factor, 0.90, 1.36)))
	_set_font_size(control, points)


func _set_font_size(control: Control, points: int) -> void:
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
