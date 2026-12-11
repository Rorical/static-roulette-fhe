extends CanvasLayer

signal restock_requested(item: Item.Type)
signal mix_requested(total: int, dirty: int)
signal reset_requested
signal leave_requested

const Style := preload("res://ui/training/instrument_style.gd")
const Catalog := preload("res://ui/training/training_catalog.gd")

var _panel := PanelContainer.new()
var _rows := VBoxContainer.new()
var _title: Label
var _state: Label
var _counts: Label
var _order: Label
var _tray_status: Label
var _total := OptionButton.new()
var _dirty := OptionButton.new()
var _stock := OptionButton.new()
var _load: Button
var _reset: Button
var _wide := BoxContainer.new()
var _total_at_deal := 4


func _ready() -> void:
	layer = 3
	add_child(_panel)
	_panel.theme = Style.theme()
	_panel.add_theme_stylebox_override("panel", Style.plate("#302a20", "#9b8056", 10, 6))
	_panel.add_child(_rows)
	_rows.add_theme_constant_override("separation", 6)
	_build_readout()
	_build_controls()
	get_window().size_changed.connect(_fit)
	_panel.minimum_size_changed.connect(_fit.call_deferred)
	_fit()


func update_duel(duel: Duel, dirty_at_deal: int, busy: bool, reveal: bool) -> void:
	var state := "TRAINING_YOUR_TURN" if duel.active_side == Desk.PLAYER_SIDE else "TRAINING_ENTITY_TURN"
	if duel.winner != Duel.NO_WINNER:
		state = "WIN" if duel.winner == Desk.PLAYER_SIDE else "LOSS"
	_state.text = tr(state)
	_counts.text = tr("TRAINING_LOAD_COUNTS") % [duel.round_number, _total_at_deal - dirty_at_deal, dirty_at_deal]
	var stock_count := duel.sides[Desk.PLAYER_SIDE].items.size()
	_tray_status.text = "%d / %d" % [stock_count, Duel.ITEM_SLOTS]
	_stock.disabled = busy or stock_count >= Duel.ITEM_SLOTS or duel.winner != Duel.NO_WINNER
	_order.visible = reveal
	if reveal:
		var tape_order := PackedStringArray()
		for tape: Tape in duel.tapes:
			tape_order.append("○" if tape.kind == Tape.Kind.WHITE_NOISE else "●")
		_order.text = tr("TRAINING_ORDER") % "  ".join(tape_order)


func set_mix(total: int, dirty: int) -> void:
	_total_at_deal = total
	_total.select(total - Duel.FEWEST_TAPES)
	_fill_dirty()
	_dirty.select(dirty - 1)


func _build_readout() -> void:
	var readout := PanelContainer.new()
	readout.add_theme_stylebox_override("panel", Style.plate("#0d1914", "#5d624a", 7))
	_rows.add_child(readout)
	var tube := VBoxContainer.new()
	readout.add_child(tube)
	var header := HBoxContainer.new()
	tube.add_child(header)
	_title = Style.label("TRAINING_PRACTICE", 20, Style.PHOSPHOR)
	_title.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	header.add_child(_title)
	_state = Style.label("", 16, Style.PHOSPHOR)
	header.add_child(_state)
	_counts = Style.label("", 14, Style.DIM)
	_counts.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	tube.add_child(_counts)
	_order = Style.label("", 15, Color("#ffbb6a"))
	_order.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	tube.add_child(_order)
	_order.hide()


func _build_controls() -> void:
	_rows.add_child(_wide)
	_wide.add_theme_constant_override("separation", 6)
	var mix := HBoxContainer.new()
	_wide.add_child(mix)
	mix.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	mix.add_child(_dial("TRAINING_TOTAL", _total))
	mix.add_child(_dial("TRAINING_CONTAMINATED_COUNT", _dirty))
	for total in range(Duel.FEWEST_TAPES, Duel.MOST_TAPES + 1):
		_total.add_item(str(total), total)
	_total.item_selected.connect(_fill_dirty.unbind(1))
	_load = Style.key("TRAINING_LOAD", _load_mix)
	_load.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_load.size_flags_vertical = Control.SIZE_SHRINK_END
	mix.add_child(_load)

	var supply := HBoxContainer.new()
	supply.add_theme_constant_override("separation", 6)
	_wide.add_child(supply)
	supply.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_style_option(_stock)
	_stock.size_flags_vertical = Control.SIZE_SHRINK_END
	_stock.fit_to_longest_item = false
	_stock.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_stock.add_item(tr("TRAINING_RESTOCK"))
	_stock.set_item_disabled(0, true)
	for item in Catalog.ITEMS:
		_stock.add_item(tr(ItemLook.NAMES[item]), item)
	_stock.select(0)
	_stock.item_selected.connect(_restock)
	supply.add_child(_stock)
	_tray_status = Style.label("", 15, Style.DIM)
	supply.add_child(_tray_status)

	var footer := HBoxContainer.new()
	_rows.add_child(footer)
	footer.alignment = BoxContainer.ALIGNMENT_END
	footer.add_theme_constant_override("separation", 6)
	_reset = Style.key("TRAINING_RESET", func() -> void: reset_requested.emit())
	footer.add_child(_reset)
	footer.add_child(Style.key("LOBBY_RETURN", func() -> void: leave_requested.emit()))


func _dial(caption: String, option: OptionButton) -> VBoxContainer:
	var column := VBoxContainer.new()
	column.add_theme_constant_override("separation", 2)
	column.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	column.add_child(Style.label(caption, 14, Style.DIM))
	_style_option(option)
	column.add_child(option)
	return column


func _style_option(option: OptionButton) -> void:
	option.custom_minimum_size.y = 44
	option.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS


func _fill_dirty() -> void:
	var old := _dirty.get_selected_id()
	_dirty.clear()
	for amount in range(1, _total.get_selected_id()):
		_dirty.add_item(str(amount), amount)
	_dirty.select(clampi(old, 1, _dirty.item_count) - 1)


func _load_mix() -> void:
	mix_requested.emit(_total.get_selected_id(), _dirty.get_selected_id())


func _restock(selection: int) -> void:
	_stock.select(0)
	restock_requested.emit(_stock.get_item_id(selection) as Item.Type)


func _fit() -> void:
	var canvas := get_viewport().get_visible_rect().size
	var window := Vector2(get_window().size)
	var units := canvas.x / maxf(window.x, 1.0)
	var width := minf(window.x - 24.0, 696.0)
	_wide.vertical = window.x < 680.0
	_panel.scale = Vector2.ONE * units
	_panel.size = Vector2(width, _panel.get_combined_minimum_size().y)
	_panel.position = Vector2(
		(canvas.x - width * units) * 0.5,
		canvas.y - (_panel.size.y + 12.0) * units
	).round()
