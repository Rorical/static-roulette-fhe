extends Node
## Async, in-process counterpart of the web bridge for the lobby preview.

signal message_received(message: Dictionary)
signal duel_finished(won: bool)

const PLAYER := "0x0000000000000000000000000000000000000001"
const OPPONENT := "0x0000000000000000000000000000000000000002"
const HOUSE_CAP := 350_500_000
const OPPONENT_BALANCE := 500_000_000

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
var _match: Dictionary = {}
var _stake := 0
var _result: Dictionary = {}
var _authorized := false
var _busy := false


func _ready() -> void:
	message_received.emit(_wallet.duplicate(true))


func dispatch(command: String, arguments: Array) -> void:
	match command:
		"connectWallet", "approveOperator", "fund", "faucet":
			_update_wallet(command, arguments)
		"revealBalance":
			_reveal()
		"startPve", "enterQueue", "createPrivate", "joinPrivate":
			_start(command, arguments[0])
		"cancelQueue":
			_cancel(arguments[0])
		"copyInvite":
			var url := "https://example.invalid/roulette/?game=%s" % arguments[0]
			DisplayServer.clipboard_set(url)
			message_received.emit({"type": "inviteCopied", "gameId": arguments[0], "url": url})
		"play":
			_play(arguments[0])


func _update_wallet(command: String, arguments: Array) -> void:
	await get_tree().create_timer(0.7).timeout
	match command:
		"connectWallet":
			_wallet.connected = true
		"approveOperator":
			_wallet.operator[arguments[0]] = true
		"fund":
			_wallet.sessionFunded = true
		"faucet":
			_balance += 1_000_000_000
			_wallet.chipBalance = null
	message_received.emit(_wallet.duplicate(true))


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
	message_received.emit({"type": "idle"})


func _start(command: String, argument: Variant) -> void:
	if _busy or not _queue.is_empty() or not _match.is_empty():
		return
	_busy = true
	await get_tree().create_timer(0.9).timeout
	_next_game_id += 1
	var game_id := str(_next_game_id)
	if command == "startPve":
		_stake = mini(HOUSE_CAP, int(argument))
		if _stake > _balance:
			_stake = 0
		_begin_match(game_id, "pve", 0, null, null)
		return

	var guest := command == "joinPrivate"
	var private_game := guest or command == "createPrivate"
	var tier := 1 if guest else int(argument)
	_stake = WagerLobby.TIERS[tier] * WagerLobby.MICRO_CHIP
	if guest:
		game_id = str(argument)
		if _claimed_invites.has(game_id):
			_busy = false
			message_received.emit({"type": "error", "message": "LOBBY_INVITE_TAKEN"})
			return
		_claimed_invites[game_id] = true
	_queue = {"type": "queue", "gameId": game_id, "tier": tier, "private": private_game}
	_busy = false
	if not guest:
		_queue_status("waiting")
		await get_tree().create_timer(10.0 if private_game else 4.0).timeout
		if _queue.get("gameId", "") != game_id:
			return
	_queue_status("verifying")
	await get_tree().create_timer(1.8).timeout
	if _stake > _balance or _stake > OPPONENT_BALANCE:
		_queue_status("refunded")
		_queue.clear()
		return
	_queue_status("playable")
	_queue.clear()
	_begin_match(game_id, "pvp", 1 if guest else 0, OPPONENT, tier)


func _queue_status(status: String) -> void:
	_queue.status = status
	message_received.emit(_queue.duplicate())


func _cancel(game_id: String) -> void:
	await get_tree().create_timer(0.6).timeout
	if _queue.get("gameId", "") != game_id or _queue.status != "waiting":
		return
	_queue_status("cancelled")
	_queue.clear()


func _begin_match(game_id: String, mode: String, seat: int, opponent: Variant, tier: Variant) -> void:
	_busy = false
	_balance -= _stake
	_match = {"type": "match", "gameId": game_id, "mode": mode, "seat": seat, "opponent": opponent, "tier": tier}
	message_received.emit(_match.duplicate())
	if _authorized:
		_emit_stake()


func _emit_stake() -> void:
	if _match.mode == "pve":
		message_received.emit({"type": "stake", "gameId": _match.gameId, "amount": str(_stake)})


func _play(won: bool) -> void:
	if _match.is_empty() or _busy or not _result.is_empty():
		return
	_busy = true
	var payout := 2 * _stake if won else 0
	_balance += payout
	await get_tree().create_timer(0.4).timeout
	_result = {"type": "payout", "gameId": _match.gameId, "mode": _match.mode, "won": won, "amount": str(payout)}
	var verdict := _result.duplicate()
	verdict.amount = null
	message_received.emit(verdict)
	duel_finished.emit(won)
	_busy = false


func leave_match() -> void:
	_match.clear()
	_result.clear()
	_busy = false
