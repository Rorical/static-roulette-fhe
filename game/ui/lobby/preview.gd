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
var _accepts_input := false
var _desk_token := -1
var _seat := -1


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
	_lobby.desk_changed.connect(_begin)
	_lobby.desk_cleared.connect(_clear_desk)
	_lobby.lobby_returned.connect(_return_to_lobby)
	_bridge.message_received.connect(_receive_packet)
	add_child(_room)
	_bridge.invite_id = invite_id
	add_child(_bridge)
	_desk.action_chosen.connect(_play)
	get_viewport().size_changed.connect(_frame_room)
	_frame_room()


func _frame_room() -> void:
	var portrait := get_viewport().get_visible_rect().size.aspect() < 1.0
	_camera.keep_aspect = Camera3D.KEEP_HEIGHT if portrait else Camera3D.KEEP_WIDTH
	_camera.fov = 84.0 if portrait else 88.0


func _begin(match_info: Dictionary, token: int) -> void:
	_accepts_input = match_info.sessionReady and not match_info.terminal
	_seat = match_info.seat
	if token == _desk_token:
		_desk.show_duel(_duel, _accepts_input and not _playing)
		return
	_desk_token = token
	_duel = Duel.new(0, false)
	if match_info.terminal:
		_desk.show_duel(_duel, false)
		return
	_duel.round_number = 1
	_duel.tapes = [Tape.new(Tape.Kind.CONTAMINATED)]
	_desk.set_out_round(_duel, 1)
	_desk.hide_markings()
	_desk.show_duel(_duel, _accepts_input)


func _play(action: DuelAction) -> void:
	if _playing or not _accepts_input:
		return
	var token := _desk_token
	_playing = true
	_desk.show_duel(_duel, false)
	var through_speaker := action.kind == DuelAction.Kind.PLAY_TO_SPEAKER
	var tape := _duel.tapes.pop_front() as Tape
	await _desk.play_action(action, Desk.PLAYER_SIDE, tape, Desk.NO_ITEM)
	if token != _desk_token:
		return
	_desk.show_duel(_duel, false)
	_bridge.dispatch("play", [through_speaker])


func _receive_packet(message: Dictionary) -> void:
	_lobby.receive_message(message)
	if message.type == "state" and int(message.view.status) == 2:
		var token := _lobby.desk_token_for(message.mode, message.gameId)
		_lobby.show_result(token, int(message.view.winner) == _seat)


func _clear_desk() -> void:
	if _duel != null:
		_desk.show_duel(_duel, false)
	_desk_token = -1
	_accepts_input = false
	_playing = false
	_duel = null


func _return_to_lobby() -> void:
	_bridge.leave_match()
