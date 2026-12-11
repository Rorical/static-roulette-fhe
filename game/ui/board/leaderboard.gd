extends PanelContainer
## load_page(offset, limit, mode) returns the request ID for one ranked page.

signal roll_requested
signal exit_requested

const Face := preload("res://ui/board/terminal_face.gd")
const INK := Face.GREEN
const DIM := Color("#79ac83")
const PAGE_SIZE := 5
const PVP_COLUMN_WIDTHS := [38, 105, 51, 61, 53, 59]
const PVE_COLUMN_WIDTHS := [50, 178, 139]

var load_page: Callable

var _rows: Array[Dictionary] = []
var _own_rank := 0
var _page := 0
var _total := 0
var _request_id: Variant = null
var _failed := false
var _mode := "pvp"

var _body := VBoxContainer.new()
var _columns: HBoxContainer
var _table := VBoxContainer.new()
var _page_label: Label
var _pve: Button
var _pvp: Button
var _roll: Button
var _previous: Button
var _next: Button


func _ready() -> void:
	add_theme_stylebox_override("panel", Face.plate(Color("#101f18"), Color("#345747"), 12))
	add_child(_body)
	_body.add_theme_constant_override("separation", 3)
	var heading := HBoxContainer.new()
	var title := Face.label("BOARD_TITLE", INK, 24)
	title.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	heading.add_child(title)
	_roll = Face.button("BOARD_LAST_ROLL", INK, 48)
	_roll.disabled = true
	_roll.pressed.connect(func() -> void: roll_requested.emit())
	heading.add_child(_roll)
	var close := Face.button("×", INK, 48)
	close.custom_minimum_size.x = 58
	close.tooltip_text = "BOARD_CLOSE"
	close.accessibility_name = "BOARD_CLOSE"
	close.pressed.connect(func() -> void: exit_requested.emit())
	heading.add_child(close)
	_body.add_child(heading)

	var tabs := HBoxContainer.new()
	_pve = Face.button("BOARD_PVE", DIM, 46)
	_pvp = Face.button("BOARD_PVP", DIM, 46)
	var group := ButtonGroup.new()
	for key: Button in [_pve, _pvp]:
		key.toggle_mode = true
		key.button_group = group
		key.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		tabs.add_child(key)
	_pvp.button_pressed = true
	_pve.pressed.connect(_select_view.bind("pve"))
	_pvp.pressed.connect(_select_view.bind("pvp"))
	_body.add_child(tabs)

	_set_columns()
	_table.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_table.add_theme_constant_override("separation", 0)
	_body.add_child(_table)

	var nav := HBoxContainer.new()
	_previous = Face.button("‹", INK, 47)
	_next = Face.button("›", INK, 47)
	_page_label = Face.label("", DIM, 17, HORIZONTAL_ALIGNMENT_CENTER)
	_page_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	for key: Button in [_previous, _next]:
		key.custom_minimum_size.x = 65
	_previous.accessibility_name = "BOARD_PREVIOUS"
	_next.accessibility_name = "BOARD_NEXT"
	_previous.pressed.connect(_move.bind(-1))
	_next.pressed.connect(_move.bind(1))
	nav.add_child(_previous)
	nav.add_child(_page_label)
	nav.add_child(_next)
	_body.add_child(nav)
	_refresh()


func reload() -> void:
	_request_id = load_page.call(_page * PAGE_SIZE, PAGE_SIZE, _mode)
	_failed = _request_id == null
	_refresh()


func apply_leaderboard(message: Dictionary) -> void:
	if _request_id == null or message.requestId != _request_id:
		return
	if message.mode != _mode or int(message.offset) != _page * PAGE_SIZE:
		return
	_rows.assign(message.rows)
	_total = int(message.total)
	_own_rank = int(message.you.rank) if message.you != null else 0
	_request_id = null
	if _page >= _page_count():
		_page = _page_count() - 1
		reload()
		return
	_refresh()


func clear_player_rank() -> void:
	_own_rank = 0
	_refresh()


func load_failed(request_id: Variant) -> void:
	if _request_id == null or request_id != _request_id:
		return
	_request_id = null
	_failed = true
	_refresh()


func set_roll_available(available: bool) -> void:
	_roll.disabled = not available


func _select_view(mode: String) -> void:
	if _mode == mode:
		return
	_mode = mode
	_page = 0
	_total = 0
	_own_rank = 0
	_set_columns()
	reload()


func _set_columns() -> void:
	if _columns != null:
		_body.remove_child(_columns)
		_columns.queue_free()
	var headings: Array[String] = ["#", "BOARD_ADDRESS", "BOARD_PVE_WINS"]
	if _mode == "pvp":
		headings = ["#", "BOARD_ADDRESS", "BOARD_WINS", "BOARD_LOSSES", "BOARD_ELO", "BOARD_STREAK"]
	_columns = _row(headings, DIM)
	_body.add_child(_columns)
	_body.move_child(_columns, 2)


func _page_count() -> int:
	return maxi(1, ceili(float(_total) / PAGE_SIZE))


func _move(step: int) -> void:
	_page = clampi(_page + step, 0, _page_count() - 1)
	reload()


func _refresh() -> void:
	var loading := _request_id != null
	for child: Node in _table.get_children():
		_table.remove_child(child)
		child.queue_free()
	_page_label.text = "%d / %d" % [_page + 1, _page_count()] if _total > 0 else "—"
	if _own_rank > 0:
		_page_label.text += "   ·   " + tr("BOARD_YOU_RANK") % _own_rank
	_previous.disabled = loading or _page == 0
	_next.disabled = loading or _page + 1 >= _page_count()
	_pve.disabled = loading
	_pvp.disabled = loading
	if _failed:
		var center := CenterContainer.new()
		center.size_flags_vertical = Control.SIZE_EXPAND_FILL
		_table.add_child(center)
		var retry := Face.button("RETRY", INK, 46)
		retry.pressed.connect(reload)
		center.add_child(retry)
		return
	if loading or _rows.is_empty():
		var status := Face.label("BOARD_SCANNING" if loading else "BOARD_EMPTY", DIM, 18, HORIZONTAL_ALIGNMENT_CENTER)
		status.size_flags_vertical = Control.SIZE_EXPAND_FILL
		_table.add_child(status)
		return
	for player: Dictionary in _rows:
		_add_player(player)


func _add_player(player: Dictionary) -> void:
	var address := str(player.address)
	var rank := int(player.rank)
	var own_row := rank == _own_rank
	var band := PanelContainer.new()
	var background := Color("#15271d") if rank % 2 == 1 else Color("#101f18")
	if own_row:
		background = Color("#345645")
	band.add_theme_stylebox_override("panel", Face.plate(background))
	band.custom_minimum_size.y = 27
	_table.add_child(band)
	var values: Array[String] = [str(rank), Face.short_address(address)]
	if _mode == "pve":
		values.append(String.num(player.pveWins, 0))
	else:
		for stat: String in ["wins", "losses", "rating", "streak"]:
			values.append(String.num(player[stat], 0))
	var row := _row(values, Color("#d7ffc4") if own_row else INK)
	row.get_child(1).tooltip_text = address
	band.add_child(row)


func _row(values: Array[String], ink: Color) -> HBoxContainer:
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 0)
	var widths := PVE_COLUMN_WIDTHS if _mode == "pve" else PVP_COLUMN_WIDTHS
	for index in values.size():
		var align := HORIZONTAL_ALIGNMENT_LEFT if index == 1 else HORIZONTAL_ALIGNMENT_CENTER
		var font_size := 16 if index == 1 and values[index].begins_with("0x") else 18
		var field := Face.label(values[index], ink, font_size, align)
		field.custom_minimum_size.x = widths[index]
		field.tooltip_text = values[index]
		row.add_child(field)
	return row
