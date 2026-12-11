class_name LobbyConsole
extends PanelContainer
## The front of the line selector: recessed phosphor glass above physical keys.

const PHOSPHOR := Color("#c8edc6")
const FAINT := Color("#94b1a2")
const PAPER := Color("#f4ddae")
const DARK := Color("#110d0a")

var _selector: HBoxContainer
var _recovery_key: Button
var _hash_input: LineEdit
var _invite_tail: Label
var _entry_name := ""
var _focus_name := ""
var _caret := 0
var _selection := Vector2i(-1, -1)
var _step_keys: Array[Button] = []
var _signal_active := false
var _action: Button
var _input: LineEdit
var _tiers: Array[Button] = []


@onready var _face := VBoxContainer.new()
@onready var _glass := VBoxContainer.new()
@onready var _keys := HBoxContainer.new()
@onready var _utilities := HBoxContainer.new()
@onready var _status := Label.new()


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
	_face.add_child(_utilities)
	_utilities.add_theme_constant_override("separation", 6)
	_utilities.hide()
	_face.add_child(_status)
	_status.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_status.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_status.add_theme_color_override("font_color", PAPER)
	_status.hide()
	_face.add_child(_disclaimer_plate())
	resized.connect(queue_redraw)


## The contest rules require this exact English line in the app, so it is never translated.
func _disclaimer_plate() -> Label:
	var plate := _label("", 12, FAINT)
	plate.auto_translate_mode = Node.AUTO_TRANSLATE_MODE_DISABLED
	plate.text = "This project is not audited, endorsed or operated by Zama. Use at your own risk."
	plate.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	return plate


func _draw() -> void:
	for x: float in [6.0, size.x - 6.0]:
		for y: float in [7.0, size.y - 8.0]:
			var point := Vector2(x, y)
			draw_circle(point, 3.2, DARK)
			draw_circle(point - Vector2(0, 1), 2.7, Color("#89775b"))
			draw_line(point + Vector2(-2, 0), point + Vector2(2, -2), DARK)


func clear_face() -> void:
	_focus_name = ""
	_remember_focus(_input, _entry_name)
	_remember_focus(_hash_input, "hash")
	for subpanel in [_glass, _keys, _utilities]:
		for control in subpanel.get_children():
			subpanel.remove_child(control)
			control.queue_free()
	_action = null
	_input = null
	_hash_input = null
	_invite_tail = null
	_recovery_key = null
	_step_keys.clear()
	_selector = null
	_tiers.clear()
	_utilities.hide()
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
	var minus := _button("-", step.bind(-10), false, false)
	minus.custom_minimum_size.x = 46
	minus.accessibility_name = tr("LOBBY_LOWER")
	row.add_child(minus)
	_input = _entry(value, edit)
	_input.alignment = HORIZONTAL_ALIGNMENT_CENTER
	_input.virtual_keyboard_type = LineEdit.KEYBOARD_TYPE_NUMBER_DECIMAL
	_entry_name = "stake"
	row.add_child(_input)
	var plus := _button("+", step.bind(10), false, false)
	plus.custom_minimum_size.x = 46
	plus.accessibility_name = tr("LOBBY_RAISE")
	row.add_child(plus)
	_step_keys.assign([minus, plus])


func invite_input(game_id: String, edit: Callable) -> void:
	_input = _entry(game_id, edit)
	_input.placeholder_text = tr("LOBBY_GAME_ID")
	_input.virtual_keyboard_type = LineEdit.KEYBOARD_TYPE_NUMBER
	_glass.add_child(_input)
	_entry_name = "invite"
	_invite_tail = _label("", 14, FAINT)
	_glass.add_child(_invite_tail)
	show_invite_tail(game_id)


func show_invite_tail(game_id: String) -> void:
	_invite_tail.visible = game_id.length() > 22 and game_id.length() <= 78 and game_id.is_valid_int()
	if _invite_tail.visible:
		_invite_tail.text = tr("LOBBY_ID_END") % game_id.right(8)


func recovery(hash_text: String, edit: Callable) -> void:
	_hash_input = _entry(hash_text, edit)
	_hash_input.placeholder_text = tr("LOBBY_TX_HASH")
	_glass.add_child(_hash_input)


func utility(text: String, callback: Callable, disabled: bool) -> void:
	var button := _button(text, callback, false, disabled)
	button.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_utilities.add_child(button)
	_utilities.show()
	if text == "LOBBY_RECOVER":
		_recovery_key = button


func training_key(callback: Callable, beckon: bool) -> void:
	utility("TRAINING", callback, false)
	var button := _utilities.get_child(-1) as Button
	var lamp := LineSignal.new()
	lamp.name = "TrainingLamp"
	button.add_child(lamp)
	lamp.set_anchors_and_offsets_preset(Control.PRESET_CENTER_RIGHT)
	lamp.offset_left = -28.0
	lamp.offset_right = -12.0
	lamp.offset_top = -11.0
	lamp.set_active(beckon)


func set_utility_disabled(disabled: bool) -> void:
	_recovery_key.disabled = disabled


func lock_entries(locked: bool) -> void:
	for entry in [_input, _hash_input]:
		if entry != null:
			entry.editable = not locked
	for button in _tiers + _step_keys:
		button.disabled = locked


func _remember_focus(entry: LineEdit, entry_name: String) -> void:
	if entry == null or not entry.has_focus():
		return
	_focus_name = entry_name
	_caret = entry.caret_column
	_selection = Vector2i(entry.get_selection_from_column(), entry.get_selection_to_column())


func restore_entry_focus() -> void:
	var entry := _hash_input if _focus_name == "hash" else _input
	if _focus_name.is_empty() or entry == null or not entry.editable:
		return
	if _focus_name != "hash" and _focus_name != _entry_name:
		return
	entry.grab_focus()
	entry.caret_column = _caret
	if _selection.x >= 0:
		entry.select(_selection.x, _selection.y)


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
