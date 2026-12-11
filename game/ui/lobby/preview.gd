extends Node
## One-tape mock bout using the actual room, desk interactions and tape animation.

const ROOM := preload("res://room/monitoring_room.tscn")
const LOBBY := preload("res://ui/lobby/lobby.tscn")
const PROPS := preload("res://ui/lobby/lobby_props.tscn")
const MockBridge := preload("res://ui/lobby/mock_bridge.gd")

var _room: Node
var _camera: SeatCamera
var _desk: Desk
var _lobby: WagerLobby
var _bridge := MockBridge.new()
var _duel: Duel
var _playing := false


func _ready() -> void:
	var invite_id := ""
	for argument in OS.get_cmdline_user_args():
		if argument.begins_with("--locale="):
			TranslationServer.set_locale(argument.trim_prefix("--locale="))
		elif argument.begins_with("--invite="):
			invite_id = argument.trim_prefix("--invite=")
	_room = ROOM.instantiate()
	_room.get_node("DuelDirector").free()
	if DisplayServer.get_name() == "headless":
		_room.get_node("DuelSounds").free()
	var world := _room.get_node("World/Viewport")
	_camera = world.get_node("Camera")
	_desk = world.get_node("Desk")
	var props: LobbyProps = PROPS.instantiate()
	world.add_child(props)
	_lobby = LOBBY.instantiate()
	_lobby.props = props
	_room.get_node("Instruments").add_child(_lobby)

	_lobby.command_requested.connect(_bridge.dispatch)
	_lobby.match_started.connect(_begin)
	_lobby.lobby_returned.connect(_return_to_lobby)
	_bridge.message_received.connect(_lobby.receive_message)
	_bridge.duel_finished.connect(_lobby.show_result)
	add_child(_room)
	add_child(_bridge)
	_desk.action_chosen.connect(_play)
	get_viewport().size_changed.connect(_frame_room)
	_frame_room()
	_lobby.open_lobby(invite_id)


func _frame_room() -> void:
	var portrait := get_viewport().get_visible_rect().size.aspect() < 1.0
	_camera.keep_aspect = Camera3D.KEEP_HEIGHT if portrait else Camera3D.KEEP_WIDTH
	_camera.fov = 84.0 if portrait else 88.0


func _begin(_match_info: Dictionary) -> void:
	_duel = Duel.new(0, false)
	_duel.round_number = 1
	_duel.tapes = [Tape.new(Tape.Kind.CONTAMINATED)]
	_desk.set_out_round(_duel, 1)
	_desk.hide_markings()
	_desk.show_duel(_duel, true)


func _play(action: DuelAction) -> void:
	if _playing or _duel == null:
		return
	_playing = true
	_desk.show_duel(_duel, false)
	var through_speaker := action.kind == DuelAction.Kind.PLAY_TO_SPEAKER
	var tape := _duel.tapes.pop_front() as Tape
	await _desk.play_action(action, Desk.PLAYER_SIDE, tape, Desk.NO_ITEM)
	_desk.show_duel(_duel, false)
	_bridge.dispatch("play", [through_speaker])


func _return_to_lobby() -> void:
	_bridge.leave_match()
	_playing = false
	_duel = null
