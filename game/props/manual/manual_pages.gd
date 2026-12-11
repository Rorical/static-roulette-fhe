extends CanvasLayer
## The field manual is a modal leaf over the desk. The reader keeps their page
## as they put the book down and pick it up again.

const Catalog := preload("res://ui/training/training_catalog.gd")
const FIRST_ITEM_PAGE := 4
const REFERENCE := [
	["TUT_MANUAL_TAPES", "TUT_REF_TAPES"],
	["TUT_MANUAL_METERS", "TUT_REF_METERS"],
	["TUT_MANUAL_OVERLOAD", "TUT_REF_OVERLOAD"],
	["TUT_MANUAL_SEALED", "TUT_REF_SEALED"],
	["ITEM_OSCILLOSCOPE", "TUT_REF_SCOPE"],
	["ITEM_MONITOR_LOG", "TUT_REF_LOG"],
	["ITEM_DEGAUSSER", "TUT_REF_DEGAUSS"],
	["ITEM_OVERWRITE_HEAD", "TUT_REF_OVERWRITE"],
	["ITEM_JAMMER", "TUT_REF_JAMMER"],
	["ITEM_GRAPPLE_HOOK", "TUT_REF_HOOK"],
	["ITEM_AMP_KNOB", "TUT_REF_AMP"],
	["ITEM_EARPLUGS", "TUT_REF_EARPLUGS"],
]
const INK := Color("#32241b")
const RUBBER := Color("#e2cfa3")
const PAPER := Color("#ddc792")

var _page := 0
var _drill_note := ""
var _rows := VBoxContainer.new()
var _paper := PanelContainer.new()
var _margin := StyleBoxFlat.new()
var _stamp := Label.new()
var _title := Label.new()
var _entry := Label.new()
var _illustration := TextureRect.new()
var _folio := Label.new()
var _previous := Button.new()
var _next := Button.new()
var _close := Button.new()
var _flip := AudioStreamPlayer.new()


func _ready() -> void:
	layer = 10
	var backdrop := ColorRect.new()
	backdrop.color = Color(0.025, 0.018, 0.014, 0.74)
	backdrop.mouse_filter = Control.MOUSE_FILTER_STOP
	add_child(backdrop)
	backdrop.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)

	var placement := CenterContainer.new()
	placement.mouse_filter = Control.MOUSE_FILTER_IGNORE
	backdrop.add_child(placement)
	placement.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_margin.bg_color = PAPER
	_margin.border_color = Color("#67472c")
	_margin.set_border_width_all(2)
	_paper.add_theme_stylebox_override("panel", _margin)
	placement.add_child(_paper)

	_paper.add_child(_rows)
	var header := HBoxContainer.new()
	_rows.add_child(header)
	_stamp.text = "TUT_MANUAL_TITLE"
	_stamp.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	header.add_child(_stamp)
	_folio.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	header.add_child(_folio)
	_rows.add_child(HSeparator.new())
	_title.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_rows.add_child(_title)
	_illustration.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	_illustration.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	_illustration.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_rows.add_child(_illustration)
	_entry.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_entry.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_rows.add_child(_entry)
	var navigation := HBoxContainer.new()
	navigation.alignment = BoxContainer.ALIGNMENT_CENTER
	navigation.add_theme_constant_override("separation", 12)
	_rows.add_child(navigation)
	for label: Label in [_stamp, _title, _entry, _folio]:
		label.add_theme_color_override("font_color", INK)
	_button(_previous, "TUT_MANUAL_PREV", navigation, _turn_page.bind(-1))
	_button(_close, "TUT_MANUAL_CLOSE", navigation, hide)
	_button(_next, "TUT_MANUAL_NEXT", navigation, _turn_page.bind(1))
	_flip.stream = preload("res://audio/page_flip.wav")
	_flip.volume_db = -12
	add_child(_flip)

	get_window().size_changed.connect(_fit)
	_fit()
	_display_page()


func set_drill_note(line: String) -> void:
	if _drill_note.is_empty() and not line.is_empty():
		_page = -1
	_drill_note = line
	_display_page()


func open_page() -> void:
	show()
	_close.grab_focus()


func _input(event: InputEvent) -> void:
	if not visible:
		return
	if event.is_action_pressed("ui_cancel"):
		hide()
		get_viewport().set_input_as_handled()
	elif event.is_action_pressed("ui_page_up"):
		_turn_page(-1)
		get_viewport().set_input_as_handled()
	elif event.is_action_pressed("ui_page_down"):
		_turn_page(1)
		get_viewport().set_input_as_handled()


func _button(button: Button, key: String, parent: Control, action: Callable) -> void:
	button.text = key
	button.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	button.pressed.connect(action)
	var normal := StyleBoxFlat.new()
	normal.bg_color = RUBBER
	normal.border_color = INK
	normal.set_border_width_all(1)
	normal.content_margin_left = 11
	normal.content_margin_right = 11
	var hover := normal.duplicate() as StyleBoxFlat
	hover.bg_color = RUBBER.lightened(0.2)
	button.add_theme_stylebox_override("normal", normal)
	button.add_theme_stylebox_override("hover", hover)
	button.add_theme_stylebox_override("pressed", hover)
	button.add_theme_stylebox_override("disabled", normal)
	button.add_theme_color_override("font_disabled_color", INK.lightened(0.35))
	for state in ["font_color", "font_hover_color", "font_pressed_color", "font_focus_color"]:
		button.add_theme_color_override(state, INK)
	parent.add_child(button)


func _fit() -> void:
	var window_size := CssWindow.size(get_window())
	var canvas := get_viewport().get_visible_rect().size
	var units := canvas.x / maxf(window_size.x, 1.0)
	var margin := 20.0 * units
	_paper.custom_minimum_size = Vector2(minf(canvas.x - 2.0 * margin, 500.0 * units), 330.0 * units)
	for side in [SIDE_LEFT, SIDE_RIGHT, SIDE_TOP, SIDE_BOTTOM]:
		_margin.set_content_margin(side, margin)
	_rows.add_theme_constant_override("separation", roundi(12.0 * units))
	_illustration.custom_minimum_size.y = (155.0 if window_size.x < 550.0 else 184.0) * units
	_title.add_theme_font_size_override("font_size", roundi(28.0 * units))
	_entry.add_theme_font_size_override("font_size", roundi(20.0 * units))
	for label: Label in [_stamp, _folio]:
		label.add_theme_font_size_override("font_size", roundi(16.0 * units))
	for button: Button in [_previous, _next, _close]:
		button.add_theme_font_size_override("font_size", roundi(16.0 * units))
		button.custom_minimum_size.y = 44.0 * units


func _turn_page(offset: int) -> void:
	var new_page := clampi(_page + offset, _first_page(), REFERENCE.size() - 1)
	if _page == new_page:
		return
	_page = new_page
	_display_page()
	_flip.play(0.3)


func _first_page() -> int:
	return 0 if _drill_note.is_empty() else -1


func _display_page() -> void:
	_title.text = "TUT_DRILL_NOTE" if _page == -1 else REFERENCE[_page][0]
	_entry.text = _drill_note if _page == -1 else REFERENCE[_page][1]
	_illustration.visible = _page >= FIRST_ITEM_PAGE
	_illustration.texture = load(Catalog.illustration_path(_page - FIRST_ITEM_PAGE)) if _illustration.visible else null
	_folio.visible = _page >= 0
	_folio.text = "%02d / %02d" % [_page + 1, REFERENCE.size()]
	_previous.disabled = _page == _first_page()
	_next.disabled = _page == REFERENCE.size() - 1
