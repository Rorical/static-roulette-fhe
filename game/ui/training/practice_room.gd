extends Node

signal exited

const LocalDeskRoom := preload("res://ui/training/local_desk_room.gd")
const SandboxDuel := preload("res://ui/training/sandbox_duel.gd")
const Console := preload("res://ui/training/practice_console.gd")

var duel: SandboxDuel

var _console := Console.new()
var _desk: Desk
var _camera: SeatCamera
var _entity: Unnamable
var _sounds: DuelSounds
var _beacon: WarningBeacon
var _switch: TimeoutSwitch
var _playing := false
var _closing := false
var _reveal_order := false
var _deal_dirty := 0
var _destroyed_item := Desk.NO_ITEM


func _ready() -> void:
	var room := LocalDeskRoom.instantiate()
	var world := room.get_node("World/Viewport")
	_desk = world.get_node("Desk")
	_camera = world.get_node("Camera")
	_camera.position = Vector3(-0.03, 0.72, 1.44)
	_camera.rotation_degrees.x = -21.0
	_camera.fov = 93.0
	_camera.v_offset = -0.18
	_entity = world.get_node("Unnamable")
	_beacon = world.get_node("WarningBeacon")
	_sounds = room.get_node("DuelSounds")
	_switch = _desk.get_node("TimeoutSwitch")
	add_child(room)
	_switch.position = Vector3(0.29, 0.0, 0.70)
	var legend: Label3D = _switch.get_node("Legend")
	legend.position.y = 0.133
	legend.pixel_size = 0.00128
	_switch.show_for_match(true)
	_switch.pressed.connect(_toggle_order)
	_desk.action_chosen.connect(_on_player_action)
	_desk.tape_started.connect(_on_tape_started)
	_desk.get_node("FieldManual").reading_changed.connect(_on_reading_changed)

	add_child(_console)
	_console.restock_requested.connect(restock)
	_console.mix_requested.connect(load_mix)
	_console.reset_requested.connect(reset)
	_console.leave_requested.connect(leave)
	load_mix(4, 2)


func load_mix(total: int, dirty: int) -> void:
	if _closing:
		return
	_playing = false
	duel = SandboxDuel.new(randi(), total, dirty)
	duel.item_destroyed.connect(_record_destroyed)
	_sounds.stop_duel_effects()
	_camera.reset_motion()
	_desk.cancel_action()
	_console.set_mix(duel.tape_count, duel.contaminated_count)
	_deal()
	_sync()


func reset() -> void:
	load_mix(duel.tape_count, duel.contaminated_count)


func restock(item: Item.Type) -> void:
	if not _playing and not _closing and duel.restock(item):
		_sounds.play_button_click()
		_sync()


func leave() -> void:
	if _closing:
		return
	_closing = true
	process_mode = Node.PROCESS_MODE_DISABLED
	exited.emit()
	queue_free()


func _unhandled_key_input(event: InputEvent) -> void:
	if event.is_action_pressed("ui_cancel"):
		get_viewport().set_input_as_handled()
		leave()


func _on_reading_changed(reading: bool) -> void:
	_console.visible = not reading


func _on_player_action(action: DuelAction) -> void:
	if _closing or _playing or duel.winner != Duel.NO_WINNER or duel.active_side != Desk.PLAYER_SIDE:
		return
	if action.kind == DuelAction.Kind.USE_ITEM and not duel.can_use_item(action.item):
		return
	_playing = true
	_desk.show_duel(duel, false)
	_refresh_readout()
	_sounds.play_button_click()
	var current_duel := duel
	await _perform(action)
	while _is_current(current_duel) and duel.winner == Duel.NO_WINNER and duel.active_side == Desk.ENTITY_SIDE:
		await get_tree().create_timer(0.35).timeout
		if not _is_current(current_duel):
			return
		await _perform(HeuristicBot.choose(duel))
	if not _is_current(current_duel):
		return
	_playing = false
	if duel.winner != Duel.NO_WINNER:
		_sounds.play_result(duel.winner == Desk.PLAYER_SIDE)
	_sync()


func _is_current(current_duel: Duel) -> bool:
	return not _closing and current_duel == duel


func _perform(action: DuelAction) -> void:
	var current_duel := duel
	var actor := duel.active_side
	var tape := duel.tapes[0]
	var previous_round := duel.round_number
	var was_overloaded := duel.is_overloaded
	var previous_sanity := [duel.sides[0].sanity, duel.sides[1].sanity]
	_destroyed_item = Desk.NO_ITEM
	duel.perform(action)
	if action.kind == DuelAction.Kind.USE_ITEM:
		_sounds.play_item(action.item)
	elif actor == Desk.ENTITY_SIDE:
		_entity.stare(2.0)
	await _desk.play_action(action, actor, tape, _destroyed_item)
	if not _is_current(current_duel):
		return
	for side in duel.sides.size():
		if duel.sides[side].sanity < previous_sanity[side]:
			_sounds.play_hurt(side == Desk.PLAYER_SIDE)
			if side == Desk.ENTITY_SIDE:
				_entity.flinch()
			_camera.add_trauma(0.25)
	if duel.is_overloaded and not was_overloaded:
		_sounds.play_overload_alarm()
	if duel.round_number != previous_round:
		_deal()
		_sounds.play_deck_clunk()
	_sync()


func _deal() -> void:
	_deal_dirty = 0
	for tape: Tape in duel.tapes:
		if tape.kind == Tape.Kind.CONTAMINATED:
			_deal_dirty += 1
	_desk.restore_round(duel, duel.tapes, true)


func _sync() -> void:
	_beacon.is_active = duel.is_overloaded
	var can_act := not _playing and duel.winner == Duel.NO_WINNER and duel.active_side == Desk.PLAYER_SIDE
	_desk.show_duel(duel, can_act)
	_refresh_readout()


func _toggle_order() -> void:
	_reveal_order = not _reveal_order
	_sounds.play_button_click()
	_refresh_readout()


func _refresh_readout() -> void:
	var legend := _switch.get_node("Legend") as Label3D
	legend.text = "TRAINING_CHEAT_ON" if _reveal_order else "TRAINING_CHEAT_OFF"
	_switch.update_lamp(true, 1.0 if _reveal_order else 0.25)
	_console.update_duel(duel, _deal_dirty, _playing, _reveal_order)


func _on_tape_started(tape: Tape, through_speaker: bool, side: int) -> void:
	_sounds.play_tape(tape, through_speaker, side == Desk.PLAYER_SIDE)


func _record_destroyed(_side: int, item: Item.Type) -> void:
	_destroyed_item = item
