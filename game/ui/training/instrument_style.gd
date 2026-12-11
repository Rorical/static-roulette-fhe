extends RefCounted

const PAPER := Color("#f1daaa")
const PHOSPHOR := Color("#c4e4c0")
const DIM := Color("#a5b2a1")


static func theme() -> Theme:
	var result := Theme.new()
	var font: FontFile = preload("res://fonts/fusion-pixel/fusion-pixel-12px-proportional-zh_hans.otf.woff2").duplicate()
	font.oversampling = 1.0
	result.default_font = font
	result.default_font_size = 17
	for type in [&"Button", &"OptionButton"]:
		result.set_color("font_color", type, PAPER)
		result.set_color("font_hover_color", type, Color("#fff1cf"))
		result.set_color("font_pressed_color", type, Color("#fdd695"))
		result.set_color("font_disabled_color", type, Color("#9c9482"))
		result.set_stylebox("normal", type, plate("#4b4233", "#957e59", 8, 3))
		result.set_stylebox("hover", type, plate("#5b4e39", "#c3a474", 8, 3))
		result.set_stylebox("pressed", type, plate("#3e3324", "#d9a765", 8, 3))
		result.set_stylebox("disabled", type, plate("#2d2a23", "#615743", 8, 3))
		var focus := plate("#00000000", "#ebc678", 8, 3)
		focus.draw_center = false
		result.set_stylebox("focus", type, focus)
	result.set_stylebox("panel", &"PopupMenu", plate("#26261d", "#957e59", 8, 3))
	result.set_color("font_color", &"PopupMenu", PAPER)
	result.set_constant("v_separation", &"PopupMenu", 10)
	return result


static func plate(fill: String, edge: String, margin: int, radius := 4) -> StyleBoxFlat:
	var surface := StyleBoxFlat.new()
	surface.bg_color = Color(fill)
	surface.border_color = Color(edge)
	surface.set_border_width_all(1)
	surface.set_content_margin_all(margin)
	surface.set_corner_radius_all(radius)
	return surface


static func label(caption: String, font_size: int, color := PAPER) -> Label:
	var readout := Label.new()
	readout.text = caption
	readout.add_theme_font_size_override("font_size", font_size)
	readout.add_theme_color_override("font_color", color)
	readout.mouse_filter = Control.MOUSE_FILTER_IGNORE
	return readout


static func key(caption: String, action: Callable) -> Button:
	var control := Button.new()
	control.text = caption
	control.custom_minimum_size.y = 44
	control.pressed.connect(action)
	return control
