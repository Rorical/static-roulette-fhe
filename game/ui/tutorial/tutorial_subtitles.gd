extends CanvasLayer

signal exit_pressed

const INK := Color("#ffdeb0")

var _tray := MarginContainer.new()
var _transcript := PanelContainer.new()
var _caption := Label.new()
var _leave := Button.new()
var _backing := StyleBoxFlat.new()


func _ready() -> void:
	layer = 3
	var frame := Control.new()
	frame.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(frame)
	frame.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	frame.add_child(_tray)
	_tray.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_tray.set_anchors_and_offsets_preset(Control.PRESET_TOP_WIDE)
	var center := CenterContainer.new()
	center.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_tray.add_child(center)

	_transcript.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_backing.bg_color = Color(0.065, 0.042, 0.026, 0.94)
	_backing.border_color = Color("#84613b")
	_backing.border_width_left = 3
	_transcript.add_theme_stylebox_override("panel", _backing)
	center.add_child(_transcript)
	_caption.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_caption.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_caption.add_theme_color_override("font_color", INK)
	_transcript.add_child(_caption)

	var foot := HBoxContainer.new()
	foot.mouse_filter = Control.MOUSE_FILTER_IGNORE
	foot.alignment = BoxContainer.ALIGNMENT_END
	frame.add_child(foot)
	foot.set_anchors_and_offsets_preset(Control.PRESET_BOTTOM_WIDE)
	_leave.text = "TUT_SKIP"
	_leave.pressed.connect(func() -> void: exit_pressed.emit())
	foot.add_child(_leave)
	get_window().size_changed.connect(_fit)
	_fit()


func display(line: String) -> void:
	_caption.text = line
	_transcript.visible = not line.is_empty()
	_fit()


func offer_return(has_lobby: bool) -> void:
	_leave.text = "TUT_RETURN" if has_lobby else "TUT_EXIT"


func _fit() -> void:
	var screen := get_viewport().get_visible_rect().size
	var units := screen.x / maxf(CssWindow.size(get_window()).x, 1.0)
	var margin := 16.0 * units
	var width_blend := clampf((CssWindow.size(get_window()).x - 390.0) / 500.0, 0.0, 1.0)
	var font_size := roundi(lerpf(17.0, 22.0, width_blend) * units)
	_caption.add_theme_font_size_override("font_size", font_size)
	var line_width := _caption.get_theme_font("font").get_string_size(
		_caption.text, HORIZONTAL_ALIGNMENT_LEFT, -1, font_size
	).x
	_caption.custom_minimum_size.x = minf(line_width + 2.0, minf(screen.x - 4.0 * margin, 720.0 * units))
	_tray.offset_top = maxf(margin, (screen.y - screen.x) * 0.26)
	for side in [SIDE_LEFT, SIDE_RIGHT]:
		_backing.set_content_margin(side, margin)
	for side in [SIDE_TOP, SIDE_BOTTOM]:
		_backing.set_content_margin(side, 10.0 * units)
	_leave.add_theme_font_size_override("font_size", roundi(16.0 * units))
	_leave.custom_minimum_size.y = 44.0 * units
	var foot := _leave.get_parent() as Control
	foot.offset_right = -margin
	foot.offset_bottom = -margin
	foot.offset_top = -60.0 * units
