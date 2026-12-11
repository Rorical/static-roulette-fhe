class_name TutorialRoom
extends Node
## Standalone practice room. Its instance never starts the normal director.

const MANUAL := preload("res://props/manual/field_manual.tscn")
const Run := preload("res://ui/tutorial/tutorial_run.gd")
const Checkpoint := preload("res://ui/tutorial/tutorial_checkpoint.gd")
const Spotlight := preload("res://ui/tutorial/tutorial_spotlight.gd")
const FieldManual := preload("res://props/manual/field_manual.gd")
const Subtitles := preload("res://ui/tutorial/tutorial_subtitles.gd")

signal exited(completed: bool)

var _run: Run
var _playing := false
var _closing := false
var _destroyed_item := Desk.NO_ITEM

var _desk: Desk
var _manual: FieldManual
var _camera: SeatCamera
var _sounds: DuelSounds
var _beacon: WarningBeacon
var _entity: Unnamable
var _guide := Spotlight.new()
var _subtitles := Subtitles.new()


## The host owns the lobby transition. Its callback receives true when the
## exercise reached the end, or false when the player saved their place.
static func open(host: Node, return_to_lobby: Callable) -> TutorialRoom:
	var scene: PackedScene = load("res://ui/tutorial/tutorial_room.tscn")
	var tutorial: TutorialRoom = scene.instantiate()
	tutorial.exited.connect(return_to_lobby, CONNECT_ONE_SHOT)
	host.add_child(tutorial)
	return tutorial


## True for a saved instruction or a result page that has yet to be dismissed.
static func has_resume() -> bool:
	return _is_checkpoint(Checkpoint.load_next())


static func _is_checkpoint(index: int) -> bool:
	return index >= 0 and index <= Run.LESSONS.size()


func _ready() -> void:
	var saved := Checkpoint.load_next()
	_run = Run.new(saved if _is_checkpoint(saved) else 0)
	Checkpoint.save_next(_run.lesson_index)
	var room_scene: PackedScene = load("res://room/monitoring_room.tscn")
	var room := room_scene.instantiate()
	room.set_script(null)
	room.get_node("Instruments/WagerLobby").free()
	room.get_node("Instruments/TapeArchive").free()
	room.get_node("World/Viewport/LobbyProps").hide()
	room.get_node("World/Viewport/RoomTerminal").hide()
	room.get_node("DuelDirector").free()
	var world := room.get_node("World/Viewport")
	_camera = world.get_node("Camera")
	_camera.position = Vector3(0, 0.67, 1.35)
	_camera.rotation_degrees.x = -23.0
	_camera.fov = 93.0
	_desk = world.get_node("Desk")
	if not _desk.has_node("FieldManual"):
		_desk.add_child(MANUAL.instantiate())
	_manual = _desk.get_node("FieldManual")
	_beacon = world.get_node("WarningBeacon")
	_entity = world.get_node("Unnamable")
	_sounds = room.get_node("DuelSounds")
	add_child(room)

	add_child(_guide)
	_guide.setup(_desk, _camera, world.get_node("Room/Beacon"))
	add_child(_subtitles)
	_subtitles.exit_pressed.connect(_exit)
	_manual.reading_changed.connect(_on_reading_changed)
	_guide.inspected.connect(_inspect)
	_desk.action_chosen.connect(_act)
	_desk.tape_started.connect(_on_tape_started)
	_run.duel.item_destroyed.connect(_record_destroyed)
	_beacon.is_active = _run.duel.is_overloaded

	_restore_desk()
	_prompt()


func _restore_desk() -> void:
	if _run.announces_counts():
		_desk.set_out_round(_run.duel, -1, _run.full_round)
	else:
		_desk.restore_round(_run.duel, _run.full_round, true)


func _prompt() -> void:
	var line := tr(_run.subtitle_key())
	if _run.is_complete():
		_camera.release_focus()
		_subtitles.offer_return(exited.has_connections())
	else:
		if _run.announces_counts():
			line = line % _run.counts()
		_guide.show_target(_run)
	_subtitles.display(line)
	_manual.set_drill_note(line)


func _on_reading_changed(reading: bool) -> void:
	_subtitles.visible = not reading


func _act(action: DuelAction) -> void:
	if not _playing and not _closing and _run.accepts(action):
		_advance()


func _inspect() -> void:
	if not _playing and not _closing:
		_advance()


func _advance() -> void:
	_playing = true
	_guide.clear()
	_subtitles.display("")
	_sounds.play_button_click()
	var duel := _run.duel
	if _run.announces_counts():
		_desk.hide_markings()
		_desk.show_duel(duel, false)
		_sounds.play_tape_rattle()
		await get_tree().create_timer(0.65).timeout
		if _closing:
			return

	var previous_round := duel.round_number
	for action in _run.actions():
		await _play_action(action)
		if _closing:
			return
	_run.lesson_index += 1
	if duel.round_number != previous_round:
		_desk.set_out_round(duel, -1, _run.full_round)
		_sounds.play_deck_clunk()
	if _run.is_complete():
		_sounds.play_result(true)
	# Commit only after the player's action and all scripted replies have played.
	Checkpoint.save_next(_run.lesson_index)
	_playing = false
	_prompt()


func _play_action(action: DuelAction) -> void:
	var duel := _run.duel
	var actor := duel.active_side
	var was_overloaded := duel.is_overloaded
	var sanity_before := [duel.sides[0].sanity, duel.sides[1].sanity]
	var tape := duel.tapes[0]
	_destroyed_item = Desk.NO_ITEM
	_run.perform(action)
	if action.kind == DuelAction.Kind.USE_ITEM:
		_sounds.play_item(action.item)
	elif actor == Desk.ENTITY_SIDE:
		_entity.stare(2.0)
	_camera.release_focus(0.4)

	await _desk.play_action(action, actor, tape, _destroyed_item)
	if _closing:
		return
	_desk.show_duel(duel, false)
	for side in duel.sides.size():
		if duel.sides[side].sanity < sanity_before[side]:
			_sounds.play_hurt(side == Desk.PLAYER_SIDE)
			if side == Desk.ENTITY_SIDE:
				_entity.flinch()
			_camera.add_trauma(0.26)
	if duel.is_overloaded and not was_overloaded:
		_beacon.is_active = true
		_sounds.play_overload_alarm()


func _on_tape_started(tape: Tape, through_speaker: bool, side: int) -> void:
	_sounds.play_tape(tape, through_speaker, side == Desk.PLAYER_SIDE)


func _record_destroyed(_side: int, item: Item.Type) -> void:
	_destroyed_item = item


func _exit() -> void:
	if _closing:
		return
	_closing = true
	if _run.is_complete():
		Checkpoint.clear()
	if not exited.has_connections():
		get_tree().quit()
		return
	exited.emit(_run.is_complete())
	queue_free()
