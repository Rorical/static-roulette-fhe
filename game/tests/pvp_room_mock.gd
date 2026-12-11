extends SceneTree
## Seat-one room fixture using the same message queue as the web bridge.
## Run with --script res://tests/pvp_room_mock.gd, optionally followed by
## -- --scenario=timeout --locale=zh_CN --capture=/path/to/room.png.
## --verify exercises pending, event replay, timeout claims and lobby starts.

const ROOM := preload("res://room/monitoring_room.tscn")
const GAME_ID := "7"
const EARLIER_BLOCK_TIME := 1_500_000_000
const LATER_BLOCK_TIME := 2_100_000_000

var _room: Node
var _director: Node
var _packets: Array[String] = []
var _booted := false
var _scenario := "replay"
var _locale := "en"
var _capture_path := ""
var _verify := false
var _claimed := false
var _chain_time := EARLIER_BLOCK_TIME
var _view := {
	"status": 1, "winner": 2, "activeSide": 0, "roundNumber": 1, "deadline": 0,
	"overloaded": false, "amplified": false, "sanity": [5, 4], "jammed": [false, false],
	"items": [
		[Item.Type.GRAPPLE_HOOK, Item.Type.OVERWRITE_HEAD],
		[Item.Type.MONITOR_LOG, Item.Type.AMP_KNOB, Item.Type.EARPLUGS],
	],
	"tapeCount": 7, "contaminatedCount": 3, "head": 0, "knownMask": [0, 0], "pending": 0,
}


func _initialize() -> void:
	_start.call_deferred()


func _start() -> void:
	for argument in OS.get_cmdline_user_args():
		if argument.begins_with("--scenario="):
			_scenario = argument.trim_prefix("--scenario=")
		elif argument.begins_with("--capture="):
			_capture_path = argument.trim_prefix("--capture=")
		elif argument.begins_with("--locale="):
			_locale = argument.trim_prefix("--locale=")
		elif argument == "--verify":
			_verify = true
	if _verify:
		Engine.time_scale = 4.0
	_room = ROOM.instantiate()
	_director = _room.get_node("DuelDirector")
	_room.dispatch = _command
	_room.poll = func() -> String: return "" if _packets.is_empty() else _packets.pop_front()
	root.add_child(_room)
	TranslationServer.set_locale(_locale)
	root.warp_mouse(root.size * 0.5)


func _command(command: String, arguments: Array) -> Variant:
	match command:
		"inviteGameId", "achievementAddress":
			return ""
		"loadLeaderboard":
			_send({"type": "error", "command": command, "requestId": 1})
			return 1
		"loadAchievements":
			_send({"type": "achievements", "items": []})
		"resume":
			if _booted:
				_run_fixture.call_deferred()
			else:
				_booted = true
				_send_wallet(not _verify)
				_send({"type": "idle", "command": command})
				_resume_lobby.call_deferred()
		"claimTimeout":
			if arguments != [GAME_ID]:
				_fail("timeout cutoff submitted an incorrect game ID")
				return null
			_claimed = true
			if not _verify:
				_finish()
		"play":
			_finish()
		"startPve":
			pass
		_:
			print("Mock command %s %s" % [command, arguments])
			_send({"type": "idle", "command": command})
	return null


func _resume_lobby() -> void:
	await process_frame
	await process_frame
	_room._lobby._request("resume")


func _run_fixture() -> void:
	_send({"type": "session", "funded": not _verify, "hasGame": true})
	_send({"type": "deskReset"})
	_send_match()
	var remaining := 0 if _scenario == "timeout" else 24
	_view.deadline = _chain_time + remaining
	_send_clock(_view.deadline)
	_send_state([], [])
	_send({"type": "idle", "command": "resume"})
	await create_timer(4.8).timeout
	if not _capture_path.is_empty():
		await RenderingServer.frame_post_draw
		var error := root.get_texture().get_image().save_png(_capture_path)
		_exit_fixture(0 if error == OK else 1)
		return
	if _scenario != "replay":
		return
	if _verify:
		# Simulate returning to the tab after several minutes with no new blocks.
		_director.turn_clock._synchronized_at -= 300_000
		if _director.turn_clock._remaining_seconds() != 1.0 or _director.turn_clock.is_expired():
			_fail("a stalled chain or a fast device clock expired a turn")
			return
		if not _director.turn_clock.has_time_left() or _director._desk_has_input:
			_fail("the unfunded seat could not observe an opponent's running clock")
			return

	_view.pending = 1
	_view.deadline = 0
	_send_clock(null)
	_send_state([])
	await create_timer(0.8).timeout
	if _verify and (_director.turn_clock.turn_open or _director.turn_clock.is_claim_available()):
		_fail("a pending action left the turn clock or cutoff enabled")
		return

	_view.pending = 0
	_view.activeSide = 1
	_chain_time += 30
	_view.deadline = _chain_time + 180
	_send_clock(_view.deadline)
	_view.head = 1
	_view.sanity[1] = 3
	_view.items[0].erase(Item.Type.GRAPPLE_HOOK)
	_view.items[1].erase(Item.Type.AMP_KNOB)
	_send_state([
		_event("ItemUsed", {"side": 0, "item": Item.Type.GRAPPLE_HOOK}),
		_event("ItemDestroyed", {"side": 1, "item": Item.Type.AMP_KNOB}),
		_event("TapePlayed", {"side": 0, "toSpeaker": true, "contaminated": true, "doubled": false}),
		_event("SanityChanged", {"side": 1, "sanity": 3}),
		_event("TurnPassed", {"activeSide": 1}),
	])
	if not _verify:
		return

	await create_timer(4.0).timeout
	if not _director._chain.can_act or _director.turn_clock.is_claim_available():
		_fail("opponent replay did not hand input to seat one")
		return
	await _verify_continuation()


func _verify_continuation() -> void:
	_view.knownMask = [0, 2]
	_send_state([], [])
	_send({
		"type": "knowledge", "gameId": GAME_ID, "mode": "pvp", "round": 1,
		"knowledge": [{"position": 1, "contaminated": false, "overwritten": null}],
	})
	await create_timer(0.5).timeout
	if _director._chain.duel.tapes[0].kind != Tape.Kind.WHITE_NOISE or _director._desk_has_input:
		_fail("unfunded same-round restore did not retain the guest's delayed label")
		return

	_send_wallet(true)
	_view.pending = 1
	_view.deadline = 0
	_send_clock(null)
	_send_state([])
	await create_timer(0.5).timeout
	if _director.turn_clock.has_time_left() or _director._desk_has_input:
		_fail("a pending local action let the clock run or left input enabled")
		return

	_view.pending = 0
	_view.head = 2
	_chain_time = LATER_BLOCK_TIME
	var renewed_deadline := _chain_time + 180
	_view.deadline = renewed_deadline
	_send_clock(renewed_deadline)
	await create_timer(0.5).timeout
	if _director._desk_has_input or _director.turn_clock.is_claim_available():
		_fail("a standalone deadline opened input on the pending snapshot")
		return
	_send_state([
		_event("TapePlayed", {"side": 1, "toSpeaker": false, "contaminated": false, "doubled": false}),
	])
	await create_timer(3.0).timeout
	if _director.turn_clock.deadline != renewed_deadline or not _director._desk_has_input:
		_fail("clean headphones did not renew the guest's active clock")
		return
	_verify_timeout.call_deferred()


func _verify_timeout() -> void:
	# A lifecycle packet can describe a different actor at the same deadline.
	_chain_time = _view.deadline - 1
	_send_clock(_view.deadline)
	await create_timer(0.5).timeout
	if _director._desk_has_input or _director.turn_clock.is_claim_available():
		_fail("an early clock acted on the previous player turn")
		return

	_view.activeSide = 0
	_send_state([_event("TurnPassed", {"activeSide": 0})])
	_send_wallet(false)
	var other_mode := _view.duplicate(true)
	other_mode.activeSide = 1
	_send({
		"type": "state", "gameId": GAME_ID, "mode": "pve", "chainTime": _chain_time,
		"view": other_mode, "events": [], "knowledge": [], "spent": null,
	})
	await create_timer(0.5).timeout
	if _director.turn_clock.is_expired() or not _director._chain.is_pvp:
		_fail("a game with the same ID in the other mode replaced the Arena turn")
		return

	# The boundary arrives as a state snapshot even if the view itself has not changed.
	_chain_time = _view.deadline
	_send_state([])
	await create_timer(0.5).timeout
	if not _director.turn_clock.is_expired() or _director.turn_clock.cutoff_switch.armed or not _room._lobby._console.visible:
		_fail("an unfunded expired desk did not offer funding in place of the cutoff")
		return
	_send_wallet(true)
	_send_match(false)
	await create_timer(0.5).timeout
	if not _director.turn_clock.cutoff_switch.armed:
		_fail("a funded spectator could not claim at the exact deadline")
		return

	_send({"type": "deskReset"})
	await process_frame
	await process_frame
	_director.turn_clock.cutoff_switch.pressed.emit()
	_send_state([])
	_send_clock(_view.deadline)
	await create_timer(0.5).timeout
	if _claimed or not _director._chain.game_id.is_empty() or _director.turn_clock.cutoff_switch.armed:
		_fail("reset left the old claim or accepted old packets without a match")
		return

	_send_match()
	_send_state([], [])
	await create_timer(4.2).timeout
	_director.turn_clock.cutoff_switch.pressed.emit()
	_send({"type": "idle", "command": "observe"})
	_send({
		"type": "error", "command": "loadLeaderboard", "message": "ERR_CHAIN",
		"needsFunds": false, "requestId": 4,
	})
	await create_timer(0.5).timeout
	if not _claimed or _room._pending != "claimTimeout" or _director.turn_clock.cutoff_switch.armed:
		_fail("an unrelated completion or error released the timeout command")
		return
	_finish()
	await create_timer(1.8).timeout
	if _room._lobby._session.page != LobbySession.Page.RESULT or not _room._lobby._session.won:
		_fail("claimTimeout did not show the seat-one victory")
		return
	if _director.turn_clock.is_claim_available():
		_fail("cutoff remained enabled after the verdict")
		return
	print("PvP room fixture passed")
	await _verify_lobby_start()


func _verify_lobby_start() -> void:
	_room._lobby._return_to_lobby()
	_room._lobby._select(LobbySession.Page.ENTITY)
	_room._lobby._request("startPve")
	_send({"type": "waiting", "command": "startPve", "stage": "deck"})
	_send({"type": "deskReset"})
	_send({
		"type": "match", "gameId": GAME_ID, "mode": "pve", "seat": 0,
		"opponent": null, "tier": null, "sessionReady": true, "terminal": false,
	})
	var view := _view.duplicate(true)
	view.status = 1
	view.winner = 2
	view.activeSide = 1
	view.pending = 2
	var state := {
		"type": "state", "gameId": GAME_ID, "mode": "pve", "chainTime": _chain_time,
		"view": view.duplicate(true), "events": [], "knowledge": [], "spent": [],
	}
	_send(state)
	_send({"type": "waiting", "command": "settle", "stage": "entity"})
	await create_timer(4.2).timeout
	if _director._desk_has_input:
		_fail("PvE accepted moves during lobby start settlement")
		return

	view.activeSide = 0
	view.pending = 0
	state.view = view
	state.spent = null
	_send(state)
	_send({"type": "idle", "command": "loadLeaderboard"})
	await create_timer(0.5).timeout
	if _director._desk_has_input:
		_fail("an unrelated lobby completion enabled moves before startPve finished")
		return

	_send({"type": "idle", "command": "startPve"})
	await create_timer(0.5).timeout
	if not _director._desk_has_input or not _room._pending.is_empty():
		_fail("lobby start completion left the settled player's moves locked")
		return
	print("PvE lobby start fixture passed")
	_exit_fixture(0)


func _finish() -> void:
	_view.status = 2
	_view.winner = 1
	_view.deadline = 0
	_send_match(true, true)
	_send_clock(null)
	_send_state([_event("GameFinished", {"winner": 1})])
	_send({"type": "idle", "command": "claimTimeout" if _claimed else "play"})


func _send_match(session_ready := true, terminal := false) -> void:
	_send({
		"type": "match", "gameId": GAME_ID, "mode": "pvp", "seat": 1,
		"opponent": "0x0000000000000000000000000000000000000001", "tier": 0,
		"sessionReady": session_ready, "terminal": terminal,
	})


func _send_wallet(funded: bool) -> void:
	_send({
		"type": "wallet", "address": "0x0000000000000000000000000000000000000002",
		"connected": true, "operator": {"pve": true, "arena": true},
		"chipBalance": null, "sessionFunded": funded,
	})


func _send_clock(deadline: Variant) -> void:
	_send({
		"type": "clock", "mode": "pvp", "gameId": GAME_ID, "deadline": deadline, "chainTime": _chain_time,
	})


func _send_state(events: Array, spent: Variant = null) -> void:
	_send({
		"type": "state", "gameId": GAME_ID, "mode": "pvp", "chainTime": _chain_time,
		"view": _view.duplicate(true), "events": events, "knowledge": [], "spent": spent,
	})


func _send(message: Dictionary) -> void:
	_packets.append(JSON.stringify(message))


func _event(event_name: String, fields: Dictionary) -> Dictionary:
	return {"name": event_name, "data": fields}


func _fail(reason: String) -> void:
	push_error(reason)
	_exit_fixture(1)


func _exit_fixture(code: int) -> void:
	for player: AudioStreamPlayer in _director.sounds.get_children():
		player.stop()
	await create_timer(0.15, true, false, true).timeout
	quit(code)
