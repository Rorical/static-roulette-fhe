extends Node
## Runs local duels and presents confirmed chain events at the same desk.

const BOT_THINKING_SECONDS := 0.9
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
@export var result_panel: Control
@export var result_label: Label
@export var rematch_button: Button
@export var hurt_flash: ColorRect
@export var turn_clock: TurnClock

## The chain transport takes a command and its arguments. The room can also
## use a local transport to replay the same packets without a browser.
var chain_transport: Callable

var _bridge: JavaScriptObject
var _chain: ChainDuelSource
var _controls: ChainControls
var _messages: Array[Dictionary] = []
var _replaying := false
var _waiting := false
var _waiting_stage := ""
var _session_ready := false
var _funded := false
var _has_chain_game := false
var _chain_error := ""
var _result_game := ""
var _desk_has_input := false


func _ready() -> void:
	TranslationServer.set_locale("zh_CN" if OS.get_locale().to_lower().begins_with("zh") else "en")
	get_window().title = tr("GAME_TITLE")
	desk.tape_started.connect(
		func(tape: Tape, is_through_speaker: bool, side_index: int) -> void:
			sounds.play_tape(tape, is_through_speaker, side_index == Desk.PLAYER_SIDE)
	)
	if OS.has_feature("web"):
		_bridge = JavaScriptBridge.get_interface("staticRoulette")
	if _bridge != null:
		chain_transport = _call_web_bridge
	if chain_transport.is_valid():
		_setup_chain()
		return
	set_process(false)
	rematch_button.pressed.connect(_run_duel)
	_run_duel()


func _run_duel() -> void:
	result_panel.hide()
	beacon.is_active = false
	var duel := Duel.new(randi())
	await _begin_round(duel)
	while duel.winner == Duel.NO_WINNER:
		var action := await _next_action(duel)
		await _play_out(duel, action)
	await _finish_duel(duel)


func _finish_duel(duel: Duel) -> void:
	# Leave the last needle swing visible before the verdict covers it.
	await _wait(ROUND_END_SECONDS)
	sounds.play_result(duel.winner == Desk.PLAYER_SIDE)
	_show_result(duel)


func _show_result(duel: Duel) -> void:
	result_label.text = tr("WIN" if duel.winner == Desk.PLAYER_SIDE else "LOSS")
	result_panel.show()


## Shows how many tapes of each kind the round holds, then hides which is which.
func _begin_round(duel: Duel, contaminated_count := -1, full_round: Array[Tape] = []) -> void:
	desk.set_out_round(duel, contaminated_count, full_round)
	sounds.play_deck_clunk()
	camera.focus_on(desk.rack_focus_point(), RACK_FOCUS_WEIGHT)
	await _wait(ROUND_REVEAL_SECONDS)
	desk.hide_markings()
	sounds.play_tape_rattle()
	await _wait(SHUFFLE_SECONDS)
	camera.release_focus()


func _next_action(duel: Duel) -> DuelAction:
	if duel.active_side == Desk.PLAYER_SIDE:
		desk.show_duel(duel, true)
		var action: DuelAction = await desk.action_chosen
		desk.show_duel(duel, false)
		sounds.play_button_click()
		return action
	desk.show_duel(duel, false)
	camera.focus_on(entity.global_position, ENTITY_FOCUS_WEIGHT)
	await _wait(BOT_THINKING_SECONDS)
	camera.release_focus()
	var action := HeuristicBot.choose(duel)
	if action.kind == DuelAction.Kind.PLAY_TO_SPEAKER:
		entity.stare(2.0)
	return action


func _play_out(duel: Duel, action: DuelAction) -> void:
	var side := duel.active_side
	var tape := duel.tapes[0]
	var round_before := duel.round_number
	var was_overloaded := duel.is_overloaded
	var sanity_before: Array[int] = [duel.sides[0].sanity, duel.sides[1].sanity]

	# The rules go first so the desk knows the outcome it is acting out, such
	# as which item a grapple hook took.
	var destroyed_items: Array[int] = []
	var record_destroyed := func(_side_index: int, item: Item.Type) -> void: destroyed_items.append(item)
	duel.item_destroyed.connect(record_destroyed)
	duel.perform(action)
	duel.item_destroyed.disconnect(record_destroyed)

	var destroyed_item: int = destroyed_items[0] if not destroyed_items.is_empty() else Desk.NO_ITEM
	await _animate_action(action, side, tape, destroyed_item)
	desk.show_duel(duel, false)

	for side_index in duel.sides.size():
		if duel.sides[side_index].sanity < sanity_before[side_index]:
			_show_hurt(side_index == Desk.PLAYER_SIDE)
	if duel.is_overloaded and not was_overloaded:
		_show_overload()
	var is_new_round := duel.round_number != round_before
	if is_new_round and duel.winner == Duel.NO_WINNER:
		await _wait(ROUND_END_SECONDS)
		await _begin_round(duel)


func _animate_action(action: DuelAction, side: int, tape: Tape, destroyed_item: int) -> void:
	if action.kind == DuelAction.Kind.USE_ITEM:
		sounds.play_item(action.item)
	var is_wearing_headphones := action.kind == DuelAction.Kind.PLAY_TO_HEADPHONES and side == Desk.PLAYER_SIDE
	if is_wearing_headphones:
		camera.lean(HEADPHONES_LEAN)
	await desk.play_action(action, side, tape, destroyed_item)
	if is_wearing_headphones:
		camera.lean(Vector3.ZERO)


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
	create_tween().tween_property(hurt_flash, "color:a", 0.0, HURT_FLASH_SECONDS)


func _wait(seconds: float) -> void:
	await get_tree().create_timer(seconds).timeout


func _setup_chain() -> void:
	_chain = ChainDuelSource.new()
	_controls = ChainControls.new()
	result_panel.get_parent().add_child(_controls)
	_controls.command_pressed.connect(_chain_command)
	rematch_button.pressed.connect(_chain_command.bind("startGame"))
	turn_clock.claim_pressed.connect(_claim_timeout)
	get_window().size_changed.connect(_fit_rematch_button)
	_fit_rematch_button()
	desk.action_chosen.connect(_send_chain_action)
	desk.show_duel(_chain.duel, false)
	_chain_command("resume")


func _fit_rematch_button() -> void:
	var factor := _controls.font_scale()
	rematch_button.add_theme_font_size_override("font_size", roundi(24 * factor))
	rematch_button.custom_minimum_size.y = 44 * factor


func _chain_command(command: String, arguments: Array = []) -> void:
	_chain_error = ""
	_waiting = true
	rematch_button.disabled = true
	chain_transport.call(command, arguments)


func _call_web_bridge(command: String, arguments: Array) -> void:
	_bridge.callv(command, arguments)


func _claim_timeout() -> void:
	if _waiting or _replaying or not turn_clock.is_claim_available():
		return
	turn_clock.can_claim = false
	sounds.play_button_click()
	_chain_command("claimTimeout", [_chain.game_id])


func _send_chain_action(action: DuelAction) -> void:
	if _replaying or not _can_send_action():
		return
	_waiting = true
	_update_chain_desk()
	sounds.play_button_click()
	if action.kind == DuelAction.Kind.USE_ITEM:
		chain_transport.call("useItem", [int(action.item)])
	else:
		chain_transport.call("play", [action.kind == DuelAction.Kind.PLAY_TO_SPEAKER])


func receive_chain_message(message: Dictionary) -> void:
	_messages.append(message)
	if not _chain.is_pvp or not _is_current_chain_message(message):
		return
	# A pending receipt can arrive while an earlier action is still playing.
	# Pause immediately while the cinematic queue catches up to that receipt.
	if message.type == "clock" and message.deadline == null:
		turn_clock.turn_open = false
	elif message.type == "state" and int(message.view.pending) != 0:
		turn_clock.turn_open = false


func _process(_delta: float) -> void:
	if _bridge != null:
		var packet: String = _bridge.poll()
		while not packet.is_empty():
			receive_chain_message(JSON.parse_string(packet))
			packet = _bridge.poll()
	if not _replaying and not _messages.is_empty():
		_replay_messages()
	if _chain.is_pvp and _desk_has_input and not turn_clock.has_time_left():
		_update_chain_desk()


func _replay_messages() -> void:
	_replaying = true
	turn_clock.can_claim = false
	if _desk_has_input:
		_update_chain_desk()
	while not _messages.is_empty():
		var message: Dictionary = _messages.pop_front()
		match message.type:
			"waiting":
				_waiting = true
				rematch_button.disabled = true
				_waiting_stage = message.stage
				_show_chain_wait(_waiting_stage)
			"state":
				camera.release_focus()
				_controls.hide()
				await _replay_state(message)
				if _waiting:
					_show_chain_wait(_waiting_stage)
			"match":
				_apply_match(message)
			"clock":
				if _chain.is_pvp and _is_current_chain_message(message):
					turn_clock.deadline = message.deadline
			"spent", "knowledge":
				_apply_snapshot_labels(message)
			"session":
				_session_ready = true
				_funded = message.funded
				_has_chain_game = message.hasGame
			"wallet":
				_funded = message.sessionFunded
			"idle":
				_waiting = false
			"error":
				_waiting = false
				_chain_error = message.message
				if message.get("needsFunds", false):
					_funded = false
	_replaying = false
	if not _waiting:
		camera.release_focus()
		_show_chain_controls()
	_refresh_pvp_presentation()
	_update_chain_desk()


func _apply_match(message: Dictionary) -> void:
	var game_id := str(message.gameId)
	var is_pvp: bool = message.mode == "pvp"
	var seat := int(message.seat) if is_pvp else 0
	_has_chain_game = true
	var same_seat := _is_current_chain_message(message) and _chain.desk_side(seat) == Desk.PLAYER_SIDE
	if not same_seat:
		_set_chain(ChainDuelSource.new(game_id, is_pvp, seat))
	_chain.has_local_session = message.get("sessionReady", true)


func _is_current_chain_message(message: Dictionary) -> bool:
	var mode := "pvp" if _chain.is_pvp else "pve"
	return message.get("mode", mode) == mode and str(message.get("gameId", _chain.game_id)) == _chain.game_id


func _set_chain(source: ChainDuelSource) -> void:
	_chain = source
	_result_game = ""
	result_panel.hide()
	beacon.is_active = false
	entity.show_remote(_chain.is_pvp)
	desk.show_remote_listener(_chain.is_pvp)
	entity.show_remote_wait(false)
	turn_clock.show_for_match(_chain.is_pvp)
	rematch_button.visible = not _chain.is_pvp
	desk.restore_round(_chain.duel, _chain.round_tapes, true)
	if _waiting:
		_show_chain_wait(_waiting_stage)


func _can_send_action() -> bool:
	return not _waiting and _funded and _chain.has_local_session and _chain_error.is_empty() and _chain.can_act \
		and (not _chain.is_pvp or turn_clock.has_time_left())


func _update_chain_desk() -> void:
	_desk_has_input = not _replaying and _can_send_action()
	desk.show_duel(_chain.duel, _desk_has_input)


func _refresh_pvp_presentation() -> void:
	if not _chain.is_pvp:
		return
	var opponents_turn := _chain.has_open_turn and _chain.duel.active_side == Desk.ENTITY_SIDE
	entity.show_remote_wait(opponents_turn)
	turn_clock.turn_open = _chain.has_open_turn
	turn_clock.can_claim = opponents_turn and not _waiting


func _show_chain_wait(stage: String) -> void:
	if _chain.is_pvp and stage != "fund":
		_controls.hide()
		return
	match stage:
		"entity":
			camera.focus_on(entity.global_position, ENTITY_FOCUS_WEIGHT)
			_controls.display("WAIT_ENTITY")
		"fund":
			_controls.display("WAIT_FUND")
		_:
			camera.focus_on(desk.rack_focus_point(), RACK_FOCUS_WEIGHT)
			_controls.display("WAIT_DECK")


func _show_chain_controls() -> void:
	var funding_error := _chain_error in ["", "ERR_FUNDS", "ERR_NO_WALLET", "ERR_WALLET_CHAIN", "ERR_WALLET_CANCELLED"]
	var needs_funding_control := not _chain.is_pvp or (_chain.can_act and _chain.has_local_session) \
		or not _chain_error.is_empty()
	if _session_ready and not _funded and funding_error and needs_funding_control:
		_controls.display(
			_chain_error, "FUND", "fund",
			"FUND_KEY"
		)
	elif not _chain_error.is_empty():
		_controls.display(_chain_error, "RETRY", "resume")
	elif not _has_chain_game and not _chain.is_pvp:
		_controls.display("", "START", "startGame")
	else:
		_controls.hide()
	rematch_button.disabled = not _funded or not _chain_error.is_empty()


func _replay_state(message: Dictionary) -> void:
	if message.has("mode") and not _is_current_chain_message(message):
		return
	if _chain.game_id != str(message.gameId):
		_set_chain(ChainDuelSource.new(str(message.gameId)))
	if _chain.is_pvp:
		entity.show_remote_wait(false)
		if int(message.view.status) != 1 or int(message.view.pending) != 0:
			turn_clock.turn_open = false
	if message.spent != null:
		var reveal := _chain.duel.round_number != int(message.view.roundNumber)
		_chain.restore(message.view, message.knowledge, message.spent)
		if reveal:
			await _begin_round(_chain.duel, _chain.contaminated_count, _chain.round_tapes)
		desk.restore_round(_chain.duel, _chain.round_tapes, not reveal)
	else:
		for group: Array in ChainDuelSource.group_events(message.events):
			await _replay_group(group, message)
		_chain.sync(message.view, message.knowledge)
		desk.show_duel(_chain.duel, false)
	beacon.is_active = _chain.duel.is_overloaded
	if _chain.duel.winner == Duel.NO_WINNER:
		return
	if message.spent == null and _result_game != _chain.game_id:
		await _finish_duel(_chain.duel)
	else:
		_show_result(_chain.duel)
	_result_game = _chain.game_id
	rematch_button.disabled = _waiting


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


func _replay_group(group: Array, message: Dictionary) -> void:
	var key: Dictionary = group[0]
	var data: Dictionary = key.data
	var duel := _chain.duel
	match key.name:
		"RoundStarted":
			_chain.deal(int(data.round), int(data.tapeCount), int(data.contaminatedCount))
			for event: Dictionary in group.slice(1):
				_chain.apply_effect(event)
			await _begin_round(duel, _chain.contaminated_count)
			desk.show_duel(duel, false)
			return
		"ItemUsed", "TapePlayed":
			await _replay_chain_action(key, group.slice(1), message)
			return
	for event: Dictionary in group:
		_chain.apply_effect(event)


func _replay_chain_action(event: Dictionary, effects: Array, message: Dictionary) -> void:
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
	await _animate_action(action, side, tape, destroyed_item)
	desk.show_duel(duel, false)
	for hurt_side in duel.sides.size():
		if duel.sides[hurt_side].sanity < sanity_before[hurt_side]:
			_show_hurt(hurt_side == Desk.PLAYER_SIDE)
	if duel.is_overloaded and not was_overloaded:
		_show_overload()
