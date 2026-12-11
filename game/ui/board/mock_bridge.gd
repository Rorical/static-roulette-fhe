extends Node
## connect message_received to terminal.apply_message. Send terminal commands to
## request(command, args). configure() selects the fixture before emitting messages.

signal message_received(message: Dictionary)

const ADDRESS := "0x9C4e231BA82311ABCDEF87654321b175A110C3F2"

var _players: Array[Dictionary] = []
var _wallet := {
	"type": "wallet", "address": null, "connected": false,
	"operator": {"pve": false, "arena": false}, "chipBalance": null, "sessionFunded": false,
}
var _chip := 0
var _claimed := false
var _next_request_id := 0


func configure(player_count: int, connected: bool, revealed: bool) -> void:
	_players.clear()
	for index in player_count:
		var wins := 23 + (index * 11) % 65
		var losses := 4 + (index * 17) % 38
		var pve_wins := floori(wins / 3.0)
		_players.append({
			"address": ADDRESS.to_lower() if index == 3 else "0x%08x0000000000000000000000000000%04x" % [
				(0xf219ad35 * (index + 1)) & 0xffffffff, (0xc71d + index * 557) & 0xffff,
			],
			"games": wins + losses, "wins": wins, "losses": losses,
			"pveWins": pve_wins, "pvpWins": wins - pve_wins, "streak": index % 8,
			"bestStreak": 8 + index % 11,
			"rating": 1843 + (index * 19) % 40 if index < 5 else 1172 + (index * 53) % 650,
		})
	_wallet.connected = connected
	_wallet.address = ADDRESS if connected else null
	_chip = 1_248_375_000
	_claimed = false
	_wallet.operator = {"pve": false, "arena": false}
	_wallet.sessionFunded = false
	_wallet.chipBalance = str(_chip) if connected and revealed else null
	_emit_wallet()
	message_received.emit({
		"type": "match", "mode": "pve", "gameId": "1", "seat": 0,
		"opponent": null, "tier": null, "sessionReady": true, "terminal": false,
	})
	message_received.emit({
		"type": "roll", "mode": "pve", "gameId": "1", "purpose": "play", "seed": "18446744073709551221",
		"txHash": "0x" + "1a2b3c4d".repeat(8),
	})


func request(command: String, args: Array) -> Variant:
	if command == "loadLeaderboard":
		_next_request_id += 1
		_load_page.call_deferred(int(args[0]), int(args[1]), str(args[2]), _next_request_id)
		return _next_request_id
	_run_command(command, args)
	return null


func _run_command(command: String, args: Array) -> void:
	message_received.emit({"type": "waiting", "command": command, "stage": "fund" if command == "fund" else "deck"})
	await get_tree().process_frame
	match command:
		"connectWallet":
			_wallet.connected = true
			_wallet.address = ADDRESS
		"faucet":
			if _claimed:
				message_received.emit({
					"type": "error", "command": command, "message": "BOARD_FAUCET_WAIT",
					"needsFunds": false, "requestId": null,
				})
				return
			_claimed = true
			_chip += 1_000_000_000
			if _wallet.chipBalance != null:
				_wallet.chipBalance = str(_chip)
		"approveOperator":
			_wallet.operator[str(args[0])] = true
		"revealBalance":
			_wallet.chipBalance = str(_chip)
		"fund":
			_wallet.sessionFunded = true
	_emit_wallet()
	message_received.emit({"type": "idle", "command": command})


func _emit_wallet() -> void:
	message_received.emit(_wallet.duplicate(true))


func _load_page(offset: int, limit: int, mode: String, request_id: int) -> void:
	var ranked: Array[Dictionary] = _players.duplicate()
	var primary := "pveWins" if mode == "pve" else "rating"
	ranked.sort_custom(func(left: Dictionary, right: Dictionary) -> bool:
		if int(left[primary]) != int(right[primary]):
			return int(left[primary]) > int(right[primary])
		return left.address < right.address
	)
	var rows: Array[Dictionary] = []
	var you: Variant = null
	for index in ranked.size():
		var stats := ranked[index]
		if _wallet.connected and stats.address == ADDRESS.to_lower():
			you = {"rank": index + 1, "stats": stats}
		if index >= offset and index < offset + limit:
			var row := stats.duplicate()
			row.rank = index + 1
			rows.append(row)
	message_received.emit({
		"type": "leaderboard", "requestId": request_id, "mode": mode, "offset": offset, "total": ranked.size(),
		"rows": rows, "you": you,
	})
