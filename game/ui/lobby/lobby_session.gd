class_name LobbySession
extends RefCounted
## Reduces ordered bridge packets into the current lobby and desk state.

signal desk_changed(match_info: Dictionary, desk_token: int)
signal desk_cleared
signal queue_sync_needed(desk_token: int)

const UINT256_MAX := "115792089237316195423570985008687907853269984665640564039457584007913129639935"

enum Page { MODES, ENTITY, RANKED, PRIVATE, INVITE, LINE, DUEL, RESULT }

var page := Page.MODES
var wallet: Dictionary = {}
var queue: Dictionary = {}
var active_match: Dictionary = {}
var accepted_stake: Variant
var payout: Variant
var won := false
var wallet_request: Dictionary = {}
var needs_funds := false
var recovery_error := ""
var _recovery_command := ""
var pve_progress_pending := false
var tx_hash := ""
var pending := ""
var error := ""
var invite_id := ""

var _desk_token := 0
var _wallet_token := 0
var _restore_verdict := false
var _closed_queues: Dictionary = {}
var _unconfirmed_queue_id := ""
var _pending_scope: Dictionary = {}
var _copy_scope: Dictionary = {}


func open_lobby(invite_game_id: String) -> void:
	var invalid := not invite_game_id.is_empty() and not valid_game_id(invite_game_id)
	invite_id = "" if invalid else invite_game_id
	_clear_desk()
	if invalid:
		error = "ERR_INPUT"


func current_desk_token() -> int:
	return _desk_token


func current_wallet_token() -> int:
	return _wallet_token


func desk_token_for(mode: String, game_id: String) -> int:
	if active_match.get("mode") == mode and active_match.get("gameId") == game_id:
		return _desk_token
	return -1


func receive_message(message: Dictionary, wallet_token: int, desk_token: int) -> bool:
	if wallet_token != -1 and wallet_token != _wallet_token:
		return false
	if desk_token != -1 and desk_token != _desk_token:
		return false
	match message.type:
		"wallet":
			if not _receive_wallet(message):
				return false
		"session":
			var required: bool = wallet.get("connected", false) and not message.funded
			if needs_funds == required:
				return false
			needs_funds = required
		"deskReset":
			var follows_entry := pending in ["startPve", "resume"] and _scope_current(_pending_scope)
			_clear_desk()
			if follows_entry:
				_pending_scope.desk = _desk_token
		"invite":
			if not active_match.is_empty() or not queue.is_empty():
				return false
			invite_id = message.gameId
			page = Page.INVITE
			error = ""
		"queue":
			if not _receive_queue(message):
				return false
		"match":
			_receive_match(message)
			return true
		"state":
			if not _matches_desk(message):
				return false
			var was_pending := pve_progress_pending
			pve_progress_pending = message.mode == "pve" and int(message.view.status) == 1 \
				and (int(message.view.get("pending", 0)) != 0 or int(message.view.get("activeSide", 0)) != 0)
			if _restore_verdict and int(message.view.status) == 2:
				return show_result(_desk_token, int(message.view.winner) == int(active_match.seat))
			elif int(message.view.status) == 3:
				open_lobby("")
				return true
			return was_pending != pve_progress_pending
		"stake":
			if message.mode != "pve" or not _matches_desk(message):
				return false
			accepted_stake = message.amount
		"payout":
			if not _matches_desk(message):
				return false
			payout = message.amount
		"inviteCopied":
			if _copy_scope.get("gameId") != message.gameId:
				return false
			if _scope_current(_copy_scope) and queue.get("status") == "waiting":
				error = "LOBBY_COPIED"
			_copy_scope.clear()
		"walletRequest":
			if wallet_request.get("id") != message.id:
				tx_hash = ""
			wallet_request = message.duplicate()
			if pending == "resume":
				_pending_scope.wallet_request_seen = true
		"idle", "error":
			if not _receive_completion(message):
				return false
		_:
			return false
	return true


func _receive_wallet(message: Dictionary) -> bool:
	var previous_address: Variant = wallet.get("address")
	var changed_owner: bool = previous_address != message.address
	var funding_required: bool = message.connected and not message.sessionFunded
	var changed_controls: bool = (
		wallet.get("operator") != message.operator
		or wallet.get("sessionFunded") != message.sessionFunded
		or needs_funds != funding_required
	)
	wallet = message.duplicate(true)
	if changed_owner:
		_wallet_token += 1
		_closed_queues.clear()
		if previous_address != null:
			wallet_request.clear()
			tx_hash = ""
		if previous_address != null or not active_match.is_empty() or not queue.is_empty():
			_clear_desk()
		elif pending in ["connectWallet", "resume"] and _pending_scope.wallet == _wallet_token - 1:
			_pending_scope.wallet = _wallet_token
	needs_funds = funding_required
	if message.sessionFunded and recovery_error == "ERR_FUNDS":
		recovery_error = ""
		return true
	return changed_owner or changed_controls


func _receive_match(message: Dictionary) -> void:
	var new_desk := not _matches_desk(message)
	if new_desk:
		var owns_match: bool = (pending == "resume" or (pending == "startPve" and message.mode == "pve")) \
			and _scope_current(_pending_scope)
		_clear_desk()
		if owns_match:
			_pending_scope.desk = _desk_token
		page = Page.DUEL
		invite_id = ""
	_restore_verdict = (new_desk and message.terminal) or _restore_verdict
	if message.terminal and not message.sessionReady and page != Page.RESULT:
		_restore_verdict = true
	active_match = message.duplicate()
	desk_changed.emit(active_match.duplicate(), _desk_token)


func _matches_desk(message: Dictionary) -> bool:
	return desk_token_for(message.mode, message.gameId) != -1


func _clear_desk() -> void:
	_desk_token += 1
	active_match.clear()
	queue.clear()
	_unconfirmed_queue_id = ""
	accepted_stake = null
	payout = null
	won = false
	_restore_verdict = false
	error = ""
	recovery_error = ""
	_recovery_command = ""
	pve_progress_pending = false
	page = Page.INVITE if not invite_id.is_empty() else Page.MODES
	desk_cleared.emit()


func _receive_queue(message: Dictionary) -> bool:
	if _closed_queues.has(message.gameId) or active_match.get("mode") == "pvp":
		return false
	if message.gameId == _unconfirmed_queue_id and message.status == "waiting":
		return false
	if not queue.is_empty() and queue.gameId != message.gameId:
		return false
	var same_queue: bool = queue.get("gameId") == message.gameId
	if message.status in ["cancelled", "refunded"]:
		if not same_queue and message.status == "cancelled" and message.gameId != _unconfirmed_queue_id:
			return false
		_closed_queues[message.gameId] = true
		_clear_desk()
		if message.status == "refunded":
			invite_id = ""
			page = Page.MODES
			error = "LOBBY_REFUNDED"
		else:
			page = Page.PRIVATE if message.private else Page.RANKED
		return true
	if not same_queue:
		_clear_desk()
	elif queue.status != "waiting" and message.status == "waiting":
		return false
	queue = message.duplicate()
	page = Page.LINE
	return true


func _receive_completion(message: Dictionary) -> bool:
	var failed: bool = message.type == "error"
	if failed and message.requestId != null:
		return false
	var command: String = message.command
	if not failed and command == "observe" and _recovery_command == "observe" and not recovery_error.is_empty():
		recovery_error = ""
		_recovery_command = ""
		return true
	if failed and command == "copyInvite":
		if _copy_scope.is_empty():
			return false
		if _scope_current(_copy_scope) and queue.get("status") == "waiting":
			error = message.message
		_copy_scope.clear()
		return true
	if failed and command in ["invite", "boot", "recover", "observe", "settle"]:
		if command == "invite":
			error = message.message
		else:
			# An observer can finish unwinding after the bridge invalidates its wallet.
			if message.message == "ERR_WALLET_CHANGED" or (command != "boot" and not wallet.get("connected", false)):
				return false
			recovery_error = message.message
			_recovery_command = command
			needs_funds = needs_funds or message.needsFunds
			if command == "recover" and pending == "resume":
				_pending_scope.recovery_failed = true
		return true
	if pending.is_empty() or command != pending:
		return false
	var scope := _pending_scope
	pending = ""
	_pending_scope = {}
	if failed:
		var wallet_command := command in ["connectWallet", "approveOperator", "fund", "recoverWalletRequest"]
		var current: bool = scope.wallet == _wallet_token and (wallet_command or _scope_current(scope))
		if current and (command != "cancelQueue" or queue.get("status") == "waiting"):
			if page == Page.DUEL and command in ["startPve", "resume"]:
				recovery_error = message.message
				_recovery_command = command
			else:
				error = message.message
			needs_funds = needs_funds or message.needsFunds
		return true
	if command == "recoverWalletRequest" and scope.wallet == _wallet_token and wallet_request.get("id") == scope.request_id:
		wallet_request.clear()
		recovery_error = ""
		tx_hash = ""
	if command == "resume" and scope.wallet == _wallet_token and not scope.get("recovery_failed", false):
		if not pve_progress_pending:
			recovery_error = ""
		if not scope.get("wallet_request_seen", false):
			wallet_request.clear()
			tx_hash = ""
	if command == "cancelQueue" and _scope_current(scope) and queue.status == "waiting":
		var game_id: String = queue.gameId
		_clear_desk()
		_unconfirmed_queue_id = game_id
		queue_sync_needed.emit(_desk_token)
	return true


func _scope_current(scope: Dictionary) -> bool:
	return scope.get("wallet") == _wallet_token and scope.get("desk") == _desk_token


func show_result(token: int, victory: bool) -> bool:
	if token != _desk_token or active_match.is_empty() or page == Page.RESULT:
		return false
	_restore_verdict = false
	won = victory
	page = Page.RESULT
	error = ""
	return true


func begin_request(command: String, arguments: Array) -> void:
	pending = command
	_pending_scope = {"desk": _desk_token, "wallet": _wallet_token}
	if command == "recoverWalletRequest":
		_pending_scope.request_id = arguments[0]
	error = ""


func copy_pending() -> bool:
	return not _copy_scope.is_empty()


func begin_copy() -> void:
	_copy_scope = {"desk": _desk_token, "wallet": _wallet_token, "gameId": queue.gameId}


static func decimal_digits(value: String) -> bool:
	return value.is_valid_int() and value[0] >= "0" and value[0] <= "9"


static func valid_game_id(game_id: String) -> bool:
	if game_id.length() > UINT256_MAX.length() or not decimal_digits(game_id):
		return false
	var digits := game_id.lstrip("0")
	return not digits.is_empty() and (digits.length() < UINT256_MAX.length() or (
		digits.length() == UINT256_MAX.length() and digits <= UINT256_MAX
	))
