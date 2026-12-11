extends RefCounted
## Pixel instruments share the room font and square-edged pushbuttons.

const GREEN := Color("#ade4ac")
const AMBER := Color("#f0c686")


static func plate(color: Color, edge := Color.TRANSPARENT, margin := 0) -> StyleBoxFlat:
	var style := StyleBoxFlat.new()
	style.bg_color = color
	style.border_color = edge
	style.set_border_width_all(0 if edge == Color.TRANSPARENT else 1)
	style.content_margin_left = margin
	style.content_margin_right = margin
	return style


static func button(text: String, ink: Color, height: int) -> Button:
	var key := Button.new()
	key.text = text
	key.custom_minimum_size.y = height
	key.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	key.add_theme_font_size_override("font_size", 18)
	for state: String in ["font_color", "font_hover_color", "font_focus_color", "font_pressed_color"]:
		key.add_theme_color_override(state, ink)
	key.add_theme_color_override("font_disabled_color", ink.lerp(Color("#282923"), 0.55))
	key.add_theme_stylebox_override("normal", plate(ink.darkened(0.92), ink.darkened(0.65), 8))
	key.add_theme_stylebox_override("hover", plate(ink.darkened(0.82), ink.darkened(0.42), 8))
	key.add_theme_stylebox_override("pressed", plate(ink.darkened(0.75), ink, 8))
	key.add_theme_stylebox_override("disabled", plate(ink.darkened(0.95), ink.darkened(0.81), 8))
	var focus := plate(Color.TRANSPARENT, ink)
	focus.draw_center = false
	key.add_theme_stylebox_override("focus", focus)
	return key


static func label(text: String, ink: Color, font_size: int, align := HORIZONTAL_ALIGNMENT_LEFT) -> Label:
	var display := Label.new()
	display.text = text
	display.horizontal_alignment = align
	display.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	display.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	display.add_theme_font_size_override("font_size", font_size)
	display.add_theme_color_override("font_color", ink)
	return display


static func short_address(address: String) -> String:
	if address.length() <= 12:
		return address
	return "%s…%s" % [address.left(6), address.right(4)]
