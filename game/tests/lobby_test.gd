extends "res://tests/test_case.gd"

const LOBBY := preload("res://ui/lobby/lobby.tscn")
const ALICE := "0x0000000000000000000000000000000000000001"
const BOB := "0x0000000000000000000000000000000000000002"
const ROOM_ID := "18446744073709551616"

var _commands: Array = []


func _mount() -> WagerLobby:
	var lobby: WagerLobby = LOBBY.instantiate()
	(Engine.get_main_loop() as SceneTree).root.add_child(lobby)
	lobby.command_requested.connect(func(command: String, args: Array) -> void:
		_commands.append([command, args])
	)
	lobby.receive_message(_wallet(ALICE))
	return lobby


func _wallet(address: String, balance: Variant = null, funded := true) -> Dictionary:
	return {
		"type": "wallet", "address": address, "connected": true,
		"operator": {"pve": true, "arena": true}, "chipBalance": balance, "sessionFunded": funded,
	}


func _match(game_id: String, mode: String, ready := true, terminal := false) -> Dictionary:
	return {
		"type": "match", "mode": mode, "gameId": game_id, "seat": 0,
		"opponent": BOB if mode == "pvp" else null, "tier": 1 if mode == "pvp" else null,
		"sessionReady": ready, "terminal": terminal,
	}


func _queue(game_id: String, status: String) -> Dictionary:
	return {"type": "queue", "gameId": game_id, "tier": 1, "private": true, "status": status}


func _error(command: String, key: String, funds := false, request_id: Variant = null) -> Dictionary:
	return {"type": "error", "command": command, "message": key, "needsFunds": funds, "requestId": request_id}


func _idle(lobby: WagerLobby, command: String) -> void:
	lobby.receive_message({"type": "idle", "command": command})


func _payout(game_id: String, mode: String, amount: Variant, won := true) -> Dictionary:
	return {"type": "payout", "mode": mode, "gameId": game_id, "amount": amount, "won": won}


func test_unchanged_entry_completes_on_its_own_idle() -> void:
	var lobby := _mount()
	lobby.open_lobby(ROOM_ID)
	for command in ["startPve", "enterQueue", "createPrivate", "joinPrivate"]:
		lobby._request(command)
		lobby._request(command)
		lobby.receive_message(_wallet(ALICE))
		lobby.receive_message({"type": "session", "funded": true, "hasGame": true})
		lobby.receive_message({"type": "waiting", "command": "settle", "stage": "deck"})
		_idle(lobby, "observe")
		check_equal(lobby._session.pending, command, "progress and observer completion leave the command locked")
		_idle(lobby, command)
		check_equal(lobby._session.pending, "", "unchanged view releases the entry button")
	check_equal(_commands, [
		["startPve", ["0"]], ["enterQueue", [0]], ["createPrivate", [0]], ["joinPrivate", [ROOM_ID]],
	], "decimal IDs and stake, tier indexes, and one submission per gesture")
	lobby.free()


func test_ready_and_terminal_updates_keep_desk_identity() -> void:
	var lobby := _mount()
	lobby.receive_message(_match("7", "pvp", false))
	var token := lobby.desk_token_for("pvp", "7")
	lobby.receive_message(_match("7", "pvp"))
	check_equal(lobby.current_desk_token(), token, "readiness update keeps the desk token")
	check(lobby._session.active_match.sessionReady, "same game can become ready")
	lobby.receive_message(_match("7", "pvp", true, true))
	check_equal(lobby._session.page, WagerLobby.Page.DUEL, "live verdict waits for the director")
	lobby.show_result(token, true)
	check_equal(lobby._session.page, WagerLobby.Page.RESULT, "current director can show live verdict")
	lobby.receive_message({"type": "deskReset"})
	lobby.receive_message(_match("8", "pvp", false, true))
	lobby.receive_message({
		"type": "state", "mode": "pvp", "gameId": "8", "view": {"status": 2, "winner": 1},
		"events": [], "knowledge": [], "spent": [],
	})
	check_equal(lobby._session.page, WagerLobby.Page.RESULT, "terminal snapshot restores a result")
	check(not lobby._session.won, "terminal snapshot uses the restored seat")
	lobby.free()


func test_switch_discards_old_amounts_callbacks_and_command_errors() -> void:
	var lobby := _mount()
	lobby.receive_message(_match("7", "pve", true, true))
	var old_desk := lobby.current_desk_token()
	var old_wallet := lobby.current_wallet_token()
	lobby.show_result(old_desk, true)
	lobby._request("revealBalance")
	lobby.receive_message({"type": "deskReset"})
	lobby.receive_message(_match("7", "pvp"))
	lobby.receive_message(_payout("7", "pve", "12"))
	lobby.receive_message(_payout("8", "pvp", "12"))
	lobby.show_result(old_desk, true)
	check_equal(lobby._session.payout, null, "amounts require both mode and game ID")
	check_equal(lobby._session.page, WagerLobby.Page.DUEL, "old animation cannot open a new result")
	var disconnected := _wallet(ALICE, null, false)
	disconnected.address = null
	disconnected.connected = false
	lobby.receive_message(disconnected)
	lobby.receive_message(_error("observe", "ERR_FUNDS", true))
	check_equal(lobby._session.recovery_error, "", "observer errors cannot attach to a disconnected wallet")
	lobby.receive_message(_wallet(BOB))
	lobby.receive_message(_match("7", "pve"))
	lobby.receive_message(_payout("7", "pve", "12"), old_wallet)
	lobby.receive_message(_error("revealBalance", "ERR_FUNDS", true))
	check_equal(lobby._session.payout, null, "deferred packet cannot cross wallets with the same game ID")
	check_equal(lobby._session.error, "", "old command error cannot replace the new view")
	check(not lobby._session.needs_funds, "old error cannot request funds from the new wallet")
	check_equal(lobby._session.pending, "", "old completion still retires its outstanding command")
	lobby.free()


func test_expiry_seals_stake_and_payout_and_reveal_can_retry() -> void:
	var lobby := _mount()
	lobby.receive_message(_match("7", "pve"))
	check_equal(lobby._stake_receipt.text, lobby.tr("LOBBY_STAKE_SEALED"), "unrevealed stake stays sealed")
	var stake := {"type": "stake", "mode": "pve", "gameId": "7", "amount": "0"}
	lobby.receive_message(stake)
	check(lobby._stake_receipt.visible, "actual zero stake is displayed")
	lobby.receive_message(_match("7", "pve", true, true))
	lobby.show_result(lobby.current_desk_token(), true)
	lobby.receive_message(_payout("7", "pve", "18446744073709551615"))
	check(lobby._chips_delivered, "auto-decrypted positive payout triggers delivery")
	check_equal(WagerLobby._format_chip(lobby._session.payout), "18446744073709.551615", "full uint64 amount")
	lobby.receive_message(_wallet(ALICE, "999"))
	lobby.receive_message(_wallet(ALICE))
	stake.amount = null
	lobby.receive_message(stake)
	lobby.receive_message(_payout("7", "pve", null))
	check_equal(lobby._session.accepted_stake, null, "null stake removes the decrypted receipt")
	check_equal(lobby._session.payout, null, "null payout seals the result")
	var reveal: Button = lobby._console._keys.get_child(-1)
	check_equal(reveal.text, lobby.tr("LOBBY_REVEAL"), "expiry restores the Reveal button")
	reveal.pressed.emit()
	lobby.receive_message(_wallet(ALICE, "42"))
	lobby.receive_message(_payout("7", "pve", null))
	check_equal(lobby._session.pending, "revealBalance", "wallet and payout packets do not complete a reveal")
	lobby.receive_message(_error("revealBalance", "ERR_CHAIN"))
	reveal = lobby._console._keys.get_child(-1)
	check(not reveal.disabled, "a failed reveal can retry")
	reveal.pressed.emit()
	lobby.receive_message(_payout("7", "pve", "10"))
	_idle(lobby, "revealBalance")
	check_equal(lobby._session.payout, "10", "retry displays payout from the game packet alone")
	check(lobby._chips_delivered, "expiry does not reset first delivery")
	lobby.free()


func test_cancel_without_lifecycle_hides_old_target_and_only_resumes() -> void:
	var lobby := _mount()
	lobby.receive_message(_queue(ROOM_ID, "waiting"))
	lobby._request("cancelQueue", [ROOM_ID])
	_idle(lobby, "observe")
	check_equal(lobby._session.pending, "cancelQueue", "observer cannot release cancel")
	_idle(lobby, "cancelQueue")
	lobby.receive_message(_queue(ROOM_ID, "waiting"))
	check(lobby._session.queue.is_empty(), "superseded waiting queue cannot be cancelled again")
	check_equal(lobby._session.error, "", "idle does not imply refund")
	await (Engine.get_main_loop() as SceneTree).process_frame
	check_equal(_commands, [["cancelQueue", [ROOM_ID]], ["resume", ["pvp"]]], "cancel only triggers a read-only sync")
	lobby.free()


func test_cancel_racing_pairing_preserves_latest_lifecycle() -> void:
	var lobby := _mount()
	lobby.receive_message(_queue(ROOM_ID, "waiting"))
	lobby._request("cancelQueue", [ROOM_ID])
	lobby.receive_message(_queue(ROOM_ID, "verifying"))
	check(lobby._console._keys.get_child(-1).disabled, "verifying locks cancellation")
	lobby.receive_message(_queue(ROOM_ID, "playable"))
	lobby.receive_message(_match(ROOM_ID, "pvp"))
	_idle(lobby, "cancelQueue")
	lobby.receive_message(_queue("5", "refunded"))
	check_equal(lobby._session.page, WagerLobby.Page.DUEL, "cancel completion and old refunds preserve the match")
	check_equal(lobby._session.active_match.gameId, ROOM_ID, "keeps original decimal identity")
	check_equal(_commands.size(), 1, "published match needs no sync")
	lobby.free()


func test_refund_retires_queue_without_verdict_and_ignores_late_cancel() -> void:
	var lobby := _mount()
	lobby.receive_message(_queue(ROOM_ID, "waiting"))
	lobby._request("cancelQueue", [ROOM_ID])
	lobby.receive_message(_queue(ROOM_ID, "verifying"))
	lobby.receive_message(_queue(ROOM_ID, "refunded"))
	check_equal(lobby._session.page, WagerLobby.Page.MODES, "refund returns to mode select")
	check_equal(lobby._session.error, "LOBBY_REFUNDED", "refund gets its own status")
	check_equal(lobby._session.payout, null, "refund is not a payout")
	lobby.receive_message(_queue("33", "waiting"))
	lobby.receive_message(_queue(ROOM_ID, "cancelled"))
	lobby.receive_message(_queue(ROOM_ID, "refunded"))
	lobby.receive_message(_error("cancelQueue", "ERR_CHAIN"))
	check_equal(lobby._session.queue.gameId, "33", "old lifecycle and completion cannot replace the new queue")
	check_equal(lobby._session.error, "", "discard old cancellation error")
	lobby.free()


func test_cancelled_private_queue_and_late_clipboard_error() -> void:
	var lobby := _mount()
	lobby.receive_message(_queue(ROOM_ID, "waiting"))
	lobby._copy_invite()
	lobby._request("cancelQueue", [ROOM_ID])
	lobby.receive_message(_queue(ROOM_ID, "cancelled"))
	_idle(lobby, "cancelQueue")
	check_equal(lobby._session.page, WagerLobby.Page.PRIVATE, "confirmed cancellation returns to private setup")
	check_equal(_commands, [["copyInvite", [ROOM_ID]], ["cancelQueue", [ROOM_ID]]], "no extra resume after confirmed cancellation")
	lobby.receive_message(_queue("33", "waiting"))
	lobby.receive_message(_error("copyInvite", "ERR_CHAIN"))
	check_equal(lobby._session.error, "", "old clipboard error does not replace the current readout")
	check(not lobby._console._keys.get_child(0).disabled, "old clipboard completion unlocks Copy on the new queue")
	lobby.free()


func test_invite_validation_and_pending_inputs() -> void:
	var lobby := _mount()
	lobby.receive_message(_error("invite", "ERR_INPUT"))
	check_equal(lobby._session.error, "ERR_INPUT", "malformed startup link is visible")
	lobby.receive_message({"type": "invite", "gameId": ROOM_ID})
	lobby.receive_message(_wallet(BOB))
	check_equal(lobby._session.invite_id, ROOM_ID, "valid startup invite survives wallet initialization")
	lobby._request("joinPrivate")
	check(not lobby._console._input.editable, "join locks the submitted ID")
	_idle(lobby, "joinPrivate")
	lobby._console.set_input("0".repeat(78) + "1")
	check(lobby._console._action.disabled, "reject raw invite IDs above the bridge width")
	lobby._select(WagerLobby.Page.ENTITY)
	lobby._console.set_input("1000.000001")
	check(lobby._console._action.disabled, "overlong amount stays invalid instead of truncating")
	lobby._console.set_input("0.000001")
	lobby._request("startPve")
	check_equal(_commands.back(), ["startPve", ["1"]], "one micro-CHIP uses a decimal string")
	check(not lobby._console._input.editable and lobby._console._step_keys[0].disabled, "pending PvE stake is frozen")
	_idle(lobby, "startPve")
	lobby._select(WagerLobby.Page.RANKED)
	lobby._choose_tier(2)
	lobby._request("enterQueue")
	check(lobby._console._tiers[3].disabled, "pending tier is frozen")
	check_equal(_commands.back(), ["enterQueue", [2]], "submit the selected tier index")
	lobby.free()


func test_wallet_recovery_progress_and_errors_have_independent_lifetimes() -> void:
	var lobby := _mount()
	lobby.receive_message(_queue(ROOM_ID, "verifying"))
	lobby.receive_message(_error("observe", "ERR_FUNDS", true))
	check(lobby._session.needs_funds, "verifying can prompt for burner funding")
	lobby._request("resume")
	lobby.receive_message(_error("resume", "ERR_CHAIN", false, 4))
	check_equal(lobby._session.pending, "resume", "numeric board request IDs are unrelated")
	var request := {
		"type": "walletRequest", "id": "fund-original", "intent": "fund",
		"canIdentify": true, "providerOutstanding": true,
	}
	lobby.receive_message(request)
	lobby.receive_message(_error("recover", "ERR_WALLET_PENDING"))
	_idle(lobby, "resume")
	check_equal(lobby._session.recovery_error, "ERR_WALLET_PENDING", "idle does not override a recovery error")
	check_equal(lobby._console._hash_input, null, "do not identify a live provider request")
	request.providerOutstanding = false
	lobby.receive_message(request)
	var hash_text := "0x" + "a".repeat(64)
	lobby._edit_hash(hash_text)
	lobby._recover_wallet()
	check_equal(_commands.back(), ["recoverWalletRequest", ["fund-original", hash_text]], "recover the recorded wallet request")
	_idle(lobby, "recoverWalletRequest")
	check(lobby._session.wallet_request.is_empty(), "successful recovery clears that specific request")
	lobby.free()
