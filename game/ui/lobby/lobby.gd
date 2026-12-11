class_name WagerLobby
extends Control
## Mount lobby.tscn in the room's Instruments layer, below the VHS pass.
## Forward bridge Dictionaries to receive_message() and dispatch command_requested
## with arguments in order. Keep desk input disabled until the match starts.
## match_started supplies the original playable match packet and retracts the console.
## Queue status is waiting, verifying, playable, refunded or cancelled. A restored
## private queue can include private: true. Cancel passes the queued game ID.
## Start passes a decimal micro-CHIP string. Approval takes "pve" or "arena"
## and wallet.operator reports both flags. stake {gameId, amount} carries the
## owner's accepted PvE wager in decimal micro-CHIP. Forward idle/errors for reveal.
## Call show_result(won) when the director presents the verdict. Reveal calls
## revealBalance(), which may send the wallet, accepted stake and payout together.
## Route payout packets for the current match only.
## Call open_lobby() for mode select, or pass the decimal game ID from ?game=<id>.
## Copy sends copyInvite(gameId) from the button gesture. Forward inviteCopied.
## lobby_returned fires after the player closes the result.
## Optional room props: instance lobby_props.tscn beside the Desk and assign props.

signal command_requested(command: String, arguments: Array)
signal match_started(match_info: Dictionary)
signal lobby_returned

const TIERS := [0, 10, 100, 1000]
const PIXEL_FONT := preload("res://fonts/fusion-pixel/fusion-pixel-12px-proportional-zh_hans.otf.woff2")
const MICRO_CHIP := 1_000_000
const UINT256_MAX := "115792089237316195423570985008687907853269984665640564039457584007913129639935"

enum Page { MODES, ENTITY, RANKED, PRIVATE, INVITE, LINE, DUEL, RESULT }

@export var props: LobbyProps

var _page := Page.MODES
var _wallet: Dictionary = {}
var _queue: Dictionary = {}
var _private_line := false
var _active_match: Dictionary = {}
var _accepted_stake: Variant
var _payout: Variant
var _won := false
var _chips_delivered := false
var _payout_requested := false
var _pending := ""
var _error := ""
var _stake_text := "0"
var _tier := 0
var _invite_id := ""

@onready var _console: LobbyConsole = $Console
@onready var _stake_receipt: Label = $StakeReceipt


func _ready() -> void:
	# The console cancels canvas scaling at narrow widths. Rasterize its text
	# at its own size so the pixel glyphs survive that cancellation.
	var lobby_font := PIXEL_FONT.duplicate() as FontFile
	lobby_font.oversampling = 1.0
	theme = Theme.new()
	theme.default_font = lobby_font
	texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	get_viewport().size_changed.connect(_fit_console)
	_console.minimum_size_changed.connect(_fit_console.call_deferred)
	open_lobby()


func _notification(what: int) -> void:
	if what == NOTIFICATION_TRANSLATION_CHANGED and is_node_ready():
		_render()


func open_lobby(invite_game_id := "") -> void:
	_active_match.clear()
	_queue.clear()
	_private_line = false
	_accepted_stake = null
	_payout = null
	_payout_requested = false
	_chips_delivered = false
	_pending = ""
	_invite_id = invite_game_id
	if props:
		props.reset_chips()
	_select(Page.INVITE if not _invite_id.is_empty() else Page.MODES)


func receive_message(message: Dictionary) -> void:
	match message.get("type", ""):
		"wallet":
			var old_address: Variant = _wallet.get("address")
			_wallet = message.duplicate(true)
			if old_address != null and old_address != _wallet.get("address"):
				open_lobby()
				return
			if (_pending == "connectWallet" and _wallet.connected
					or _pending == "approveOperator" and _approved()
					or _pending == "fund" and _wallet.sessionFunded):
				_pending = ""
		"queue":
			if _active_match.get("mode") != "pvp" or message.gameId != _active_match.gameId:
				_receive_queue(message)
		"match":
			if not _active_match.is_empty() and _active_match.gameId == message.gameId and _active_match.mode == message.mode:
				return
			_queue.clear()
			_pending = ""
			_accepted_stake = message.get("acceptedStake")
			_payout = null
			_payout_requested = false
			_chips_delivered = false
			_active_match = message.duplicate()
			if props:
				props.reset_chips()
			_select(Page.DUEL)
			match_started.emit(message)
			return
		"stake":
			if _active_match.get("mode") != "pve" or message.gameId != _active_match.gameId:
				return
			if message.amount != null:
				_accepted_stake = message.amount
		"payout":
			if _active_match.is_empty() or not _payout_requested:
				return
			if message.get("gameId", _active_match.gameId) != _active_match.gameId or message.get("mode", _active_match.mode) != _active_match.mode:
				return
			if message.amount != null:
				_payout = message.amount
				if _pending == "revealBalance":
					_pending = ""
		"inviteCopied":
			if _page == Page.LINE and message.gameId == _queue.gameId and _queue.status == "waiting":
				_console.status("LOBBY_COPIED")
			return
		"idle":
			if _pending not in ["connectWallet", "approveOperator", "fund", "revealBalance", "cancelQueue"]:
				return
			_pending = ""
		"error":
			var command: String = message.get("command", _pending)
			if command == "copyInvite" and _page == Page.LINE:
				_console.status(str(message.get("message", "ERR_CHAIN")))
				return
			if _pending.is_empty() or command != _pending:
				return
			if _pending == "revealBalance":
				_payout_requested = false
			_pending = ""
			_error = str(message.get("message", "ERR_CHAIN"))
		_:
			return
	_render()


func _receive_queue(message: Dictionary) -> void:
	_private_line = message.get("private", _private_line)
	match message.status:
		"waiting", "verifying", "matched", "playable":
			_queue = message.duplicate()
			_page = Page.LINE
			if message.status == "waiting" and _pending != "cancelQueue":
				_pending = ""
		"cancelled":
			_page = Page.PRIVATE if _private_line else Page.RANKED
			_queue.clear()
			_pending = ""
		"refunded":
			_page = Page.MODES
			_queue.clear()
			_pending = ""
			_error = "LOBBY_REFUNDED"


func show_result(won: bool) -> void:
	_won = won
	_select(Page.RESULT)


func _select(page: Page) -> void:
	_page = page
	_error = ""
	_render()


func _render() -> void:
	_console.visible = _page != Page.DUEL
	_stake_receipt.visible = _page == Page.DUEL and _accepted_stake != null
	if _stake_receipt.visible:
		_stake_receipt.text = _stake_readout()
		_fit_console()
	var searching := _page == Page.LINE or _pending in ["startPve", "enterQueue", "createPrivate", "joinPrivate"]
	if props:
		props.set_line_active(searching)
	if not _console.visible:
		return

	_console.clear_face()
	_console.set_signal(searching)
	match _page:
		Page.MODES:
			_console.readout("LOBBY_CHANNEL")
			_console.key("LOBBY_ENTITY", _select.bind(Page.ENTITY))
			_console.key("LOBBY_RANKED", _select.bind(Page.RANKED))
			_console.key("LOBBY_PRIVATE", _select.bind(Page.PRIVATE))
		Page.ENTITY, Page.RANKED, Page.PRIVATE:
			_render_stake()
		Page.INVITE:
			_render_invite()
		Page.LINE:
			_render_line()
		Page.RESULT:
			_render_result()
	if not _error.is_empty():
		_console.status(_error)
	_fit_console.call_deferred()


func _render_stake() -> void:
	var title := "LOBBY_ENTITY" if _page == Page.ENTITY else "LOBBY_RANKED"
	if _page == Page.PRIVATE:
		title = "LOBBY_PRIVATE"
	_console.readout(title, "LOBBY_STAKE")
	if _page == Page.ENTITY:
		_console.reels(_stake_text, _edit_stake, _step_stake)
	else:
		for index in TIERS.size():
			_console.tier_key(str(TIERS[index]), index == _tier, _choose_tier.bind(index))
	_console.key("LOBBY_BACK", _select.bind(Page.MODES), false, not _pending.is_empty())
	if _page == Page.PRIVATE:
		_console.key("LOBBY_JOIN", _select.bind(Page.INVITE), false, not _pending.is_empty())
	match _page:
		Page.ENTITY:
			_action("LOBBY_START", "startPve")
			_update_start_key()
		Page.RANKED:
			_action("LOBBY_DIAL", "enterQueue")
		Page.PRIVATE:
			_action("LOBBY_HOST", "createPrivate")


func _render_invite() -> void:
	_console.readout("LOBBY_PRIVATE", "LOBBY_GAME_ID")
	_console.invite_input(_invite_id, _edit_invite)
	_console.key("LOBBY_BACK", _select.bind(Page.PRIVATE), false, not _pending.is_empty())
	_action("LOBBY_JOIN", "joinPrivate")
	_update_start_key()


func _render_line() -> void:
	var ringing: bool = _queue.status == "waiting"
	var title := "LOBBY_PRIVATE" if _private_line else "LOBBY_RANKED"
	var signal_status := "LOBBY_RINGING" if ringing else "LOBBY_VERIFYING"
	if _queue.status == "playable":
		signal_status = "LOBBY_LOCKED"
	_console.readout(title, signal_status)
	var amount := str(TIERS[int(_queue.tier)])
	_console.line_meter(tr("LOBBY_AMOUNT") % amount)
	if _private_line and ringing:
		_console.key("LOBBY_COPY", _copy_invite, true)
	var cancel := _request.bind("cancelQueue", [_queue.gameId])
	_console.key("LOBBY_HANG_UP", cancel, false, not ringing or not _pending.is_empty())


func _render_result() -> void:
	var concealed := "LOBBY_DECODING" if _pending == "revealBalance" else "LOBBY_SEALED"
	var amount := concealed if _payout == null else tr("LOBBY_AMOUNT") % _format_chip(_payout)
	_console.readout("WIN" if _won else "LOSS", "LOBBY_PAYOUT")
	_console.amount(amount)
	if _accepted_stake != null:
		_console.amount_receipt(_stake_readout())
	_console.key("LOBBY_RETURN", _return_to_lobby)
	if _payout == null:
		_console.key("LOBBY_REVEAL", _request.bind("revealBalance"), true, not _pending.is_empty())
	if _won and _payout != null and str(_payout) != "0" and not _chips_delivered:
		_chips_delivered = true
		if props:
			props.slide_chips()


func _stake_readout() -> String:
	return tr("LOBBY_ACCEPTED") % _format_chip(_accepted_stake)


func _approval_mode() -> String:
	return "pve" if _page == Page.ENTITY else "arena"


func _approved() -> bool:
	var operator: Dictionary = _wallet.get("operator", {})
	return operator.get(_approval_mode(), false)


func _action(caption: String, command: String) -> void:
	if not _pending.is_empty():
		_console.action("LOBBY_SENDING", Callable(), true)
	elif not _wallet.get("connected", false):
		_console.action("LOBBY_CONNECT", _request.bind("connectWallet"))
	elif not _approved():
		_console.action("LOBBY_APPROVE", _request.bind("approveOperator", [_approval_mode()]))
	elif not _wallet.get("sessionFunded", false):
		_console.action("LOBBY_FUND", _request.bind("fund"))
	else:
		_console.action(caption, _request.bind(command))


func _request(command: String, arguments: Array = []) -> void:
	if not _pending.is_empty():
		return
	if command == "startPve":
		arguments = [str(_micro_stake(_stake_text))]
	elif command == "joinPrivate":
		arguments = [_invite_id.lstrip("0")]
	elif command in ["enterQueue", "createPrivate"]:
		_private_line = command == "createPrivate"
		arguments = [_tier]
	elif command == "revealBalance":
		_payout_requested = true
	_pending = command
	_error = ""
	_render()
	command_requested.emit(command, arguments)


func _edit_stake(value: String) -> void:
	_stake_text = value
	_update_start_key()


func _step_stake(step: int) -> void:
	var amount := clampi(maxi(0, _micro_stake(_stake_text)) + step * MICRO_CHIP, 0, 1000 * MICRO_CHIP)
	_console.set_input(_format_chip(str(amount)))


func _edit_invite(value: String) -> void:
	_invite_id = value.strip_edges()
	_update_start_key()


func _update_start_key() -> void:
	if not _pending.is_empty() or not _wallet.get("connected", false) or not _approved() or not _wallet.get("sessionFunded", false):
		return
	var valid := _micro_stake(_stake_text) >= 0 if _page == Page.ENTITY else _valid_game_id(_invite_id)
	_console.set_action_disabled(not valid)


func _choose_tier(index: int) -> void:
	_tier = index
	_console.select_tier(index)


func _copy_invite() -> void:
	command_requested.emit("copyInvite", [_queue.gameId])


func _return_to_lobby() -> void:
	open_lobby()
	lobby_returned.emit()


func _fit_console() -> void:
	var viewport_size := get_viewport_rect().size
	var portrait := viewport_size.x < viewport_size.y
	# canvas_items keeps the logical window 1280 units wide at 390 physical pixels.
	var units := viewport_size.x / 390.0 if portrait else 1.0
	var width := 360.0 if portrait else minf(viewport_size.x - 40.0, 594.0)
	_console.scale = Vector2.ONE * units
	_console.size = Vector2(width, _console.get_combined_minimum_size().y)
	_stake_receipt.scale = Vector2.ONE * units
	_stake_receipt.reset_size()
	_stake_receipt.position = Vector2(
		(viewport_size.x - _stake_receipt.size.x * units) * 0.5,
		viewport_size.y - (_stake_receipt.size.y + 27.0) * units
	).round()
	_console.position = Vector2(
		(viewport_size.x - width * units) * 0.5,
		viewport_size.y - (_console.size.y + (27.0 if portrait else 44.0)) * units
	).round()


static func _micro_stake(value: String) -> int:
	var parts := value.split(".")
	if parts.size() > 2 or not _decimal_digits(parts[0]) or parts[0].length() > 4:
		return -1
	var fraction := parts[1] if parts.size() == 2 else ""
	if fraction.length() > 6 or (not fraction.is_empty() and not _decimal_digits(fraction)):
		return -1
	var whole := parts[0].to_int()
	var micro := fraction.rpad(6, "0").to_int()
	if whole > 1000 or (whole == 1000 and micro > 0):
		return -1
	return whole * MICRO_CHIP + micro


static func _decimal_digits(value: String) -> bool:
	return value.is_valid_int() and value[0] >= "0" and value[0] <= "9"


static func _valid_game_id(game_id: String) -> bool:
	if not _decimal_digits(game_id):
		return false
	var digits := game_id.lstrip("0")
	return not digits.is_empty() and (digits.length() < UINT256_MAX.length() or (
		digits.length() == UINT256_MAX.length() and digits <= UINT256_MAX
	))


static func _format_chip(micro: String) -> String:
	# Decimal strings can hold a full uint64 without rounding or signed overflow.
	var padded := micro.lpad(7, "0")
	var decimal := padded.right(6).rstrip("0")
	var whole := padded.left(padded.length() - 6)
	return whole if decimal.is_empty() else "%s.%s" % [whole, decimal]
