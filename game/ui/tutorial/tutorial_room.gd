class_name TutorialRoom
extends Node
## Standalone practice room. Its instance never starts the normal director.

const ROOM := preload("res://room/monitoring_room.tscn")
const MANUAL := preload("res://props/manual/field_manual.tscn")
const Run := preload("res://ui/tutorial/tutorial_run.gd")
const Checkpoint := preload("res://ui/tutorial/tutorial_checkpoint.gd")
const Spotlight := preload("res://ui/tutorial/tutorial_spotlight.gd")
const Subtitles := preload("res://ui/tutorial/tutorial_subtitles.gd")

signal exited(completed: bool)

var _run: Run
var _playing := false
var _closing := false
var _destroyed_item := Desk.NO_ITEM

var _desk: Desk
var _camera: SeatCamera
var _sounds: DuelSounds
var _beacon: WarningBeacon
var _entity: Unnamable
var _intercom := AudioStreamPlayer3D.new()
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


func _ready() -> void:
	var saved := Checkpoint.load_next()
	_run = Run.new(saved if saved < Run.LESSONS.size() else 0)
	var room := ROOM.instantiate()
	room.get_node("DuelDirector").free()
	var world := room.get_node("World/Viewport")
	_camera = world.get_node("Camera")
	_camera.position = Vector3(0, 0.67, 1.35)
	_camera.rotation_degrees.x = -23.0
	_camera.fov = 93.0
	_desk = world.get_node("Desk")
	if not _desk.has_node("FieldManual"):
		_desk.add_child(MANUAL.instantiate())
	_beacon = world.get_node("WarningBeacon")
	_entity = world.get_node("Unnamable")
	_sounds = room.get_node("DuelSounds")
	add_child(room)

	_intercom.stream = preload("res://audio/scope_blip.wav")
	_intercom.pitch_scale = 0.66
	_intercom.volume_db = -6
	_intercom.bus = &"Away"
	(_desk.get_node("Speaker") as Node3D).add_child(_intercom)
	_intercom.position.y = 0.19

	add_child(_guide)
	_guide.setup(_desk, _camera, world.get_node("Room/Beacon"))
	add_child(_subtitles)
	_subtitles.exit_pressed.connect(_exit)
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
		_subtitles.offer_return()
	else:
		if _run.announces_counts():
			line = line % _run.counts()
		_guide.show_target(_run)
	_subtitles.display(line)
	_intercom.play()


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
	Checkpoint.save_next(_run.lesson_index + 1)
	_sounds.play_button_click()
	var duel := _run.duel
	if _run.announces_counts():
		_desk.hide_markings()
		_desk.show_duel(duel, false)
		_sounds.play_tape_rattle()
		await get_tree().create_timer(0.65).timeout

	var previous_round := duel.round_number
	for action in _run.actions():
		await _play_action(action)
	_run.lesson_index += 1
	if duel.round_number != previous_round:
		_desk.set_out_round(duel, -1, _run.full_round)
		_sounds.play_deck_clunk()
	if _run.is_complete():
		_sounds.play_result(true)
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
	if not exited.has_connections():
		get_tree().quit()
		return
	var final_play_accepted := _playing and _run.lesson_index == Run.LESSONS.size() - 1
	exited.emit(_run.is_complete() or final_play_accepted)
	queue_free()
