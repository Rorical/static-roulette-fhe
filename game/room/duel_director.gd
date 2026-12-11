extends Node
## Replays confirmed chain events on the monitoring desk.

## How long the tape counts stay readable when a round is loaded.
const ROUND_REVEAL_SECONDS := 3.0
const SHUFFLE_SECONDS := 0.5
const ROUND_END_SECONDS := 1.0
const HURT_FLASH_SECONDS := 0.5
## How strongly the camera is drawn toward the rack while a round is dealt,
## and toward the entity while it decides.
const RACK_FOCUS_WEIGHT := 0.6
const ENTITY_FOCUS_WEIGHT := 0.35
## The head bows a little while the headphones go on.
const HEADPHONES_LEAN := Vector3(0.0, -0.025, -0.02)

@export var desk: Desk
@export var sounds: DuelSounds
@export var camera: SeatCamera
@export var entity: Unnamable
@export var beacon: WarningBeacon
@export var vhs_filter: ColorRect
@export var hurt_flash: ColorRect
@export var turn_clock: TurnClock

signal command_requested(command: String, arguments: Array)
signal verdict(mode: String, game_id: String, won: bool)
signal _replay_resumed

var _chain := ChainDuelSource.new()
var _messages: Array[Dictionary] = []
var _replaying := false
var _desk_token := 0
var _pause: Tween
var _flash: Tween
var _funded := false
var _blocked := true
var _desk_has_input := false
var _verdict_shown := false
var _transport := TransportProgress.new()
var _local_seat := 0
var _return_cue := false

@onready var _readout: TransportReadout = desk.get_node("TapeRack/TransportReadout")


func _ready() -> void:
	desk.tape_started.connect(
		func(tape: Tape, is_through_speaker: bool, side_index: int) -> void:
			sounds.play_tape(tape, is_through_speaker, side_index == Desk.PLAYER_SIDE)
	)
	turn_clock.claim_pressed.connect(_claim_timeout)
	desk.action_chosen.connect(_send_chain_action)
	_set_chain(ChainDuelSource.new())


## Shows how many tapes of each kind the round holds, then hides which is which.
func _begin_round(token: int, duel: Duel, contaminated_count: int, full_round: Array[Tape] = []) -> void:
	desk.set_out_round(duel, contaminated_count, full_round)
	sounds.play_deck_clunk()
	camera.focus_on(desk.rack_focus_point(), RACK_FOCUS_WEIGHT)
	await _wait(ROUND_REVEAL_SECONDS)
	if token != _desk_token:
		return
	desk.hide_markings()
	sounds.play_tape_rattle()
	await _wait(SHUFFLE_SECONDS)
	if token == _desk_token:
		camera.release_focus()


func _animate_action(token: int, action: DuelAction, side: int, tape: Tape, destroyed_item: int) -> void:
	if action.kind == DuelAction.Kind.USE_ITEM:
		sounds.play_item(action.item)
	var is_wearing_headphones := action.kind == DuelAction.Kind.PLAY_TO_HEADPHONES and side == Desk.PLAYER_SIDE
	if is_wearing_headphones:
		camera.lean(HEADPHONES_LEAN)
	await desk.play_action(action, side, tape, destroyed_item)
	if token != _desk_token:
		return
	if is_wearing_headphones:
		camera.lean(Vector3.ZERO)
	_replay_resumed.emit()


func _show_overload() -> void:
	sounds.play_overload_alarm()
	beacon.is_active = true
	camera.add_trauma(0.4)


func _show_hurt(is_player: bool) -> void:
	sounds.play_hurt(is_player)
	if not is_player:
		entity.flinch()
		camera.add_trauma(0.2)
		vhs_filter.disturb(0.3, 0.4)
		return
	camera.add_trauma(0.7)
	vhs_filter.disturb(0.75, 0.8)
	hurt_flash.color.a = 0.55
	if _flash:
		_flash.kill()
	_flash = create_tween()
	_flash.tween_property(hurt_flash, "color:a", 0.0, HURT_FLASH_SECONDS)


func _wait(seconds: float) -> void:
	_pause = create_tween()
	_pause.tween_interval(seconds)
	_pause.tween_callback(_replay_resumed.emit)
	await _replay_resumed


func set_controls(funded: bool, blocked: bool) -> void:
	if _funded == funded and _blocked == blocked:
		return
	_funded = funded
	_blocked = blocked
	_update_chain_desk()


func _claim_timeout() -> void:
	if not _can_use_desk() or not turn_clock.is_claim_available():
		return
	sounds.play_button_click()
	command_requested.emit("claimTimeout", [_chain.game_id])


func _send_chain_action(action: DuelAction) -> void:
	if not _desk_has_input:
		return
	_desk_has_input = false
	desk.commit_action(action)
	_transport.commit(_local_seat, Time.get_ticks_msec())
	_refresh_transport(true)
	if action.kind == DuelAction.Kind.USE_ITEM:
		command_requested.emit("useItem", [int(action.item)])
	else:
		command_requested.emit("play", [action.kind == DuelAction.Kind.PLAY_TO_SPEAKER])


func clear_desk() -> void:
	_transport.bind("", "")
	_return_cue = false
	_refresh_transport(false)
	_desk_token += 1
	_messages.clear()
	_desk_has_input = false
	if _pause:
		_pause.kill()
	if _flash:
		_flash.kill()
	hurt_flash.color.a = 0.0
	vhs_filter.reset_disturbance()
	camera.reset_motion()
	desk.cancel_action()
	entity.reset_reaction()
	sounds.stop_duel_effects()
	_set_chain(ChainDuelSource.new())
	if _replaying:
		_replay_resumed.emit()


func receive_chain_message(message: Dictionary) -> void:
	if message.type == "match":
		_transport.bind(message.mode, message.gameId)
		_local_seat = int(message.seat)
		_refresh_transport(false)
	elif message.type == "progress":
		var previous := _transport.stage
		var previous_side := _transport.side
		if _transport.apply(message, int(Time.get_unix_time_from_system() * 1000.0), Time.get_ticks_msec()):
			_refresh_transport(previous != _transport.stage or previous_side != _transport.side)
			_update_chain_desk()
		return
	_messages.append(message)
	if message.type in ["clock", "state", "match"]:
		_update_chain_desk()
	if _chain.is_pvp and _is_current_chain_message(message):
		if message.type in ["clock", "state"] or (message.type == "match" and message.terminal):
			turn_clock.revoke_turn()


func has_transport() -> bool:
	return not _transport.stage.is_empty()


func finish_transport(command: String, error: String) -> void:
	if command not in ["play", "useItem", "resume", "observe", "recover", "connectWallet", "fund",
		"startPve", "startGame", "enterQueue", "cancelQueue", "createPrivate", "joinPrivate"]:
		return
	var failed := not error.is_empty()
	var transaction_pending := error == "ERR_TX_PENDING" and _transport.stage in ["block", "rx"]
	if (failed and not transaction_pending) or (command in ["play", "useItem"] and _transport.stage == "tx"):
		_transport.clear()
		_refresh_transport(false)
	if failed:
		_return_cue = false
		desk.release_commitment()
	elif _transport.stage.is_empty() and not _replaying and _messages.is_empty():
		desk.release_commitment()


func _refresh_transport(click: bool) -> void:
	var active := not _transport.stage.is_empty()
	var remote := active and _transport.side != _local_seat
	_return_cue = _return_cue or active
	if click and active:
		sounds.play_relay()
	sounds.set_transport(active, remote)
	entity.listen_to(desk.deck_point() if remote and _transport.stage == "kms" and not _chain.is_pvp else null)
	_draw_transport(Time.get_ticks_msec())


func _draw_transport(ticks: int) -> void:
	_readout.show_progress(_transport.stage, _transport.side != _local_seat,
		_transport.elapsed_ms(ticks), _transport.estimate_seconds(), _transport.overdue(ticks), ticks)


func _process(_delta: float) -> void:
	if not _transport.stage.is_empty():
		_draw_transport(Time.get_ticks_msec())
	if not _replaying and not _messages.is_empty():
		_replay_messages()


func _replay_messages() -> void:
	_replaying = true
	_update_chain_desk()
	while not _messages.is_empty():
		var message: Dictionary = _messages.pop_front()
		match message.type:
			"state":
				await _replay_state(message)
			"match":
				_apply_match(message)
			"clock":
				if _chain.is_pvp and _is_current_chain_message(message):
					turn_clock.revoke_turn()
			"spent", "knowledge":
				_apply_snapshot_labels(message)
	_replaying = false
	if _transport.stage.is_empty():
		desk.release_commitment()
	_update_chain_desk()


func _apply_match(message: Dictionary) -> void:
	var is_pvp: bool = message.mode == "pvp"
	var seat := int(message.seat) if is_pvp else 0
	if not _is_current_chain_message(message) or _chain.desk_side(seat) != Desk.PLAYER_SIDE:
		_set_chain(ChainDuelSource.new(message.gameId, is_pvp, seat))
	_chain.has_local_session = message.sessionReady
	if message.terminal:
		turn_clock.revoke_turn()


func _is_current_chain_message(message: Dictionary) -> bool:
	var mode := "pvp" if _chain.is_pvp else "pve"
	return not _chain.game_id.is_empty() and message.gameId == _chain.game_id and message.mode == mode


func _set_chain(source: ChainDuelSource) -> void:
	_chain = source
	_verdict_shown = false
	beacon.is_active = false
	entity.show_remote(_chain.is_pvp)
	desk.show_remote_listener(_chain.is_pvp)
	entity.show_remote_wait(false)
	turn_clock.show_for_match(_chain.is_pvp)
	desk.restore_round(_chain.duel, _chain.round_tapes, true)


func _can_use_desk() -> bool:
	return not _blocked and not _replaying and _messages.is_empty() and _funded and not has_transport()


func _update_chain_desk() -> void:
	var active := _can_use_desk()
	_desk_has_input = active and _chain.has_local_session and _chain.can_act \
		and (not _chain.is_pvp or turn_clock.has_time_left())
	var opponents_turn := turn_clock.turn_open and _chain.duel.active_side == Desk.ENTITY_SIDE
	var peer_acting := _chain.is_pvp and (opponents_turn \
		or (not _transport.stage.is_empty() and _transport.side != _local_seat))
	entity.show_remote_wait(peer_acting)
	_return_cue = _return_cue or peer_acting
	if _return_cue and not _replaying and _messages.is_empty() and _transport.stage.is_empty() \
		and _chain.can_act and _chain.has_local_session:
		_return_cue = false
		sounds.play_turn_return()
	turn_clock.can_claim = active and opponents_turn
	if not _replaying:
		desk.show_duel(_chain.duel, _desk_has_input)


func _replay_state(message: Dictionary) -> void:
	if not _is_current_chain_message(message):
		return
	var token := _desk_token
	camera.release_focus()
	if _chain.is_pvp:
		turn_clock.revoke_turn()
	if message.spent != null:
		if int(message.view.pending) == 0:
			desk.release_commitment()
		var reveal := _chain.duel.round_number != int(message.view.roundNumber)
		_chain.restore(message.view, message.knowledge, message.spent)
		if reveal and _chain.duel.winner == Duel.NO_WINNER:
			await _begin_round(token, _chain.duel, _chain.contaminated_count, _chain.round_tapes)
		if token != _desk_token:
			return
		desk.restore_round(_chain.duel, _chain.round_tapes, not reveal or _chain.duel.winner != Duel.NO_WINNER)
	else:
		for group: Array in ChainDuelSource.group_events(message.events):
			await _replay_group(token, group, message)
			if token != _desk_token:
				return
		_chain.sync(message.view, message.knowledge)
		desk.show_duel(_chain.duel, false)
	beacon.is_active = _chain.duel.is_overloaded
	if _chain.is_pvp and _chain.has_open_turn:
		turn_clock.sync_turn(int(message.view.get("deadline", 0)), int(message.get("chainTime", 0)))
	if _chain.duel.winner == Duel.NO_WINNER or _verdict_shown:
		return
	turn_clock.cutoff_switch.show_for_match(false)
	var won := _chain.duel.winner == Desk.PLAYER_SIDE
	if message.spent == null:
		await _wait(ROUND_END_SECONDS)
		if token != _desk_token:
			return
		sounds.play_result(won)
	_verdict_shown = true
	verdict.emit(message.mode, message.gameId, won)


func _apply_snapshot_labels(message: Dictionary) -> void:
	var round_number := int(message.round)
	if not _is_current_chain_message(message) or _chain.duel.round_number != round_number:
		return
	if message.type == "spent":
		_chain.apply_spent(message.spent)
		desk.refresh_spent_labels()
	else:
		_chain.apply_knowledge(message.knowledge, round_number, round_number)
		desk.show_duel(_chain.duel, false)


func _replay_group(token: int, group: Array, message: Dictionary) -> void:
	var key: Dictionary = group[0]
	var data: Dictionary = key.data
	var duel := _chain.duel
	match key.name:
		"RoundStarted":
			_chain.deal(int(data.round), int(data.tapeCount), int(data.contaminatedCount))
			for event: Dictionary in group.slice(1):
				_chain.apply_effect(event)
			await _begin_round(token, duel, _chain.contaminated_count)
			if token == _desk_token:
				desk.show_duel(duel, false)
			return
		"ItemUsed", "TapePlayed":
			await _replay_chain_action(token, key, group.slice(1), message)
			return
	for event: Dictionary in group:
		_chain.apply_effect(event)


func _replay_chain_action(token: int, event: Dictionary, effects: Array, message: Dictionary) -> void:
	var duel := _chain.duel
	var data: Dictionary = event.data
	var side := _chain.desk_side(int(data.side))
	var tape := duel.tapes[0]
	var action: DuelAction
	var destroyed_item := Desk.NO_ITEM
	var was_overloaded := duel.is_overloaded
	var sanity_before: Array[int] = [duel.sides[0].sanity, duel.sides[1].sanity]
	if event.name == "ItemUsed":
		action = DuelAction.use_item(int(data.item) as Item.Type)
		_chain.apply_item(action.item, side)
	else:
		action = DuelAction.play_to_speaker() if data.toSpeaker else DuelAction.play_to_headphones()
		tape.kind = Tape.Kind.CONTAMINATED if data.contaminated else Tape.Kind.WHITE_NOISE
		duel.tapes.pop_front()
		if not _chain.is_pvp and side == Desk.ENTITY_SIDE and data.toSpeaker:
			entity.stare(2.0)

	for effect: Dictionary in effects:
		if effect.name == "ItemDestroyed":
			destroyed_item = int(effect.data.item)
		_chain.apply_effect(effect)
	_chain.apply_knowledge(message.knowledge, duel.round_number, int(message.view.roundNumber))
	if side == Desk.ENTITY_SIDE:
		entity.glitch_remote_action()
	_animate_action(token, action, side, tape, destroyed_item)
	await _replay_resumed
	if token != _desk_token:
		return
	desk.show_duel(duel, false)
	for hurt_side in duel.sides.size():
		if duel.sides[hurt_side].sanity < sanity_before[hurt_side]:
			_show_hurt(hurt_side == Desk.PLAYER_SIDE)
	if duel.is_overloaded and not was_overloaded:
		_show_overload()
