extends SceneTree
## Seat-one room fixture using the same message queue as the web bridge.
## Run with --script res://tests/pvp_room_mock.gd, optionally followed by
## -- --scenario=timeout --locale=zh_CN --capture=/path/to/room.png.
## --verify exercises pending, event replay, and a subsequent timeout claim.

const ROOM := preload("res://room/monitoring_room.tscn")
const GAME_ID := "7"

var _director: Node
var _scenario := "replay"
var _locale := "en"
var _capture_path := ""
var _verify := false
var _claimed := false
var _view := {
	"status": 1, "winner": 2, "activeSide": 0, "roundNumber": 1,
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
	var room := ROOM.instantiate()
	_director = room.get_node("DuelDirector")
	_director.chain_transport = _command
	root.add_child(room)
	TranslationServer.set_locale(_locale)
	root.warp_mouse(root.size * 0.5)


func _command(command: String, arguments: Array) -> void:
	match command:
		"resume":
			_run_fixture.call_deferred()
		"claimTimeout":
			if arguments != [GAME_ID]:
				_fail("timeout cutoff submitted an incorrect game ID")
				return
			_claimed = true
			_finish()
		"play":
			_finish()
		_:
			print("Mock command %s %s" % [command, arguments])
			_send({"type": "idle"})


func _run_fixture() -> void:
	_send({"type": "session", "funded": not _verify, "hasGame": true})
	_send({"type": "match", "gameId": GAME_ID, "mode": "pvp", "seat": 1, "opponent": null, "tier": 0})
	_send_state([], [])
	var remaining := 0 if _scenario == "timeout" else 24
	_send({"type": "clock", "deadline": Time.get_unix_time_from_system() + remaining})
	_send({"type": "idle"})
	await create_timer(4.8).timeout
	if not _capture_path.is_empty():
		await RenderingServer.frame_post_draw
		var error := root.get_texture().get_image().save_png(_capture_path)
		_exit_fixture(0 if error == OK else 1)
		return
	if _scenario != "replay":
		return
	if _verify and (not _director.turn_clock.has_time_left() or _director._desk_has_input):
		_fail("the unfunded seat could not observe an opponent's running clock")
		return

	_view.pending = 1
	_send_state([])
	_send({"type": "clock", "deadline": null})
	await create_timer(0.8).timeout
	if _verify and (_director.turn_clock.turn_open or _director.turn_clock.is_claim_available()):
		_fail("a pending action left the turn clock or cutoff enabled")
		return

	_view.pending = 0
	_view.activeSide = 1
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
	_send({"type": "clock", "deadline": Time.get_unix_time_from_system() + 180})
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

	_send({"type": "wallet", "sessionFunded": true})
	_view.pending = 1
	_send_state([])
	_send({"type": "clock", "deadline": null})
	await create_timer(0.5).timeout
	if _director.turn_clock.has_time_left() or _director._desk_has_input:
		_fail("a pending local action let the clock run or left input enabled")
		return

	_view.pending = 0
	_view.head = 2
	_send_state([
		_event("TapePlayed", {"side": 1, "toSpeaker": false, "contaminated": false, "doubled": false}),
	])
	var renewed_deadline := Time.get_unix_time_from_system() + 180
	_send({"type": "clock", "deadline": renewed_deadline})
	await create_timer(3.0).timeout
	if _director.turn_clock.deadline != renewed_deadline or not _director._desk_has_input:
		_fail("clean headphones did not renew the guest's active clock")
		return
	_verify_timeout.call_deferred()


func _verify_timeout() -> void:
	_view.activeSide = 0
	_send_state([_event("TurnPassed", {"activeSide": 0})])
	_send({"type": "clock", "deadline": Time.get_unix_time_from_system() - 1})
	await create_timer(0.5).timeout
	if not _director.turn_clock.is_claim_available() or not _director.turn_clock.cutoff_switch.armed:
		_fail("the expired opponent turn did not enable the cutoff")
		return
	_director.turn_clock.cutoff_switch.pressed.emit()
	await create_timer(1.8).timeout
	if not _claimed or not _director.result_panel.visible or _director.result_label.text != TranslationServer.translate("WIN"):
		_fail("claimTimeout did not show the seat-one victory")
		return
	if _director.turn_clock.is_claim_available():
		_fail("cutoff remained enabled after the verdict")
		return
	print("PvP room fixture passed")
	_exit_fixture(0)


func _finish() -> void:
	_view.status = 2
	_view.winner = 1
	_send_state([_event("GameFinished", {"winner": 1})])
	_send({"type": "clock", "deadline": null})
	_send({"type": "idle"})


func _send_state(events: Array, spent: Variant = null) -> void:
	_send({
		"type": "state", "gameId": GAME_ID, "view": _view.duplicate(true),
		"events": events, "knowledge": [], "spent": spent,
	})


func _send(message: Dictionary) -> void:
	_director.receive_chain_message(message)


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
