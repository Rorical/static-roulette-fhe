class_name WagerLobby
extends Control
## Mount lobby.tscn under Instruments and disable the room's old start control.
## Optionally instance lobby_props.tscn beside Desk and assign it to props.
## Use one poll consumer. Call open_lobby(bridge.inviteGameId()) after mounting,
## then resume. Forward startup invite/error packets and lifecycle packets in
## poll order through receive_message().
## Dispatch command_requested synchronously, spreading arguments in order.
## copyInvite must run in the button gesture. Keep at most one request per
## command name across the room until idle/error or inviteCopied; the wire
## has no request ID for these. Route ordinary completions to their origin,
## and send invite/recover/observe/settle errors and walletRequest here too.
## Forward wallet to the shared panel, including null chipBalance. The panel
## owns faucet and balance and can call revealBalance independently.
## desk_changed publishes match updates before state, including readiness
## and terminal changes. On desk_cleared discard the desk, clock, verification
## link and in-flight animations. For state, clock, roll, knowledge and spent,
## desk_token_for(mode, game_id) returns -1 for a packet outside the active desk.
## Filter private tape updates by round as well. Enable moves only when sessionReady is true,
## terminal is false, and the director's turn rules allow input.
## Capture the desk token before animating a live verdict. Call
## show_result(token, won) after animation; cold terminal state restores itself.
## Apply lifecycle and command completions synchronously. If the router defers
## game or wallet data, capture current_wallet_token() and the matching desk
## token at receipt and pass them back with the deferred data.
## lobby_returned fires after Return clears the desk and opens mode selection.

signal command_requested(command: String, arguments: Array)
signal desk_changed(match_info: Dictionary, desk_token: int)
signal desk_cleared
signal lobby_returned
signal training_requested(destination: TrainingDestination)

enum TrainingDestination { TUTORIAL, GALLERY, PRACTICE }

const TrainingVisit := preload("res://ui/training/training_visit.gd")
const TIERS := [0, 10, 100, 1000]
const PIXEL_FONT := preload("res://fonts/fusion-pixel/fusion-pixel-12px-proportional-zh_hans.otf.woff2")
const MICRO_CHIP := 1_000_000
const Page := LobbySession.Page

@export var props: LobbyProps

var _session := LobbySession.new()
var _chips_delivered := false
var _stake_text := "0"
var _tier := 0
var _bridge_busy := false
var _wait_stage := ""
var _transport_active := false
var _saved_drill := false
var _training_menu := false

@onready var _display: CanvasLayer = $Display
@onready var _console: LobbyConsole = $Display/Console
@onready var _stake_receipt: Label = $Display/StakeReceipt


func _ready() -> void:
	# The console cancels canvas scaling at narrow widths. Rasterize its text
	# at its own size so the pixel glyphs survive that cancellation.
	var lobby_font := PIXEL_FONT.duplicate() as FontFile
	lobby_font.oversampling = 1.0
	var display_theme := Theme.new()
	display_theme.default_font = lobby_font
	for panel: Control in [_console, _stake_receipt]:
		panel.theme = display_theme
		panel.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	visibility_changed.connect(_sync_display)
	_sync_display()
	get_viewport().size_changed.connect(_fit_console)
	_console.minimum_size_changed.connect(_fit_console.call_deferred)
	_session.desk_changed.connect(desk_changed.emit)
	_session.desk_cleared.connect(_on_desk_cleared)
	_session.queue_sync_needed.connect(_sync_after_cancel.call_deferred)
	open_lobby()


# Keep the switchboard above the room's VHS pass, including during signal effects.
func _sync_display() -> void:
	_display.visible = is_visible_in_tree()


func _notification(what: int) -> void:
	if what == NOTIFICATION_TRANSLATION_CHANGED and is_node_ready():
		_render()


func open_lobby(invite_game_id := "") -> void:
	_session.open_lobby(invite_game_id)
	refresh_tutorial()


func refresh_tutorial() -> void:
	_training_menu = false
	_saved_drill = TutorialRoom.has_resume()
	_render()


func has_wallet_request() -> bool:
	return not _session.wallet_request.is_empty()


func desk_blocked() -> bool:
	return _session.page != Page.DUEL or has_wallet_request() \
		or not _session.error.is_empty() or not _session.recovery_error.is_empty()


func set_bridge_status(busy: bool, stage: String, transport_active := false) -> void:
	if _bridge_busy == busy and _wait_stage == stage and _transport_active == transport_active:
		return
	_bridge_busy = busy
	_wait_stage = stage
	_transport_active = transport_active
	_render()


func request_desk_command(command: String, arguments: Array) -> void:
	_request(command, arguments)


func _locked() -> bool:
	return _bridge_busy or not _session.pending.is_empty()


func current_desk_token() -> int:
	return _session.current_desk_token()


func current_wallet_token() -> int:
	return _session.current_wallet_token()


func desk_token_for(mode: String, game_id: String) -> int:
	return _session.desk_token_for(mode, game_id)


func receive_message(message: Dictionary, wallet_token := -1, desk_token := -1) -> void:
	if _session.receive_message(message, wallet_token, desk_token):
		_render()


func show_result(token: int, won: bool) -> void:
	if _session.show_result(token, won):
		_render()


func _on_desk_cleared() -> void:
	_chips_delivered = false
	if props:
		props.reset_chips()
	desk_cleared.emit()


func _sync_after_cancel(token: int) -> void:
	if token == current_desk_token() and not _locked():
		_request("resume", ["pvp"])


func _select(page: Page) -> void:
	_session.page = page
	_session.error = ""
	_render()


func _render() -> void:
	_console.visible = (
		_session.page != Page.DUEL or _session.needs_funds or not _session.wallet_request.is_empty()
		or not _session.recovery_error.is_empty() or not _session.error.is_empty()
		or _wait_stage == "fund" or _desk_read_only()
		or (_session.pve_progress_pending and not _transport_active and not _locked())
	)
	_stake_receipt.visible = not _console.visible and _session.page == Page.DUEL \
		and _session.active_match.get("mode") == "pve"
	_stake_receipt.text = _stake_readout() if _stake_receipt.visible else ""
	if _stake_receipt.visible:
		_fit_console()
	var searching := _session.page == Page.LINE or _session.pending in ["startPve", "enterQueue", "createPrivate", "joinPrivate"]
	if props:
		props.set_line_active(searching)
	if not _console.visible:
		return

	_console.clear_face()
	_console.set_signal(searching)
	match _session.page:
		Page.MODES:
			_render_modes()
		Page.ENTITY, Page.RANKED, Page.PRIVATE:
			_render_stake()
		Page.INVITE:
			_render_invite()
		Page.LINE:
			_render_line()
		Page.DUEL:
			_render_desk_status()
		Page.RESULT:
			_render_result()
	_render_recovery()
	if not _session.error.is_empty():
		_console.status(_session.error)
	elif not _session.recovery_error.is_empty():
		_console.status(_session.recovery_error)
	_console.lock_entries(not _session.pending.is_empty())
	_console.restore_entry_focus()
	_fit_console.call_deferred()


func _render_modes() -> void:
	if _training_menu:
		_console.readout("TRAINING")
		var tutorial_key := "TRAINING_TUTORIAL_RESUME" if _saved_drill else "TRAINING_TUTORIAL"
		_console.key(tutorial_key, training_requested.emit.bind(TrainingDestination.TUTORIAL))
		_console.key("TRAINING_ITEMS", training_requested.emit.bind(TrainingDestination.GALLERY))
		_console.key("TRAINING_PRACTICE", training_requested.emit.bind(TrainingDestination.PRACTICE))
		_console.utility("LOBBY_BACK", _set_training_menu.bind(false), false)
		return
	_console.readout("LOBBY_CHANNEL")
	_console.key("LOBBY_ENTITY", _select.bind(Page.ENTITY))
	_console.key("LOBBY_RANKED", _select.bind(Page.RANKED))
	_console.key("LOBBY_PRIVATE", _select.bind(Page.PRIVATE))
	_console.utility("LOBBY_RESUME", _resume_desk, _locked() or has_wallet_request())
	_console.training_key(_set_training_menu.bind(true), TrainingVisit.lamp_active(_saved_drill))


func _set_training_menu(open: bool) -> void:
	if open:
		TrainingVisit.mark_visited()
	_training_menu = open
	_render()


func _desk_read_only() -> bool:
	return _session.page == Page.DUEL and not _session.active_match.get("sessionReady", false) \
		and not _session.active_match.get("terminal", false)


func _render_desk_status() -> void:
	if _wait_stage == "fund":
		_console.readout("WAIT_FUND")
	elif _desk_read_only():
		_console.readout("LOBBY_RECEIVE_ONLY")
	elif _session.pve_progress_pending:
		_console.readout("LOBBY_ENTITY")
	if not _locked() and not has_wallet_request():
		_console.key("LOBBY_RETURN", _return_to_lobby)


func _render_stake() -> void:
	var title := "LOBBY_ENTITY" if _session.page == Page.ENTITY else "LOBBY_RANKED"
	if _session.page == Page.PRIVATE:
		title = "LOBBY_PRIVATE"
	_console.readout(title, "LOBBY_STAKE")
	if _session.page == Page.ENTITY:
		_console.reels(_stake_text, _edit_stake, _step_stake)
	else:
		for index in TIERS.size():
			_console.tier_key(str(TIERS[index]), index == _tier, _choose_tier.bind(index))
	_console.key("LOBBY_BACK", _select.bind(Page.MODES))
	if _session.page == Page.PRIVATE:
		_console.key("LOBBY_JOIN", _select.bind(Page.INVITE))
	match _session.page:
		Page.ENTITY:
			_action("LOBBY_START", "startPve")
			_update_start_key()
		Page.RANKED:
			_action("LOBBY_DIAL", "enterQueue")
		Page.PRIVATE:
			_action("LOBBY_HOST", "createPrivate")


func _render_invite() -> void:
	_console.readout("LOBBY_PRIVATE", "LOBBY_GAME_ID")
	_console.invite_input(_session.invite_id, _edit_invite)
	_console.key("LOBBY_BACK", _select.bind(Page.PRIVATE))
	_action("LOBBY_JOIN", "joinPrivate")
	_update_start_key()


func _render_line() -> void:
	var ringing: bool = _session.queue.status == "waiting"
	var title := "LOBBY_PRIVATE" if _session.queue.private else "LOBBY_RANKED"
	var signal_status := "LOBBY_RINGING" if ringing else "LOBBY_VERIFYING"
	if _session.queue.status == "playable":
		signal_status = "LOBBY_LOCKED"
	_console.readout(title, signal_status)
	var amount := str(TIERS[int(_session.queue.tier)])
	_console.line_meter(tr("LOBBY_AMOUNT") % amount)
	if _session.queue.private and ringing:
		_console.key("LOBBY_COPY", _copy_invite, true, _session.copy_pending())
	var cancel := _request.bind("cancelQueue", [_session.queue.gameId])
	_console.key("LOBBY_HANG_UP", cancel, false, not ringing or _locked() or has_wallet_request())


func _render_result() -> void:
	var concealed := "LOBBY_DECODING" if _session.pending == "revealBalance" else "LOBBY_SEALED"
	var amount := concealed if _session.payout == null else tr("LOBBY_AMOUNT") % _format_chip(_session.payout)
	_console.readout("WIN" if _session.won else "LOSS", "LOBBY_PAYOUT")
	_console.amount(amount)
	if _session.active_match.mode == "pve":
		_console.amount_receipt(_stake_readout())
	_console.key("LOBBY_RETURN", _return_to_lobby, false, _locked())
	if _session.payout == null or (_session.active_match.mode == "pve" and _session.accepted_stake == null):
		_console.key("LOBBY_REVEAL", _request.bind("revealBalance"), true, _locked() or has_wallet_request())
	if _session.payout == null and props:
		props.reset_chips()
	if _session.won and _session.payout != null and str(_session.payout) != "0" and not _chips_delivered:
		_chips_delivered = true
		if props:
			props.slide_chips()


func _stake_readout() -> String:
	if _session.accepted_stake == null:
		return tr("LOBBY_STAKE_SEALED")
	return tr("LOBBY_ACCEPTED") % _format_chip(_session.accepted_stake)


func _approval_mode() -> String:
	return "pve" if _session.page == Page.ENTITY else "arena"


func _approved() -> bool:
	var operator: Dictionary = _session.wallet.get("operator", {})
	return operator.get(_approval_mode(), false)


func _action(caption: String, command: String) -> void:
	if _locked() or has_wallet_request():
		_console.action("LOBBY_SENDING", Callable(), true)
	elif not _session.wallet.get("connected", false):
		_console.action("LOBBY_CONNECT", _request.bind("connectWallet"))
	elif not _approved():
		_console.action("LOBBY_APPROVE", _request.bind("approveOperator", [_approval_mode()]))
	elif not _session.wallet.get("sessionFunded", false):
		_console.action("LOBBY_FUND", _request.bind("fund"))
	else:
		_console.action(caption, _request.bind(command))


func _request(command: String, arguments: Array = []) -> void:
	if _locked() or (has_wallet_request() and command not in ["resume", "recoverWalletRequest"]):
		return
	if command == "cancelQueue" and (_session.queue.get("gameId") != arguments[0] or _session.queue.status != "waiting"):
		return
	if command == "startPve":
		var stake := _micro_stake(_stake_text)
		if stake < 0:
			return
		arguments = [str(stake)]
	elif command == "joinPrivate":
		if not LobbySession.valid_game_id(_session.invite_id):
			return
		arguments = [_session.invite_id.lstrip("0")]
	elif command in ["enterQueue", "createPrivate"]:
		arguments = [_tier]
	_session.begin_request(command, arguments)
	_render()
	command_requested.emit(command, arguments)


func _resume_desk() -> void:
	if _session.wallet.get("connected", false):
		_request("resume")
	else:
		_request("connectWallet", [true])


func _sync_desk() -> void:
	var mode: String = _session.active_match.get("mode", "")
	_request("resume", [] if mode.is_empty() else [mode])


func _edit_stake(value: String) -> void:
	if not _session.pending.is_empty():
		return
	_stake_text = value
	_update_start_key()


func _step_stake(step: int) -> void:
	if not _session.pending.is_empty():
		return
	var amount := clampi(maxi(0, _micro_stake(_stake_text)) + step * MICRO_CHIP, 0, 1000 * MICRO_CHIP)
	_console.set_input(_format_chip(str(amount)))


func _edit_invite(value: String) -> void:
	if not _session.pending.is_empty():
		return
	_session.invite_id = value
	_console.show_invite_tail(value)
	_update_start_key()


func _update_start_key() -> void:
	if _locked() or has_wallet_request() or not _session.wallet.get("connected", false) or not _approved() or not _session.wallet.get("sessionFunded", false):
		return
	var valid := _micro_stake(_stake_text) >= 0 if _session.page == Page.ENTITY else LobbySession.valid_game_id(_session.invite_id)
	_console.set_action_disabled(not valid)


func _choose_tier(index: int) -> void:
	if not _session.pending.is_empty():
		return
	_tier = index
	_console.select_tier(index)


func _copy_invite() -> void:
	if _session.copy_pending() or _session.queue.get("status") != "waiting" or not _session.queue.private:
		return
	var game_id: String = _session.queue.gameId
	_session.begin_copy()
	_render()
	command_requested.emit("copyInvite", [game_id])


func _render_recovery() -> void:
	var locked := _locked()
	if not _session.wallet_request.is_empty():
		if _session.wallet_request.canIdentify and not _session.wallet_request.providerOutstanding:
			_console.recovery(_session.tx_hash, _edit_hash)
			_console.utility("LOBBY_RECOVER", _recover_wallet, locked or not _valid_hash())
		else:
			_console.amount_receipt("ERR_WALLET_PENDING")
	if _session.needs_funds and _session.wallet.get("connected", false) and _session.page in [Page.MODES, Page.LINE, Page.DUEL, Page.RESULT]:
		_console.utility("LOBBY_FUND", _request.bind("fund"), locked or has_wallet_request())
	if _session.pve_progress_pending or not _session.recovery_error.is_empty() \
		or _session.error == "ERR_WALLET_PENDING" or has_wallet_request() \
		or (_session.page == Page.DUEL and not _session.error.is_empty()):
		_console.utility("LOBBY_SYNC", _sync_desk, locked)


func _edit_hash(value: String) -> void:
	_session.tx_hash = value.strip_edges()
	_console.set_utility_disabled(not _valid_hash() or _locked())


func _valid_hash() -> bool:
	var normalized := _session.tx_hash.to_lower()
	if normalized.length() != 66 or not normalized.begins_with("0x"):
		return false
	for digit in normalized.substr(2):
		if digit not in "0123456789abcdef":
			return false
	return true


func _recover_wallet() -> void:
	if not _session.wallet_request.is_empty() and _valid_hash() and _session.wallet_request.canIdentify and not _session.wallet_request.providerOutstanding:
		_request("recoverWalletRequest", [_session.wallet_request.id, _session.tx_hash])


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
	if parts.size() > 2 or not LobbySession.decimal_digits(parts[0]) or parts[0].length() > 4:
		return -1
	var fraction := parts[1] if parts.size() == 2 else ""
	if fraction.length() > 6 or (not fraction.is_empty() and not LobbySession.decimal_digits(fraction)):
		return -1
	var whole := parts[0].to_int()
	var micro := fraction.rpad(6, "0").to_int()
	if whole > 1000 or (whole == 1000 and micro > 0):
		return -1
	return whole * MICRO_CHIP + micro


static func _format_chip(micro: String) -> String:
	# Decimal strings can hold a full uint64 without rounding or signed overflow.
	var padded := micro.lpad(7, "0")
	var decimal := padded.right(6).rstrip("0")
	var whole := padded.left(padded.length() - 6)
	return whole if decimal.is_empty() else "%s.%s" % [whole, decimal]
