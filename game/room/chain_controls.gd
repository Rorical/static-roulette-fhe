class_name ChainControls
extends CenterContainer
## Small instrument readout for session setup and confirmation waits.

signal command_pressed(command: String)

const INK := Color(0.92, 0.75, 0.51)
const PANEL := Color(0.10, 0.07, 0.04, 0.92)

var _status := Label.new()
var _detail := Label.new()
var _button := Button.new()
var _command := ""


func _ready() -> void:
	set_anchors_and_offsets_preset(Control.PRESET_BOTTOM_WIDE)
	mouse_filter = Control.MOUSE_FILTER_IGNORE

	var panel := PanelContainer.new()
	panel.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var background := StyleBoxFlat.new()
	background.bg_color = PANEL
	background.border_color = INK.darkened(0.55)
	background.set_border_width_all(1)
	background.content_margin_left = 18
	background.content_margin_right = 18
	background.content_margin_top = 10
	background.content_margin_bottom = 10
	panel.add_theme_stylebox_override("panel", background)
	add_child(panel)

	var rows := VBoxContainer.new()
	rows.mouse_filter = Control.MOUSE_FILTER_IGNORE
	rows.add_theme_constant_override("separation", 7)
	panel.add_child(rows)
	for label: Label in [_status, _detail]:
		label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		label.add_theme_color_override("font_color", INK)
		rows.add_child(label)
	_button.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	_button.pressed.connect(func() -> void: command_pressed.emit(_command))
	rows.add_child(_button)
	get_window().size_changed.connect(_fit_window)
	_fit_window()
	hide()


func display(message: String, button_text := "", command := "", detail := "") -> void:
	_command = command
	_status.text = tr(message) if not message.is_empty() else ""
	_status.visible = not message.is_empty()
	_detail.text = tr(detail) if not detail.is_empty() else ""
	_detail.visible = not detail.is_empty()
	_button.text = tr(button_text) if not button_text.is_empty() else ""
	_button.visible = not button_text.is_empty()
	visible = _status.visible or _detail.visible or _button.visible
	_fit_labels()


func font_scale() -> float:
	return clampf(1000.0 / maxf(get_window().size.x, 1.0), 1.0, 2.5)


func _fit_window() -> void:
	var factor := font_scale()
	offset_bottom = -24 * factor
	offset_top = -150 * factor
	_status.add_theme_font_size_override("font_size", roundi(24 * factor))
	_detail.add_theme_font_size_override("font_size", roundi(17 * factor))
	_button.add_theme_font_size_override("font_size", roundi(22 * factor))
	_button.custom_minimum_size.y = 44 * factor

	_fit_labels()


func _fit_labels() -> void:
	var available_width := get_viewport_rect().size.x * 0.86 - 36.0
	for label: Label in [_status, _detail]:
		var font := label.get_theme_font("font")
		var font_size := label.get_theme_font_size("font_size")
		var text_width := font.get_string_size(label.text, HORIZONTAL_ALIGNMENT_LEFT, -1, font_size).x
		label.custom_minimum_size.x = minf(ceilf(text_width) + 2.0, available_width)
