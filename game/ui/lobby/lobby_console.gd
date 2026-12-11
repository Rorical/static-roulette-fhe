class_name LobbyConsole
extends PanelContainer
## The front of the line selector: recessed phosphor glass above physical keys.

const PHOSPHOR := Color("#c8edc6")
const FAINT := Color("#94b1a2")
const PAPER := Color("#f4ddae")
const DARK := Color("#110d0a")

var _face := VBoxContainer.new()
var _glass := VBoxContainer.new()
var _keys := HBoxContainer.new()
var _selector: HBoxContainer
var _status := Label.new()
var _signal_active := false
var _action: Button
var _input: LineEdit
var _tiers: Array[Button] = []


func _ready() -> void:
	add_theme_stylebox_override("panel", _box("#342d20", "#887657", "#130d08", 14, 0, 7))
	add_child(_face)
	_face.add_theme_constant_override("separation", 9)

	var bezel := PanelContainer.new()
	bezel.add_theme_stylebox_override("panel", _box("#091611", "#14100c", "#746444", 13, 0, 4))
	_face.add_child(bezel)
	bezel.add_child(_glass)
	_glass.add_theme_constant_override("separation", 7)
	_face.add_child(_keys)
	_keys.add_theme_constant_override("separation", 6)
	_face.add_child(_status)
	_status.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_status.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_status.add_theme_color_override("font_color", PAPER)
	_status.hide()
	resized.connect(queue_redraw)


func _draw() -> void:
	for x: float in [6.0, size.x - 6.0]:
		for y: float in [7.0, size.y - 8.0]:
			var point := Vector2(x, y)
			draw_circle(point, 3.2, DARK)
			draw_circle(point - Vector2(0, 1), 2.7, Color("#89775b"))
			draw_line(point + Vector2(-2, 0), point + Vector2(2, -2), DARK)


func clear_face() -> void:
	for subpanel in [_glass, _keys]:
		for control in subpanel.get_children():
			subpanel.remove_child(control)
			control.queue_free()
	_action = null
	_input = null
	_selector = null
	_tiers.clear()
	_status.hide()


func set_signal(active: bool) -> void:
	_signal_active = active


func readout(title: String, station := "") -> void:
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 8)
	_glass.add_child(row)
	var heading := _label(title, 20, PHOSPHOR)
	heading.autowrap_mode = TextServer.AUTOWRAP_OFF
	heading.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	heading.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	row.add_child(heading)
	if not station.is_empty():
		var legend := _label(station, 14, FAINT)
		legend.autowrap_mode = TextServer.AUTOWRAP_OFF
		legend.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
		row.add_child(legend)
	var lamp := LineSignal.new()
	row.add_child(lamp)
	lamp.set_active(_signal_active)


func line_meter(stake: String) -> void:
	var row := _selector_row()
	var label := _label(stake, 22, PHOSPHOR)
	label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	row.add_child(label)
	var trace := LineSignal.new()
	trace.custom_minimum_size.x = 100
	trace.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	row.add_child(trace)
	trace.set_active(true)


func amount(value: String) -> void:
	var label := _label(value, 24 if value.length() <= 19 else 16, PHOSPHOR)
	_glass.add_child(label)


func reels(value: String, edit: Callable, step: Callable) -> void:
	var row := _selector_row()
	var minus := _button("−", step.bind(-10), false, false)
	minus.custom_minimum_size.x = 46
	minus.accessibility_name = tr("LOBBY_LOWER")
	row.add_child(minus)
	_input = _entry(value, edit)
	_input.alignment = HORIZONTAL_ALIGNMENT_CENTER
	_input.virtual_keyboard_type = LineEdit.KEYBOARD_TYPE_NUMBER_DECIMAL
	_input.max_length = 11
	row.add_child(_input)
	var plus := _button("+", step.bind(10), false, false)
	plus.custom_minimum_size.x = 46
	plus.accessibility_name = tr("LOBBY_RAISE")
	row.add_child(plus)


func invite_input(game_id: String, edit: Callable) -> void:
	_input = _entry(game_id, edit)
	_input.placeholder_text = tr("LOBBY_GAME_ID")
	_input.virtual_keyboard_type = LineEdit.KEYBOARD_TYPE_NUMBER
	_glass.add_child(_input)


func amount_receipt(stake: String) -> void:
	var receipt := _label(stake, 14, FAINT)
	_glass.add_child(receipt)


func set_input(value: String) -> void:
	_input.text = value
	_input.text_changed.emit(value)


func tier_key(text: String, selected: bool, callback: Callable) -> void:
	if _selector == null:
		_selector = _selector_row()
	var button := _button(text, callback, false, false)
	button.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	button.toggle_mode = true
	button.set_pressed_no_signal(selected)
	_selector.add_child(button)
	_tiers.append(button)


func select_tier(index: int) -> void:
	for tier in _tiers.size():
		_tiers[tier].set_pressed_no_signal(tier == index)


func key(text: String, callback: Callable, primary := false, disabled := false) -> void:
	var button := _button(text, callback, primary, disabled)
	button.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_keys.add_child(button)


func action(text: String, callback: Callable, disabled := false) -> void:
	key(text, callback, true, disabled)
	_action = _keys.get_child(-1)


func set_action_disabled(disabled: bool) -> void:
	_action.disabled = disabled


func status(text: String) -> void:
	_status.text = tr(text)
	_status.show()


func _selector_row() -> HBoxContainer:
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 8)
	_glass.add_child(row)
	return row


func _entry(value: String, edit: Callable) -> LineEdit:
	var entry := LineEdit.new()
	entry.text = value
	entry.custom_minimum_size.y = 44
	entry.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	entry.add_theme_font_size_override("font_size", 24)
	entry.add_theme_color_override("font_color", PHOSPHOR)
	entry.add_theme_color_override("font_placeholder_color", FAINT)
	entry.add_theme_stylebox_override("normal", _box("#020905", "#020503", "#335047", 8))
	entry.text_changed.connect(edit)
	return entry


func _label(text: String, font_size: int, ink: Color) -> Label:
	var label := Label.new()
	label.text = tr(text)
	label.add_theme_font_size_override("font_size", font_size)
	label.add_theme_color_override("font_color", ink)
	label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	return label


func _button(text: String, callback: Callable, primary: bool, disabled: bool) -> Button:
	var button := Button.new()
	button.text = tr(text)
	button.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	button.custom_minimum_size = Vector2(0, 46)
	button.add_theme_font_size_override("font_size", 17)
	var ink := DARK if primary else PAPER
	for state in ["font_color", "font_hover_color", "font_focus_color"]:
		button.add_theme_color_override(state, ink)
	button.add_theme_color_override("font_pressed_color", DARK)
	button.add_theme_color_override("font_hover_pressed_color", DARK)
	button.add_theme_color_override("font_disabled_color", Color("#a6977f"))
	button.add_theme_stylebox_override("normal", _box(
		"#b38a50" if primary else "#4e4534", "#9f8460", "#21170e", 7, 3, 3
	))
	button.add_theme_stylebox_override("hover", _box(
		"#d2a86a" if primary else "#655742", "#bfa377", "#21170e", 7, 3, 3
	))
	button.add_theme_stylebox_override("pressed", _box("#d7b579", "#251b10", "#a5895f", 7, 3, 3))
	button.add_theme_stylebox_override("disabled", _box("#332d24", "#60513b", "#231b13", 7, 3, 3))
	var focus := _box("#ffffff", "#e9d596", "#e9d596", 7, 3, 3)
	focus.draw_center = false
	button.add_theme_stylebox_override("focus", focus)
	button.disabled = disabled
	if callback.is_valid():
		button.pressed.connect(callback)
	return button


static func _box(fill: String, edge: String, base: String, margin: float, travel := 1, radius := 2) -> StyleBoxFlat:
	var style := StyleBoxFlat.new()
	style.bg_color = Color(fill)
	style.border_color = Color(edge)
	style.set_border_width_all(1)
	style.set_corner_radius_all(radius)
	style.shadow_color = Color(base)
	style.shadow_size = travel
	style.shadow_offset.y = travel
	style.set_content_margin_all(margin)
	return style


class LineSignal extends Control:
	var _elapsed := 0.0
	var _active := false

	func _ready() -> void:
		mouse_filter = Control.MOUSE_FILTER_IGNORE
		custom_minimum_size = Vector2(maxf(13, custom_minimum_size.x), 22)
		size_flags_vertical = Control.SIZE_SHRINK_CENTER
		set_process(_active)

	func set_active(active: bool) -> void:
		_active = active
		set_process(active)
		queue_redraw()

	func _process(delta: float) -> void:
		_elapsed += delta
		queue_redraw()

	func _draw() -> void:
		var envelope := smoothstep(-0.7, 0.5, sin(_elapsed * 5.9)) if _active else 0.0
		if size.x < 24:
			var point := size * 0.5
			draw_circle(point, 6.5, Color("#030805"))
			draw_circle(point, 4.0, Color("#315344").lerp(Color("#ffc376"), envelope))
			return
		var points := PackedVector2Array()
		var tick := floorf(_elapsed * 25.0)
		for x in range(0, int(size.x), 3):
			var signal_height := sin(x * 1.21 + tick * 1.3) * cos(x * 0.61 + tick * 2.9)
			points.append(Vector2(x, size.y * 0.5 + signal_height * (2.0 + envelope * 8.0)))
		if points.size() > 1:
			draw_polyline(points, Color("#86ae91"), 1.4)
