extends PanelContainer
## Wallet and session snapshots update values. Command completions release the
## local write lock, and the host can block writes during other commands.

signal command_requested(command: String, args: Array)

const Face := preload("res://ui/board/terminal_face.gd")
const INK := Face.AMBER

var _address := ""
var _connected := false
var _pve_approved := false
var _arena_approved := false
var _funded := false
var _balance: Variant = null
var _pending := ""
var _blocked := true
var _error := ""

var _identity: Label
var _amount: Label
var _connect: Button
var _reveal: Button
var _faucet: Button
var _approve_pve: Button
var _approve_arena: Button
var _fund: Button


func _ready() -> void:
	var style := Face.plate(Color("#211a13"), Color("#57402a"), 12)
	style.content_margin_top = 5
	add_theme_stylebox_override("panel", style)
	var body := VBoxContainer.new()
	body.add_theme_constant_override("separation", 4)
	add_child(body)

	var heading := HBoxContainer.new()
	var title := Face.label("BOARD_WALLET", INK, 22)
	title.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	heading.add_child(title)
	_identity = Face.label("", INK.darkened(0.20), 15, HORIZONTAL_ALIGNMENT_RIGHT)
	_identity.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_identity.size_flags_stretch_ratio = 2.8
	heading.add_child(_identity)
	body.add_child(heading)

	var display := PanelContainer.new()
	display.add_theme_stylebox_override("panel", Face.plate(Color("#120f0b"), Color("#533721"), 8))
	display.custom_minimum_size.y = 42
	body.add_child(display)
	var value := HBoxContainer.new()
	display.add_child(value)
	var unit := Face.label("CHIP", INK.darkened(0.18), 17)
	unit.custom_minimum_size.x = 60
	value.add_child(unit)
	_amount = Face.label("", INK, 24, HORIZONTAL_ALIGNMENT_RIGHT)
	_amount.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	value.add_child(_amount)

	var top := HBoxContainer.new()
	var bottom := HBoxContainer.new()
	body.add_child(top)
	body.add_child(bottom)
	_connect = _add_key(top, "BOARD_CONNECT", "connectWallet")
	_reveal = _add_key(top, "BOARD_REVEAL", "revealBalance")
	_faucet = _add_key(top, "BOARD_FAUCET", "faucet")
	_approve_pve = _add_key(bottom, "BOARD_APPROVE_PVE", "approveOperator", ["pve"])
	_approve_arena = _add_key(bottom, "BOARD_APPROVE_ARENA", "approveOperator", ["arena"])
	_fund = _add_key(bottom, "BOARD_FUND", "fund")
	for key: Button in [_approve_pve, _approve_arena, _fund]:
		key.add_theme_font_size_override("font_size", 16)
		key.add_theme_color_override("font_disabled_color", Color("#c7a776"))
	_refresh()


func apply_wallet(message: Dictionary) -> bool:
	var address := str(message.address) if message.connected else ""
	var changed := address.to_lower() != _address.to_lower()
	if changed:
		# The first account is part of connectWallet's normal completion.
		if _pending != "connectWallet" or not _address.is_empty():
			_pending = ""
		_error = ""
	_connected = message.connected
	_address = address
	_balance = message.chipBalance if _connected else null
	_pve_approved = _connected and message.operator.pve
	_arena_approved = _connected and message.operator.arena
	_funded = _connected and message.sessionFunded
	_refresh()
	return changed


func set_session_funded(funded: bool) -> void:
	_funded = _connected and funded
	_refresh()


func complete_command(command: String, message_key := "") -> void:
	if _pending.is_empty() or _pending != command:
		return
	_pending = ""
	_error = message_key
	_refresh()


func set_blocked(blocked: bool) -> void:
	if _blocked == blocked:
		return
	_blocked = blocked
	_refresh()


func _add_key(row: HBoxContainer, key: String, command: String, args := []) -> Button:
	var button := Face.button(key, INK, 55)
	button.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	button.pressed.connect(_request.bind(button, command, args))
	row.add_child(button)
	return button


func _request(button: Button, command: String, args: Array) -> void:
	if button.disabled:
		return
	_pending = command
	_error = ""
	_refresh()
	command_requested.emit(command, args)


func _refresh() -> void:
	var busy := _blocked or not _pending.is_empty()
	var identity := Face.short_address(_address) if _connected else "BOARD_OFFLINE"
	if not _error.is_empty():
		identity = _error
	elif busy:
		identity = "BOARD_WAITING"
	_identity.text = identity
	_identity.tooltip_text = _address if _error.is_empty() else tr(_error)
	var amount := _format_chip(str(_balance)) if _balance != null else ""
	_amount.text = amount if _balance != null else "••••••"
	_amount.tooltip_text = amount
	_amount.add_theme_font_size_override("font_size", 20 if amount.length() > 17 else 24)
	_connect.visible = not _connected
	_reveal.visible = _connected
	_reveal.text = "BOARD_BALANCE_REVEALED" if _balance != null else "BOARD_REVEAL"
	_approve_pve.text = "BOARD_APPROVED_PVE" if _pve_approved else "BOARD_APPROVE_PVE"
	_approve_arena.text = "BOARD_APPROVED_ARENA" if _arena_approved else "BOARD_APPROVE_ARENA"
	_fund.text = "BOARD_FUNDED" if _funded else "BOARD_FUND"
	_connect.disabled = busy
	_reveal.disabled = busy or _balance != null
	_faucet.disabled = busy or not _connected
	_approve_pve.disabled = busy or not _connected or _pve_approved
	_approve_arena.disabled = busy or not _connected or _arena_approved
	_fund.disabled = busy or not _connected or _funded


static func _format_chip(microchip: String) -> String:
	# Splitting the decimal string preserves all uint64 digits across JS and Godot.
	var padded := microchip.pad_zeros(7)
	var whole := padded.left(-6)
	var fraction := padded.right(6)
	while fraction.ends_with("0"):
		fraction = fraction.left(-1)
	return whole if fraction.is_empty() else whole + "." + fraction
