extends CanvasLayer

signal exited

const Catalog := preload("res://ui/training/training_catalog.gd")
const Style := preload("res://ui/training/instrument_style.gd")
const Turntable := preload("res://ui/training/turntable.gd")

var index := 0
var _frame := PanelContainer.new()
var _body := BoxContainer.new()
var _stage := Turntable.new()
var _readout := PanelContainer.new()
var _nameplate: Label
var _effect: Label
var _privacy: Label
var _folio: Label


func _ready() -> void:
	layer = 3
	var backdrop := ColorRect.new()
	add_child(backdrop)
	backdrop.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	backdrop.color = Color("#11130f")
	backdrop.add_child(_frame)
	_frame.theme = Style.theme()
	_frame.add_theme_stylebox_override("panel", Style.plate("#2e2b22", "#937853", 14, 7))
	var stack := VBoxContainer.new()
	stack.add_theme_constant_override("separation", 12)
	_frame.add_child(stack)
	_build_header(stack)
	_body.add_theme_constant_override("separation", 12)
	_body.size_flags_vertical = Control.SIZE_EXPAND_FILL
	stack.add_child(_body)
	_build_stage()
	_build_readout()
	_build_transport(stack)
	get_window().size_changed.connect(_fit)
	_fit()
	show_entry(0)


func show_entry(entry: int) -> void:
	index = posmod(entry, Catalog.count())
	var notes := Catalog.notes(index)
	_nameplate.text = notes[0]
	_effect.text = notes[1]
	_privacy.text = notes[2]
	_folio.text = "%02d / %02d" % [index + 1, Catalog.count()]
	_stage.show_model(index)


func step(direction: int) -> void:
	show_entry(index + direction)


func _build_header(stack: VBoxContainer) -> void:
	var header := HBoxContainer.new()
	stack.add_child(header)
	var title := Style.label("TRAINING_ITEMS", 23)
	title.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	header.add_child(title)
	header.add_child(Style.key("LOBBY_RETURN", _leave))


func _build_stage() -> void:
	var rim := PanelContainer.new()
	rim.add_theme_stylebox_override("panel", Style.plate("#181a15", "#6e634a", 4))
	rim.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	rim.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_body.add_child(rim)
	rim.add_child(_stage)
	var zoom := HBoxContainer.new()
	zoom.alignment = BoxContainer.ALIGNMENT_END
	zoom.size_flags_horizontal = Control.SIZE_SHRINK_END
	zoom.size_flags_vertical = Control.SIZE_SHRINK_END
	zoom.mouse_filter = Control.MOUSE_FILTER_IGNORE
	rim.add_child(zoom)
	for spec in [["-", 1.0 / 1.2, "TRAINING_ZOOM_OUT"], ["+", 1.2, "TRAINING_ZOOM_IN"]]:
		var key := Style.key(spec[0], _stage.zoom_by.bind(spec[1]))
		key.custom_minimum_size.x = 44
		key.tooltip_text = spec[2]
		zoom.add_child(key)


func _build_readout() -> void:
	_readout.add_theme_stylebox_override("panel", Style.plate("#101a16", "#60644c", 16))
	_readout.size_flags_vertical = Control.SIZE_FILL
	_body.add_child(_readout)
	var fields := VBoxContainer.new()
	fields.add_theme_constant_override("separation", 10)
	_readout.add_child(fields)
	_nameplate = Style.label("", 26, Style.PHOSPHOR)
	_nameplate.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	fields.add_child(_nameplate)
	fields.add_child(HSeparator.new())
	_effect = Style.label("", 19)
	_effect.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	fields.add_child(_effect)
	var privacy_heading := Style.label("TRAINING_PRIVACY", 15, Style.PHOSPHOR)
	fields.add_child(privacy_heading)
	_privacy = Style.label("", 17, Style.DIM)
	_privacy.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	fields.add_child(_privacy)


func _build_transport(stack: VBoxContainer) -> void:
	var transport := HBoxContainer.new()
	transport.add_theme_constant_override("separation", 8)
	stack.add_child(transport)
	var previous := Style.key("TRAINING_PREVIOUS", step.bind(-1))
	previous.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	transport.add_child(previous)
	_folio = Style.label("", 17, Style.PHOSPHOR)
	_folio.custom_minimum_size.x = 76
	_folio.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	transport.add_child(_folio)
	var next := Style.key("TRAINING_NEXT", step.bind(1))
	next.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	transport.add_child(next)


func _fit() -> void:
	var canvas := get_viewport().get_visible_rect().size
	var window := CssWindow.size(get_window())
	var units := canvas.x / maxf(window.x, 1.0)
	var portrait := window.x < 680.0
	_body.vertical = portrait
	_readout.custom_minimum_size.x = 0 if portrait else 306
	_stage.custom_minimum_size.y = 200 if portrait else 280
	var physical_size := Vector2(minf(990.0, window.x - 24.0), minf(window.y - 32.0, 550.0 if not portrait else 760.0))
	_frame.scale = Vector2.ONE * units
	_frame.size = physical_size
	_frame.position = ((canvas - physical_size * units) * 0.5).round()


func _unhandled_key_input(event: InputEvent) -> void:
	if event.is_action_pressed("ui_cancel"):
		_leave()
	elif event.is_action_pressed("ui_left"):
		step(-1)
	elif event.is_action_pressed("ui_right"):
		step(1)
	else:
		return
	get_viewport().set_input_as_handled()


func _leave() -> void:
	hide()
	exited.emit()
	queue_free()
