extends "res://tests/test_case.gd"

const ROOM := preload("res://room/monitoring_room.tscn")
const GAME_ID := "9007199254740993"
const OWNER := "0x1111111111111111111111111111111111111111"
const GUEST := "0x2222222222222222222222222222222222222222"
const BLOCK_TIME := 1890000000


class ScriptedBridge extends RefCounted:
	var invite := ""
	var commands: Array[Array] = []
	var packets: Array[String] = []
	var request_id := 0

	func dispatch(command: String, arguments: Array) -> Variant:
		commands.append([command, arguments.duplicate()])
		match command:
			"inviteGameId":
				return invite
			"achievementAddress":
				return "0x3333333333333333333333333333333333333333"
			"loadLeaderboard":
				request_id += 1
				return request_id
		return null

	func push(message: Dictionary) -> void:
		packets.append(JSON.stringify(message))

	func poll() -> String:
		return "" if packets.is_empty() else packets.pop_front()

	func complete(command: String) -> void:
		push({"type": "idle", "command": command})

	func fail(command: String, key := "ERR_CHAIN") -> void:
		push({"type": "error", "command": command, "message": key, "needsFunds": false, "requestId": null})

	func occurrence(command: String) -> int:
		return commands.filter(func(entry: Array) -> bool: return entry[0] == command).size()


var _room: Node
var _bridge: ScriptedBridge
var _lobby: WagerLobby
var _director: Node
var _terminal: Node
var _archive: Control


func _mount(invite := "") -> void:
	_bridge = ScriptedBridge.new()
	_bridge.invite = invite
	_room = ROOM.instantiate()
	_room.dispatch = _bridge.dispatch
	_room.poll = _bridge.poll
	Engine.time_scale = 12.0
	var tree := Engine.get_main_loop() as SceneTree
	tree.root.add_child(_room)
	_lobby = _room.get_node("Instruments/WagerLobby")
	_director = _room.get_node("DuelDirector")
	_terminal = _room.get_node("World/Viewport/RoomTerminal")
	_archive = _room.get_node("Instruments/TapeArchive")


func _unmount() -> void:
	_room.free()
	await _frames()
	Engine.time_scale = 1.0


func _frames() -> void:
	var tree := Engine.get_main_loop() as SceneTree
	await tree.process_frame
	await tree.process_frame


func _animate(seconds: float) -> void:
	var tree := Engine.get_main_loop() as SceneTree
	await tree.create_timer(seconds).timeout
	await _frames()


func _wallet(address: Variant = OWNER) -> void:
	_bridge.push({
		"type": "wallet", "address": address, "connected": address != null,
		"operator": {"pve": address != null, "arena": address != null},
		"chipBalance": null, "sessionFunded": address != null,
	})


func _identity(mode: String, seat: int, terminal := false) -> void:
	_bridge.push({
		"type": "match", "mode": mode, "gameId": GAME_ID, "seat": seat, "sessionReady": true,
		"tier": 2 if mode == "pvp" else null, "opponent": GUEST if mode == "pvp" else null, "terminal": terminal,
	})


func _state(
	mode: String, active_side: int, winner := 2, snapshot := true, events := [],
	overloaded := false, view_overrides := {}
) -> void:
	var deadline := BLOCK_TIME + 180 if mode == "pvp" and winner == 2 else 0
	var view := {
		"status": 1 if winner == 2 else 2, "winner": winner, "activeSide": active_side,
		"roundNumber": 1, "deadline": deadline, "overloaded": overloaded, "amplified": false,
		"sanity": [5, 1], "jammed": [false, false], "items": [[], []],
		"tapeCount": 3, "contaminatedCount": 1, "head": 0, "knownMask": [0, 0], "pending": 0,
	}
	view.merge(view_overrides, true)
	if mode == "pvp":
		_bridge.push({
			"type": "clock", "mode": mode, "gameId": GAME_ID, "chainTime": BLOCK_TIME,
			"deadline": deadline if deadline > 0 else null,
		})
	_bridge.push({
		"type": "state", "mode": mode, "gameId": GAME_ID, "chainTime": BLOCK_TIME,
		"view": view, "events": events, "knowledge": [], "spent": [] if snapshot else null,
	})


func test_overloaded_desk_play_targets_accept_the_first_click() -> void:
	for mode: String in ["pve", "pvp"]:
		for to_speaker: bool in [false, true]:
			_mount()
			var seat := 1 if mode == "pvp" else 0
			_wallet(GUEST if seat == 1 else OWNER)
			_bridge.complete("resume")
			await _frames()
			_lobby._request("resume")
			_identity(mode, seat)
			_state(mode, seat, 2, true, [], true)
			_bridge.complete("resume")
			await _animate(4.2)
			check(_director._desk_has_input, "%s overloaded desk accepts input" % mode)

			# The first click is picked before the seat camera follows the new pointer.
			var camera: SeatCamera = _director.camera
			camera.set_process(false)
			var resting := camera._landscape_rest
			resting.basis = Basis(Vector3.UP, 0.008) * resting.basis * Basis(Vector3.RIGHT, -0.02)
			camera.global_transform = resting
			var position := Vector2(310, 374) if to_speaker else Vector2(1020, 441)
			position *= camera.get_viewport().get_visible_rect().size / Vector2(1280, 720)
			var origin := camera.project_ray_origin(position)
			var ray := PhysicsRayQueryParameters3D.create(origin, origin + camera.project_ray_normal(position) * 10.0)
			ray.collide_with_areas = true
			ray.collide_with_bodies = false
			var hit := camera.get_world_3d().direct_space_state.intersect_ray(ray)
			var prop := hit.get("collider") as ClickableProp
			var prop_name := "Speaker" if to_speaker else "PlayerHeadphones"
			check_equal(prop, _director.desk.get_node(prop_name), "%s ray reaches %s" % [mode, prop_name])
			if prop:
				var previous := _bridge.occurrence("play")
				var click := InputEventMouseButton.new()
				click.button_index = MOUSE_BUTTON_LEFT
				click.pressed = true
				prop.input_event.emit(camera, click, hit.position, hit.normal, hit.shape)
				check_equal(_bridge.commands.back(), ["play", [to_speaker]],
					"%s %s dispatches the selected output" % [mode, prop_name])
				check_equal(_bridge.occurrence("play"), previous + 1, "the click dispatches once")
			await _unmount()


func test_pve_stake_replay_result_and_resume_use_the_main_room() -> void:
	_mount()
	_wallet()
	_identity("pve", 0)
	_state("pve", 0)
	_bridge.complete("resume")
	await _frames()
	check_equal(_lobby._session.page, LobbySession.Page.MODES, "boot keeps the switchboard before resume")
	check(_room.has_node("World/Viewport/Desk/FieldManual"), "the real desk has its field manual")
	_lobby._select(LobbySession.Page.ENTITY)
	_lobby._edit_stake("12.125")
	_lobby._request("startPve")
	check_equal(_bridge.commands.back(), ["startPve", ["12125000"]], "PvE dispatches the exact micro-CHIP stake")
	_bridge.push({"type": "deskReset"})
	_identity("pve", 0)
	_state("pve", 0)
	_bridge.complete("startPve")
	await _animate(4.2)
	check(_director._desk_has_input, "confirmed PvE desk accepts a move")
	_director.desk.action_chosen.emit(DuelAction.play_to_speaker())
	check_equal(_bridge.commands.back(), ["play", [true]], "speaker sends the relative bridge action")
	_identity("pve", 0, true)
	_state("pve", 0, 0, false, [{"name": "GameFinished", "data": {"winner": 0}}])
	_bridge.push({"type": "achievementUnlockable", "id": 4, "gameId": GAME_ID, "mode": "pve"})
	_bridge.complete("play")
	await _animate(1.6)
	check_equal(_lobby._session.page, LobbySession.Page.RESULT, "the desk verdict opens the payout console")
	check(_lobby._session.won and _archive._cue, "a qualifying result lights the archive prompt")
	_lobby._request("revealBalance")
	_bridge.push({"type": "stake", "mode": "pve", "gameId": GAME_ID, "amount": "12125000"})
	_bridge.push({"type": "payout", "mode": "pve", "gameId": GAME_ID, "won": true, "amount": "24250000"})
	_bridge.complete("revealBalance")
	await _frames()
	check_equal(_lobby._session.payout, "24250000", "the owner reveal updates the exact gross payout")
	_lobby._return_to_lobby()
	check(not _archive._cue and _archive._can_claim(4), "Return clears the result cue and preserves the claim")
	_bridge.push({"type": "achievementUnlockable", "id": 4, "gameId": GAME_ID, "mode": "pve"})
	_identity("pve", 0, true)
	_state("pve", 0, 0)
	await _frames()
	check_equal(_lobby._session.page, LobbySession.Page.MODES, "return retires background packets for the finished game")
	check(not _archive._cue, "a late eligibility packet cannot relight a retired result")
	_lobby._request("resume")
	_identity("pve", 0, true)
	_state("pve", 0, 0)
	_bridge.complete("resume")
	await _frames()
	check_equal(_lobby._session.page, LobbySession.Page.RESULT, "resume restores a terminal desk")
	await _unmount()


func test_pve_replays_bundled_entity_items_and_play_in_order() -> void:
	_mount()
	_wallet()
	_identity("pve", 0)
	_bridge.complete("resume")
	await _frames()
	_lobby._request("resume")
	_identity("pve", 0)
	_state("pve", 0, 2, true, [], false, {
		"sanity": [5, 5], "pending": 1, "tapeCount": 4,
		"items": [[Item.Type.MONITOR_LOG], [Item.Type.GRAPPLE_HOOK, Item.Type.DEGAUSSER, Item.Type.AMP_KNOB]],
	})
	_bridge.complete("resume")
	await _animate(4.2)

	var steps: Array[Array] = []
	_director._replay_resumed.connect(func() -> void:
		var duel: Duel = _director._chain.duel
		steps.append([duel.sides[0].items.size(), duel.tapes.size(), duel.is_amplified, duel.sides[0].sanity])
	)
	_state("pve", 1, 2, false, [
		{"name": "TapePlayed", "data": {"side": 0, "toSpeaker": true, "contaminated": false, "doubled": false}},
		{"name": "TurnPassed", "data": {"activeSide": 1}},
		{"name": "ItemUsed", "data": {"side": 1, "item": Item.Type.GRAPPLE_HOOK}},
		{"name": "ItemDestroyed", "data": {"side": 0, "item": Item.Type.MONITOR_LOG}},
		{"name": "ItemUsed", "data": {"side": 1, "item": Item.Type.DEGAUSSER}},
		{"name": "TapeEjected", "data": {"position": 1}},
		{"name": "OutcomePending", "data": {"side": 1}},
	], false, {"sanity": [5, 5], "head": 2, "pending": 2, "tapeCount": 4, "items": [[], [Item.Type.AMP_KNOB]]})
	await _frames()
	check(_director._replaying, "the second receipt arrives while the first is still animating")
	_state("pve", 0, 2, false, [
		{"name": "ItemUsed", "data": {"side": 1, "item": Item.Type.AMP_KNOB}},
		{"name": "TapePlayed", "data": {"side": 1, "toSpeaker": true, "contaminated": true, "doubled": true}},
		{"name": "SanityChanged", "data": {"side": 0, "sanity": 3}},
		{"name": "SanityChanged", "data": {"side": 1, "sanity": 4}},
		{"name": "TurnPassed", "data": {"activeSide": 0}},
	], false, {"sanity": [3, 4], "head": 3, "tapeCount": 4})
	_bridge.push({"type": "spent", "mode": "pve", "gameId": GAME_ID, "round": 1, "spent": [false, true, true]})
	await _animate(16.0)
	check_equal(steps, [
		[1, 3, false, 5], [0, 3, false, 5], [0, 2, false, 5], [0, 2, true, 5], [0, 1, false, 3],
	], "the desk finishes player play, grapple, eject, amp and entity play across two receipts")
	check_equal(_director._chain.round_tapes[1].kind, Tape.Kind.CONTAMINATED, "the delayed ejection label lands")
	check(not _director._replaying and _director._desk_has_input, "replay returns control to the player")
	await _unmount()


func test_pve_entry_settlement_error_keeps_sync_on_the_new_desk() -> void:
	_mount()
	_wallet()
	_bridge.complete("resume")
	await _frames()
	_lobby._select(LobbySession.Page.ENTITY)
	_lobby._request("startPve")
	_bridge.push({"type": "deskReset"})
	_identity("pve", 0)
	_state("pve", 1)
	_bridge.push({"type": "waiting", "command": "startPve", "stage": "entity"})
	_bridge.fail("startPve")
	await _frames()
	check_equal(_lobby._session.page, LobbySession.Page.DUEL, "the confirmed desk survives a progression failure")
	check_equal(_lobby._session.recovery_error, "ERR_CHAIN", "the entry failure belongs to the new desk")
	check(_lobby._console.visible and _lobby._console._status.visible, "the switchboard displays the settlement error")
	var sync: Button
	for key: Button in _lobby._console._utilities.get_children():
		if key.text == tr("LOBBY_SYNC"):
			sync = key
	check(sync != null and not sync.disabled, "sync is reachable after the command releases its lock")
	if sync:
		sync.pressed.emit()
	check_equal(_bridge.commands.back(), ["resume", ["pve"]], "sync opens the admitted desk by mode")
	_bridge.complete("resume")
	await _frames()
	check_equal(_lobby._session.recovery_error, "ERR_CHAIN", "an idle without a playable state keeps recovery visible")
	_lobby._sync_desk()
	_bridge.fail("recover")
	_bridge.complete("resume")
	await _frames()
	check_equal(_lobby._session.recovery_error, "ERR_CHAIN", "a failed sync keeps recovery visible")
	_lobby._sync_desk()
	_identity("pve", 0)
	_state("pve", 0)
	_bridge.complete("resume")
	await _animate(4.2)
	check(_director._desk_has_input and not _lobby._console.visible, "a successful sync restores play")
	check_equal(_bridge.occurrence("startPve"), 1, "no recovery path resubmits the entry")
	await _unmount()


func test_pve_entry_failure_does_not_cross_wallet_change() -> void:
	_mount()
	_wallet()
	_bridge.complete("resume")
	await _frames()
	_lobby._select(LobbySession.Page.ENTITY)
	_lobby._request("startPve")
	_bridge.push({"type": "deskReset"})
	_identity("pve", 0)
	_state("pve", 1)
	_wallet(GUEST)
	_bridge.fail("startPve")
	await _frames()
	check_equal(_lobby._session.page, LobbySession.Page.MODES, "the new wallet stays in the lobby")
	check(_lobby._session.error.is_empty() and _lobby._session.recovery_error.is_empty(),
		"the new wallet does not inherit the old entry failure")
	await _unmount()


func test_disconnected_resume_follows_the_first_connected_snapshot() -> void:
	_mount()
	_wallet()
	_bridge.complete("resume")
	await _frames()
	_wallet(null)
	await _frames()
	_terminal._request_wallet("connectWallet", [])
	_wallet()
	_identity("pve", 0)
	_state("pve", 0)
	_bridge.complete("connectWallet")
	await _frames()
	check_equal(_lobby._session.page, LobbySession.Page.MODES, "ordinary CRT connect keeps the lobby")
	_wallet(null)
	await _frames()
	_lobby._resume_desk()
	check_equal(_bridge.commands.back(), ["connectWallet", [true]], "Resume Desk preserves reconnect intent")
	_wallet()
	_identity("pve", 0)
	_state("pve", 0)
	_bridge.complete("connectWallet")
	await _frames()
	check_equal(_lobby._session.page, LobbySession.Page.DUEL, "the first reconnect snapshot opens the saved desk")
	await _unmount()


func test_wallet_change_retires_damage_replay() -> void:
	_mount()
	_wallet()
	_bridge.complete("resume")
	await _frames()
	_lobby._request("resume")
	_identity("pve", 0)
	_state("pve", 0)
	_bridge.complete("resume")
	await _animate(4.2)
	_state("pve", 1, 2, false, [
		{"name": "TapePlayed", "data": {"side": 0, "toSpeaker": false, "contaminated": true}},
		{"name": "SanityChanged", "data": {"side": 0, "sanity": 4}},
		{"name": "Overloaded", "data": {"side": 0}},
	])
	await _animate(0.6)
	check(_director._replaying, "the old desk is still animating the tape")
	_wallet(GUEST)
	await _frames()
	check(not _director._replaying and _director._chain.game_id.is_empty(), "wallet reset cancels in-flight replay")
	await _animate(1.0)
	check(is_zero_approx(_director.hurt_flash.color.a) and not _director.beacon.is_active,
		"old damage and overload cannot reach the new desk")
	await _unmount()


func test_invite_precedence_ranked_tier_and_seat_handoff() -> void:
	_mount(GAME_ID)
	_wallet()
	_identity("pve", 0)
	_state("pve", 0)
	_bridge.complete("resume")
	await _frames()
	check_equal(_lobby._session.page, LobbySession.Page.INVITE, "startup resume preserves the private invite")
	_lobby._request("joinPrivate")
	check_equal(_bridge.commands.back(), ["joinPrivate", [GAME_ID]], "invite IDs survive above JS safe integer")
	_bridge.push({"type": "deskReset"})
	_identity("pvp", 1)
	_state("pvp", 1)
	_bridge.complete("joinPrivate")
	await _animate(4.2)
	check(_director._desk_has_input and _director.turn_clock.has_time_left(), "PvP guest controls seat one and has a clock")
	_state("pve", 0, 0)
	await _frames()
	check(_director._desk_has_input, "a same-ID PvE packet does not enter the Arena desk")
	_lobby._return_to_lobby()
	_lobby._select(LobbySession.Page.RANKED)
	_lobby._choose_tier(2)
	_lobby._request("enterQueue")
	check_equal(_bridge.commands.back(), ["enterQueue", [2]], "ranked queue sends the chosen tier index")
	_bridge.push({"type": "queue", "gameId": GAME_ID, "status": "waiting", "tier": 2, "private": false})
	_bridge.complete("enterQueue")
	await _frames()
	check_equal(_lobby._session.page, LobbySession.Page.LINE, "ranked waiting packet opens the line")
	_lobby._request("cancelQueue", [GAME_ID])
	_bridge.push({"type": "queue", "gameId": GAME_ID, "status": "cancelled", "tier": 2, "private": false})
	_bridge.complete("cancelQueue")
	await _frames()
	check_equal(_lobby._session.page, LobbySession.Page.RANKED, "hang up restores ranked tier selection")
	await _unmount()


func test_private_host_copy_and_hang_up() -> void:
	_mount()
	_wallet()
	_bridge.complete("resume")
	await _frames()
	_lobby._select(LobbySession.Page.PRIVATE)
	_lobby._choose_tier(3)
	_lobby._request("createPrivate")
	check_equal(_bridge.commands.back(), ["createPrivate", [3]], "private host sends the selected tier")
	var queue := {"type": "queue", "gameId": GAME_ID, "status": "waiting", "tier": 3, "private": true}
	_bridge.push(queue)
	await _frames()
	_lobby._copy_invite()
	check_equal(_bridge.commands.back(), ["copyInvite", [GAME_ID]], "copy is synchronous even during the write")
	_bridge.push({"type": "inviteCopied", "gameId": GAME_ID, "url": "https://example.invalid/?game=" + GAME_ID})
	_bridge.complete("createPrivate")
	await _frames()
	check_equal(_lobby._session.error, "LOBBY_COPIED", "clipboard confirmation stays scoped to the line")
	_lobby._request("cancelQueue", [GAME_ID])
	queue.status = "cancelled"
	_bridge.push(queue)
	_bridge.complete("cancelQueue")
	await _frames()
	check_equal(_lobby._session.page, LobbySession.Page.PRIVATE, "hang up returns to private selection")
	await _unmount()


func test_wallet_lock_survives_owner_change_and_leaderboard_reads() -> void:
	_mount()
	_wallet()
	_bridge.complete("resume")
	await _frames()
	_terminal._request_wallet("faucet", [])
	check_equal(_bridge.occurrence("faucet"), 1, "CRT can start a wallet write")
	_wallet(GUEST)
	_bridge.complete("observe")
	await _frames()
	_lobby._request("fund")
	check_equal(_bridge.occurrence("fund"), 0, "account switch and observer idle retain the CRT write lock")
	_terminal.reload_leaderboard()
	check_equal(_terminal._board._request_id, _bridge.request_id, "a board read returns its request ID synchronously during a write")
	_bridge.complete("faucet")
	await _frames()
	_lobby._request("fund")
	check_equal(_bridge.occurrence("fund"), 1, "matching completion releases the lock")
	_bridge.push({
		"type": "walletRequest", "id": "wallet-request", "intent": "fund",
		"canIdentify": true, "providerOutstanding": false,
	})
	_bridge.push({"type": "error", "command": "fund", "message": "ERR_WALLET_PENDING", "needsFunds": false, "requestId": null})
	await _frames()
	_terminal._request_wallet("faucet", [])
	check_equal(_bridge.occurrence("faucet"), 1, "unresolved wallet request blocks another spend")
	_lobby._request("recoverWalletRequest", ["wallet-request", "0x" + "9".repeat(64)])
	check_equal(_bridge.occurrence("recoverWalletRequest"), 1, "recovery remains reachable during the wallet hold")
	_bridge.complete("recoverWalletRequest")
	await _frames()
	check(not _lobby.has_wallet_request(), "matching recovery clears the wallet hold")
	await _unmount()


func test_archive_drains_old_load_and_claim_before_refreshing_new_wallet() -> void:
	_mount()
	_wallet()
	_bridge.complete("resume")
	await _frames()
	check_equal(_bridge.occurrence("loadAchievements"), 1, "owner change waits for the boot archive read")
	_bridge.push({"type": "achievements", "items": []})
	await _frames()
	check_equal(_bridge.occurrence("loadAchievements"), 2, "old load drains before issuing the current one")
	check(not _archive._has_snapshot, "old load does not become the new wallet's snapshot")
	_bridge.push({"type": "achievements", "items": []})
	_bridge.push({"type": "achievementUnlockable", "id": 4, "gameId": GAME_ID, "mode": "pvp"})
	await _frames()
	_archive.inspect(4)
	_archive._activate()
	check_equal(_bridge.commands.back(), ["claimAchievement", [4, GAME_ID, "pvp"]], "game claim preserves mode and decimal ID")
	_wallet(null)
	_wallet(GUEST)
	await _frames()
	check_equal(_bridge.occurrence("loadAchievements"), 2, "wallet switch waits for old claim completion")
	_bridge.push({"type": "achievements", "items": []})
	_bridge.complete("claimAchievement")
	await _frames()
	check_equal(_bridge.occurrence("loadAchievements"), 3, "new wallet reloads after the old claim drains")
	check(not _archive._has_snapshot, "old claim snapshot is discarded")
	_bridge.push({"type": "achievements", "items": []})
	await _frames()
	check(_archive._has_snapshot, "archive accepts the current wallet's snapshot")
	await _unmount()


func test_recovered_claim_refreshes_only_the_owning_wallet() -> void:
	_mount()
	_wallet()
	_bridge.push({"type": "achievements", "items": []})
	_bridge.push({"type": "achievements", "items": []})
	_bridge.complete("resume")
	await _frames()
	var reads := _bridge.occurrence("loadAchievements")
	_bridge.push({"type": "achievementClaimRecovered", "address": GUEST})
	await _frames()
	check_equal(_bridge.occurrence("loadAchievements"), reads, "another wallet's recovery cannot reload this archive")
	_archive.reload_collection()
	_bridge.push({"type": "achievementClaimRecovered", "address": OWNER})
	await _frames()
	check_equal(_bridge.occurrence("loadAchievements"), reads + 1, "recovery queues behind the active archive read")
	_bridge.push({"type": "achievements", "items": []})
	await _frames()
	check_equal(_bridge.occurrence("loadAchievements"), reads + 2, "the queued read refreshes the recovered claim")
	_bridge.push({"type": "achievements", "items": [{"id": 4, "key": "static_storm", "owned": true, "tokenId": "57"}]})
	await _frames()
	check_equal(_archive._items.get(4, {}).get("tokenId"), "57", "the archive shows the recovered token")
	await _unmount()


func _transport(stage: String, age_ms := 0, side := 0, mode := "pve") -> void:
	_bridge.push({
		"type": "progress", "gameId": GAME_ID, "mode": mode, "stage": stage, "side": side,
		"startedAt": int(Time.get_unix_time_from_system() * 1000.0) - age_ms, "expectedMs": 5000,
	})


func test_transport_resumes_mid_wait_and_resets_with_the_desk_and_wallet() -> void:
	_mount()
	_wallet()
	_bridge.complete("resume")
	await _frames()
	_lobby._request("resume")
	_identity("pve", 0)
	_state("pve", 1, 2, true, [], false, {"pending": 2})
	_transport("kms", 2400, 1)
	await _animate(4.2)
	check_equal(_director._transport.stage, "kms", "resume shows the current stage")
	check(_director._transport.elapsed_ms(Time.get_ticks_msec()) >= 2400, "resume preserves elapsed time")
	check(_director.entity._listening, "entity watches the deck while its decision decrypts")
	check(not _director._desk_has_input, "pending settlement cannot be played over")

	_bridge.push({"type": "deskReset"})
	_transport("rx")
	await _frames()
	check(not _director.has_transport(), "deskReset rejects packets before a new match")
	check(not _director.entity._listening, "deskReset releases the entity's gaze")

	_identity("pve", 0)
	_transport("block")
	await _frames()
	check(_director.has_transport(), "the replacement desk can show fresh progress")
	_wallet(GUEST)
	_transport("kms", 0, 1)
	await _frames()
	check(not _director.has_transport(), "wallet switch clears and rejects the former owner's progress")
	await _unmount()


func test_local_tape_starts_without_outcome_and_error_releases_it() -> void:
	_mount()
	_wallet()
	_bridge.complete("resume")
	await _frames()
	_lobby._request("resume")
	_identity("pve", 0)
	_state("pve", 0)
	_bridge.complete("resume")
	await _animate(4.2)
	var rack: TapeRack = _director.desk.get_node("TapeRack")
	var tape := rack._tape_in_deck
	_director._send_chain_action(DuelAction.play_to_speaker())
	check_equal(_director._transport.stage, "tx", "the desk responds before a bridge packet")
	check(rack._cassettes[tape]._is_spinning, "the cassette reels already run")
	check_equal(rack._cassettes[tape].marking, Cassette.Marking.BLANK, "commitment preserves the sealed marking")
	check_equal(_director._chain.duel.sides[1].sanity, 1, "no speculative sanity loss")

	_bridge.fail("play")
	await _frames()
	check(not _director.has_transport(), "play failure clears the relay")
	check(not rack._cassettes[tape]._is_spinning, "play failure stops the reels")
	await _unmount()


func test_local_item_lifts_without_applying_its_effect() -> void:
	_mount()
	_wallet()
	_bridge.complete("resume")
	await _frames()
	_lobby._request("resume")
	_identity("pve", 0)
	var amp := Item.Type.AMP_KNOB
	_state("pve", 0, 2, true, [], false, {"items": [[amp], []]})
	_bridge.complete("resume")
	await _animate(4.2)

	var tray: ItemTray = _director.desk.get_node("PlayerTray")
	var prop := tray.peek(amp)
	_director._send_chain_action(DuelAction.use_item(amp))
	await _animate(0.3)
	check_equal(_bridge.commands.back(), ["useItem", [amp]], "the pickup submits the selected prop")
	check(prop.position.y > 0.06, "the knob is visibly lifted during the wait")
	check_equal(tray.peek(amp), prop, "the tray keeps the same prop until settlement")
	check(not _director._chain.duel.is_amplified, "the pickup has no speculative effect")
	_bridge.fail("useItem")
	await _frames()
	check_equal(prop.position.y, 0.0, "a failed commitment returns the knob to the tray")
	await _unmount()


class TransportSounds extends DuelSounds:
	var transport_active := false

	func set_transport(active: bool, _from_far_seat: bool) -> void:
		transport_active = active


func test_confirmed_item_recovery_clears_the_readout_audio_and_input_lock() -> void:
	_mount()
	var sounds := TransportSounds.new()
	_room.add_child(sounds)
	_director.sounds = sounds
	_wallet()
	_bridge.complete("resume")
	await _frames()
	_lobby._request("resume")
	_identity("pve", 0)
	_state("pve", 0, 2, true, [], false, {"amplified": true})
	_transport("block")
	await _animate(4.2)
	check_equal(_director._readout._code.text, "BLK", "journal recovery lights BLK")
	check(sounds.transport_active, "the motor runs during journal recovery")

	# Applying the earlier receipt hits the same cached head. Only the
	# progress completion and resume idle are sent to the room.
	_transport("clear")
	_bridge.complete("resume")
	await _frames()
	check(_director._desk_has_input, "the ready snapshot takes input after resume completes")
	check_equal(_director._readout._code.text, "—", "the cached head extinguishes BLK")
	check(not sounds.transport_active, "the motor stops when the relay clears")
	await _unmount()


func test_resume_keeps_the_overdue_readout_for_a_still_pending_transaction() -> void:
	_mount()
	_wallet()
	_bridge.complete("resume")
	await _frames()
	_lobby._request("resume")
	_identity("pve", 0)
	_state("pve", 0)
	_transport("block", 28_000)
	_bridge.fail("recover", "ERR_TX_PENDING")
	_bridge.complete("resume")
	await _animate(4.2)
	check_equal(_director._readout._code.text, "BLK", "unmined journal entries keep the readout after resume")
	check(_director._transport.elapsed_ms(Time.get_ticks_msec()) >= 28_000, "wait age comes from the journal")
	check(_director._transport.overdue(Time.get_ticks_msec()), "the resumed stage flashes overdue")
	check(not _director._desk_has_input, "an unresolved write continues to hold input")
	await _unmount()


func test_successful_observation_releases_a_transient_observer_error() -> void:
	_mount()
	_wallet()
	_bridge.complete("resume")
	await _frames()
	_lobby._request("resume")
	_identity("pvp", 0)
	_state("pvp", 1, 2, true, [], false, {"pending": 2, "deadline": 0})
	_bridge.complete("resume")
	_transport("peer", 0, 1, "pvp")
	await _animate(4.2)
	_bridge.fail("observe")
	await _frames()
	check(not _director.has_transport(), "a failed observer clears the contact")

	_transport("peer", 0, 1, "pvp")
	_bridge.complete("observe")
	await _frames()
	check_equal(_director._readout._code.text, "LINE", "the same pending turn can restore LINE")
	check(_lobby._session.recovery_error.is_empty(), "a successful observation releases its error")
	await _unmount()
