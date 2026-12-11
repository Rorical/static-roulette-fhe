extends Node
## Async, in-process counterpart of the web bridge for the lobby preview.

signal message_received(message: Dictionary)

const PLAYER := "0x0000000000000000000000000000000000000001"
const OPPONENT := "0x0000000000000000000000000000000000000002"
const HOUSE_CAP := 350_500_000
const OPPONENT_BALANCE := 500_000_000
const ZERO_HASH := "0x0000000000000000000000000000000000000000000000000000000000000000"

var _wallet := {
	"type": "wallet",
	"address": PLAYER,
	"connected": true,
	"operator": {"pve": false, "arena": false},
	"chipBalance": null,
	"sessionFunded": true,
}
var _balance := 1_000_000_000
var _next_game_id := 100
var _claimed_invites: Dictionary = {}
var _queue: Dictionary = {}
var _queue_guest := false
var _settling := false
var _match: Dictionary = {}
var _view: Dictionary = {}
var _stake := 0
var _result: Dictionary = {}
var _authorized := false
var _busy := false
var _authorization := 0
var invite_id := ""
var _wallet_request: Dictionary = {}


func _ready() -> void:
	if not invite_id.is_empty():
		if LobbySession.valid_game_id(invite_id):
			message_received.emit({"type": "invite", "gameId": invite_id.lstrip("0")})
		else:
			_fail("invite", "ERR_INPUT")
	dispatch("resume", [])


func dispatch(command: String, arguments: Array) -> void:
	if command == "copyInvite":
		if not LobbySession.valid_game_id(arguments[0]):
			_fail(command, "ERR_INPUT")
			return
		var game_id: String = arguments[0].lstrip("0")
		var url := "https://example.invalid/roulette/?game=%s" % game_id
		DisplayServer.clipboard_set(url)
		message_received.emit({"type": "inviteCopied", "gameId": game_id, "url": url})
		return
	if _busy:
		_fail(command, "ERR_BUSY")
		return
	_busy = true
	message_received.emit({"type": "waiting", "command": command, "stage": "fund" if command == "fund" else "deck"})
	if command not in ["resume", "recoverWalletRequest"] and not _wallet_request.is_empty():
		_busy = false
		_fail(command, "ERR_WALLET_PENDING")
		return
	var error := ""
	match command:
		"resume":
			_publish_wallet()
			if not _wallet_request.is_empty():
				_fail("recover", "ERR_WALLET_PENDING")
			elif _wallet.sessionFunded:
				await _settle_queue()
		"connectWallet", "approveOperator", "fund", "faucet":
			await _update_wallet(command, arguments)
		"revealBalance":
			await _reveal()
		"startPve", "enterQueue", "createPrivate", "joinPrivate":
			error = await _start(command, arguments[0])
		"cancelQueue":
			await _cancel(arguments[0])
		"play":
			await _play(arguments[0])
		"recoverWalletRequest":
			await get_tree().create_timer(0.7).timeout
			if _wallet_request.get("id") == arguments[0] and _wallet_request.canIdentify and not _wallet_request.providerOutstanding:
				_wallet_request.clear()
			else:
				error = "ERR_WALLET_PENDING"
	_busy = false
	if error.is_empty():
		message_received.emit({"type": "idle", "command": command})
	else:
		_fail(command, error)


func simulate_wallet_request() -> void:
	_wallet_request = {
		"type": "walletRequest", "id": "preview-request", "intent": "fund",
		"canIdentify": true, "providerOutstanding": false,
	}
	message_received.emit(_wallet_request.duplicate())


func _fail(command: String, message: String, needs_funds := false) -> void:
	if message == "ERR_WALLET_PENDING" and not _wallet_request.is_empty():
		message_received.emit(_wallet_request.duplicate())
	message_received.emit({
		"type": "error", "command": command, "message": message,
		"needsFunds": needs_funds, "requestId": null,
	})


func _publish_wallet() -> void:
	message_received.emit(_wallet.duplicate(true))
	message_received.emit({
		"type": "session", "funded": _wallet.sessionFunded,
		"hasGame": not _queue.is_empty() or not _match.is_empty(),
	})


func _update_wallet(command: String, arguments: Array) -> void:
	await get_tree().create_timer(0.7).timeout
	match command:
		"connectWallet":
			_wallet.connected = true
		"approveOperator":
			_wallet.operator[arguments[0]] = arguments[1] if arguments.size() > 1 else true
		"fund":
			_wallet.sessionFunded = true
		"faucet":
			_balance += 1_000_000_000
			_wallet.chipBalance = null
	_publish_wallet()
	if command == "fund":
		await _settle_queue()


func _reveal() -> void:
	var requested_game: String = _match.get("gameId", "")
	await get_tree().create_timer(2.1).timeout
	_authorized = true
	_wallet.chipBalance = str(_balance)
	message_received.emit(_wallet.duplicate(true))
	if not _match.is_empty() and requested_game == _match.gameId:
		_emit_stake()
		if not _result.is_empty():
			message_received.emit(_result.duplicate())
	_authorization += 1
	_expire_after(_authorization)


func _expire_after(authorization: int) -> void:
	await get_tree().create_timer(28.0).timeout
	if authorization != _authorization:
		return
	_authorized = false
	_wallet.chipBalance = null
	_publish_wallet()
	if _match.get("mode") == "pve":
		_emit_stake()
	if not _result.is_empty():
		_emit_sealed_payout()


func _start(command: String, argument: Variant) -> String:
	await get_tree().create_timer(0.9).timeout
	if not _queue.is_empty() or not _match.is_empty():
		_publish_wallet()
		return ""
	_next_game_id += 1
	var game_id := str(_next_game_id)
	if command == "startPve":
		_stake = mini(HOUSE_CAP, int(argument))
		if _stake > _balance:
			_stake = 0
		message_received.emit({"type": "deskReset"})
		_begin_match(game_id, "pve", 0, null, null, false)
		return ""

	var guest := command == "joinPrivate"
	var private_game := guest or command == "createPrivate"
	var tier := 1 if guest else int(argument)
	if guest:
		game_id = str(argument)
		if _claimed_invites.has(game_id):
			return "ERR_NO_GAME"
		_claimed_invites[game_id] = true
	_stake = WagerLobby.TIERS[tier] * WagerLobby.MICRO_CHIP
	message_received.emit({"type": "deskReset"})
	_queue = {"type": "queue", "gameId": game_id, "tier": tier, "private": private_game}
	_queue_guest = guest
	_advance_queue(game_id)
	return ""


func _advance_queue(game_id: String) -> void:
	if not _queue_guest:
		_queue_status("waiting")
		await get_tree().create_timer(10.0 if _queue.private else 4.0).timeout
		if _queue.get("gameId", "") != game_id:
			return
	_queue_status("verifying")
	if not _wallet.sessionFunded:
		_fail("observe", "ERR_FUNDS", true)
		return
	await _settle_queue()


func _settle_queue() -> void:
	if _settling or _queue.get("status") != "verifying":
		return
	_settling = true
	message_received.emit({"type": "waiting", "command": "settle", "stage": "deck"})
	await get_tree().create_timer(1.8).timeout
	_settling = false
	if _stake > _balance or _stake > OPPONENT_BALANCE:
		_queue_status("refunded")
		_queue.clear()
		_publish_wallet()
		return
	_queue_status("playable")
	var game_id: String = _queue.gameId
	var tier: int = _queue.tier
	var private_game: bool = _queue.private
	_queue.clear()
	_begin_match(game_id, "pvp", 1 if _queue_guest else 0, OPPONENT, tier, private_game)


func _queue_status(status: String) -> void:
	_queue.status = status
	message_received.emit(_queue.duplicate())


func _cancel(game_id: String) -> void:
	await get_tree().create_timer(0.6).timeout
	if _queue.get("gameId", "") != game_id or _queue.status != "waiting":
		return
	_queue_status("cancelled")
	_queue.clear()
	_publish_wallet()


func _begin_match(game_id: String, mode: String, seat: int, opponent: Variant, tier: Variant, private_game: bool) -> void:
	_balance -= _stake
	_match = {"type": "match", "gameId": game_id, "mode": mode, "seat": seat, "opponent": opponent, "tier": tier, "sessionReady": true, "terminal": false}
	_view = {
		"owner": [PLAYER, OPPONENT] if seat == 0 else [OPPONENT, PLAYER],
		"session": [PLAYER, OPPONENT] if seat == 0 else [OPPONENT, PLAYER],
		"status": 1, "winner": 2, "activeSide": seat, "roundNumber": 1,
		"overloaded": false, "amplified": false, "sanity": [1, 1],
		"jammed": [false, false], "items": [[], []], "tapeCount": 1,
		"contaminatedCount": 1, "head": 0, "knownMask": [0, 0],
		"overwriteUsed": 0, "pending": 0, "pendingHandle": ZERO_HASH,
		"pendingToSpeaker": false, "pendingSeed": ZERO_HASH, "pendingItem": 0,
		"pendingDepositsOk": ZERO_HASH, "tier": 0 if tier == null else tier,
		"deadline": 0, "privateGame": private_game,
	}
	message_received.emit(_match.duplicate())
	_emit_state()
	_emit_stake()


func _emit_stake() -> void:
	if _match.mode == "pve":
		message_received.emit({"type": "stake", "mode": "pve", "gameId": _match.gameId, "amount": str(_stake) if _authorized else null})


func _play(to_speaker: bool) -> void:
	if _match.is_empty() or _match.terminal:
		return
	var identity := _match.duplicate()
	await get_tree().create_timer(0.4).timeout
	if _match.get("gameId") != identity.gameId or _match.get("mode") != identity.mode:
		return
	# The preview deals one contaminated tape with one sanity per side.
	var target := 1 - int(_view.activeSide) if to_speaker else int(_view.activeSide)
	_view.sanity[target] -= 1
	_view.tapeCount -= 1
	_view.status = 2
	_view.winner = 1 - target
	var won: bool = _view.winner == identity.seat
	var payout := 2 * _stake if won else 0
	_balance += payout
	_match.terminal = true
	message_received.emit(_match.duplicate())
	_emit_state()
	_result = {"type": "payout", "gameId": identity.gameId, "mode": identity.mode, "won": won, "amount": str(payout)}
	_wallet.chipBalance = null
	_publish_wallet()
	_emit_sealed_payout()
	if _authorized:
		message_received.emit(_result.duplicate())
		_wallet.chipBalance = str(_balance)
		_publish_wallet()


func _emit_state() -> void:
	message_received.emit({
		"type": "state", "gameId": _match.gameId, "mode": _match.mode,
		"view": _view.duplicate(true), "events": [], "spent": [], "knowledge": [],
	})


func _emit_sealed_payout() -> void:
	var verdict := _result.duplicate()
	verdict.amount = null
	message_received.emit(verdict)


func leave_match() -> void:
	_match.clear()
	_view.clear()
	_result.clear()
