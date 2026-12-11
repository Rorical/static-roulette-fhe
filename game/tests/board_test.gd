extends "res://tests/test_case.gd"

const Terminal := preload("res://ui/board/terminal.gd")
const TerminalScene := preload("res://ui/board/terminal.tscn")
const ADDRESS_A := "0x0000000000000000000000000000000000000001"
const ADDRESS_B := "0x0000000000000000000000000000000000000002"
const TX_HASH := "0x1111111111111111111111111111111111111111111111111111111111111111"

var _commands: Array[Array] = []
var _next_request_id := 100


func test_wallet_switch_invalidates_inflight_board_read() -> void:
	var terminal := _mount_terminal()
	terminal.apply_message(_wallet(ADDRESS_A))
	terminal.reload_leaderboard()
	terminal.apply_message(_wallet(ADDRESS_B))
	check_equal(_commands, [["loadLeaderboard", [0, 5, "pvp"]], ["loadLeaderboard", [0, 5, "pvp"]]],
		"switch immediately requests a fresh page")
	terminal.apply_message(_error("loadLeaderboard", "ERR_WALLET_CHANGED", 101.0))
	terminal.apply_message(_page(101, "pvp", 4))
	check(terminal._board._pvp.disabled, "old failure and success leave the new read pending")
	check_equal(terminal._board._own_rank, 0, "old rank stays cleared")
	terminal.apply_message(_page(102, "pvp", 2))
	check_equal(terminal._board._own_rank, 2, "the new wallet receives its rank")
	check(not terminal._board._pvp.disabled, "current success releases the page controls")
	terminal.free()


func test_page_requires_matching_id_mode_and_offset() -> void:
	var terminal := _mount_terminal()
	terminal.reload_leaderboard()
	terminal.apply_message(_page(101, "pvp", 7))
	terminal._board._next.pressed.emit()
	check_equal(_commands.back(), ["loadLeaderboard", [5, 5, "pvp"]], "next page sends its offset")
	terminal.apply_message(_page(101, "pvp", 1, 5))
	terminal.apply_message(_page(102, "pve", 1, 5))
	terminal.apply_message(_page(102, "pvp", 1))
	check(terminal._board._pvp.disabled, "mismatched pages leave page controls disabled")
	terminal.apply_message(_error("loadLeaderboard", "ERR_CHAIN", 102.0))
	check(terminal._board._failed, "the current error enters Retry")
	terminal.reload_leaderboard()
	terminal.apply_message(_page(102, "pvp", 3, 5))
	check(terminal._board._pvp.disabled, "a late response for the same page cannot complete Retry")
	terminal.apply_message(_page(103, "pvp", 7, 5))
	check_equal(terminal._board._own_rank, 7, "only the retried request completes")
	terminal.free()


func test_pve_shows_pve_wins() -> void:
	var terminal := _mount_terminal()
	terminal._board._pve.pressed.emit()
	check_equal(_commands.back(), ["loadLeaderboard", [0, 5, "pve"]], "PvE uses the PvE ranking")
	terminal.apply_message(_page(101, "pve", 1))
	check_equal(terminal._board._columns.get_child(2).text, "BOARD_PVE_WINS", "PvE win column is labeled")
	var row := terminal._board._table.get_child(0).get_child(0)
	check_equal(row.get_child(2).text, "3", "PvE wins exclude the player's PvP wins")
	terminal.free()


func test_roll_is_scoped_to_the_current_match() -> void:
	var terminal := _mount_terminal()
	terminal.apply_message(_wallet(ADDRESS_A))
	terminal.apply_message(_match("pve", "7"))
	terminal.apply_message(_roll("pve", "7"))
	terminal._board._roll.pressed.emit()
	check(terminal._roll.visible, "real roll opens the verification panel")
	check_equal(terminal._roll._title.text, "BOARD_ROLL_PLAY", "lowercase wire purpose picks the title")
	check_equal(terminal._roll._seed.text, "0", "zero remains a visible decimal seed")
	check_equal(terminal._roll._tx_hash, TX_HASH, "verified log hash is available")
	terminal.apply_message(_match("pve", "7", true))
	check(terminal._roll.visible, "terminal update for the same match preserves its roll")
	terminal.apply_message({"type": "deskReset"})
	terminal.apply_message(_roll("pve", "7"))
	_check_roll_cleared(terminal)
	terminal.apply_message(_match("pve", "7"))
	terminal.apply_message(_roll("pve", "7"))
	terminal._board._roll.pressed.emit()
	terminal.apply_message(_match("pvp", "7"))
	terminal.apply_message(_roll("pve", "7"))
	terminal.apply_message(_roll("pvp", "8"))
	_check_roll_cleared(terminal)
	terminal.apply_message(_roll("pvp", "7"))
	check(not terminal._board._roll.disabled, "matching PvP roll enables verification")
	terminal.apply_message(_wallet(ADDRESS_B))
	_check_roll_cleared(terminal)
	terminal.free()


func test_balance_masks_text_and_tooltip_at_expiry_and_switch() -> void:
	var terminal := _mount_terminal()
	terminal.apply_message(_wallet(ADDRESS_A, "0"))
	check_equal(terminal._wallet._amount.text, "0", "zero is a revealed balance")
	check(terminal._wallet._reveal.disabled, "revealed balance disables Reveal")
	check_equal(terminal._wallet._reveal.text, "BOARD_BALANCE_REVEALED", "disabled key shows the revealed state")
	terminal.apply_message(_wallet(ADDRESS_A, "18446744073709551615"))
	check_equal(terminal._wallet._amount.text, "18446744073709.551615", "uint64 amount stays exact")
	check_equal(terminal._wallet._amount.tooltip_text, terminal._wallet._amount.text, "tooltip is exact")
	terminal.apply_message(_wallet(ADDRESS_A))
	_check_balance_masked(terminal)
	check(not terminal._wallet._reveal.disabled, "expiry re-enables Reveal")
	check_equal(terminal._wallet._reveal.text, "BOARD_REVEAL", "masked balance restores the Reveal label")
	terminal.apply_message(_wallet(ADDRESS_A, "1000000"))
	terminal.apply_message(_wallet(ADDRESS_B))
	_check_balance_masked(terminal)
	terminal.apply_message(_wallet(null))
	check(not terminal._wallet._reveal.visible, "disconnect hides Reveal")
	terminal.free()


func test_wallet_writes_wait_for_their_own_completion() -> void:
	var terminal := _mount_terminal()
	terminal.apply_message(_wallet(ADDRESS_A))
	var wallet := terminal._wallet
	var buttons: Array[Button] = [wallet._faucet, wallet._approve_pve, wallet._approve_arena, wallet._fund]
	var commands: Array[String] = ["faucet", "approveOperator", "approveOperator", "fund"]
	for index in buttons.size():
		var button := buttons[index]
		var command := commands[index]
		button.pressed.emit()
		check_equal(_commands.size(), index + 1, "one write dispatched")
		check_equal(_commands.back()[0], command, "correct command dispatched")
		terminal.apply_message({"type": "waiting", "command": command, "stage": "deck"})
		terminal.apply_message(_wallet(ADDRESS_A))
		if command == "fund":
			terminal.apply_message({"type": "session", "funded": true, "hasGame": false})
			terminal.apply_message({"type": "session", "funded": false, "hasGame": false})
		terminal.apply_message({"type": "idle", "command": "observe"})
		terminal.apply_message(_error("revealBalance", "ERR_CHAIN"))
		check(button.disabled, "snapshots and unrelated replies preserve the write lock")
		button.pressed.emit()
		check_equal(_commands.size(), index + 1, "a second press cannot send another write")
		if command == "fund":
			terminal.apply_message(_error(command, "ERR_FUNDS"))
			terminal.apply_message(_wallet(ADDRESS_A))
			check_equal(wallet._identity.text, "ERR_FUNDS", "own error remains visible after a snapshot")
		else:
			terminal.apply_message({"type": "idle", "command": command})
		check(not button.disabled, "matching completion releases the write lock")

	check_equal(_commands[1][1], ["pve"], "PvE grants the PvE operator")
	check_equal(_commands[2][1], ["arena"], "PvP grants the Arena operator")
	wallet._faucet.pressed.emit()
	terminal.set_wallet_blocked(true)
	terminal.apply_message(_wallet(ADDRESS_B))
	terminal.apply_message(_error("faucet", "ERR_WALLET_CHANGED"))
	check(wallet._faucet.disabled, "host can retain the global lock across a wallet switch")
	terminal.set_wallet_blocked(false)
	check(not wallet._faucet.disabled, "new wallet can write when the host releases the lock")
	check_equal(wallet._identity.tooltip_text, ADDRESS_B, "old write error does not attach to the new wallet")
	terminal.free()


func test_connect_waits_past_first_wallet_snapshot() -> void:
	var terminal := _mount_terminal()
	var wallet := terminal._wallet
	wallet._connect.pressed.emit()
	terminal.apply_message(_wallet(ADDRESS_A))
	check(wallet._faucet.disabled, "initial address is part of the in-flight connect")
	terminal.apply_message(_error("connectWallet", "ERR_WALLET_PENDING"))
	check_equal(wallet._identity.text, "ERR_WALLET_PENDING", "connect error is shown after the address appears")
	terminal.free()


func _mount_terminal() -> Terminal:
	var terminal := TerminalScene.instantiate() as Terminal
	var tree := Engine.get_main_loop() as SceneTree
	tree.root.add_child(terminal)
	terminal.bind_bridge(_dispatch)
	return terminal


func _dispatch(command: String, args: Array) -> Variant:
	_commands.append([command, args])
	if command == "loadLeaderboard":
		_next_request_id += 1
		return _next_request_id
	return null


func _check_roll_cleared(terminal: Terminal) -> void:
	check(not terminal._roll.visible, "old fairness panel is closed")
	check(terminal._board._roll.disabled and terminal._roll._link.disabled, "old link is disabled")
	check_equal(terminal._roll._tx_hash, "", "old hash is cleared")
	check_equal(terminal._roll._seed.text, "", "old seed is cleared")
	check_equal(terminal._roll._seed.tooltip_text, "", "old seed tooltip is cleared")


func _check_balance_masked(terminal: Terminal) -> void:
	check_equal(terminal._wallet._amount.text, "••••••", "balance is masked")
	check_equal(terminal._wallet._amount.tooltip_text, "", "masked balance has no tooltip")


static func _wallet(address: Variant, balance: Variant = null) -> Dictionary:
	return {
		"type": "wallet", "address": address, "connected": address != null,
		"operator": {"pve": false, "arena": false}, "chipBalance": balance, "sessionFunded": false,
	}


static func _match(mode: String, game_id: String, terminal: bool = false) -> Dictionary:
	return {
		"type": "match", "mode": mode, "gameId": game_id, "seat": 0,
		"opponent": null if mode == "pve" else ADDRESS_B, "tier": null if mode == "pve" else 1,
		"sessionReady": true, "terminal": terminal,
	}


static func _roll(mode: String, game_id: String) -> Dictionary:
	return {"type": "roll", "mode": mode, "gameId": game_id, "seed": "0", "purpose": "play", "txHash": TX_HASH}


static func _error(command: String, message: String, request_id: Variant = null) -> Dictionary:
	return {
		"type": "error", "command": command, "message": message,
		"needsFunds": message == "ERR_FUNDS", "requestId": request_id,
	}


static func _page(request_id: int, mode: String, rank: int, offset: int = 0) -> Dictionary:
	var stats := {
		"address": ADDRESS_B, "games": 25, "wins": 17, "losses": 8,
		"pveWins": 3, "pvpWins": 14, "streak": 1, "bestStreak": 4, "rating": 1220,
	}
	var row := stats.duplicate()
	row.rank = offset + 1
	return JSON.parse_string(JSON.stringify({
		"type": "leaderboard", "requestId": request_id, "mode": mode, "offset": offset,
		"total": 10, "rows": [row], "you": {"rank": rank, "stats": stats},
	}))
