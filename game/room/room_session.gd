extends Node
## Owns the room's bridge queue, command lock, and inspection focus.

const INDEPENDENT := ["loadLeaderboard", "loadAchievements", "copyInvite"]
const ENTRY_COMMANDS := ["startPve", "enterQueue", "createPrivate", "joinPrivate"]
const DESK_PACKETS := ["match", "state", "clock", "spent", "knowledge", "stake", "payout", "roll", "progress"]
const DeskStations := preload("res://room/desk_stations.gd")
## Desktop canvases render the room at full resolution. A portrait phone canvas is several
## megapixels in layout units, so it keeps the original half-resolution room.
const FULL_RESOLUTION_WORLD_PIXELS := 1_600_000.0

# Fixtures replace these before mounting the main scene.
var dispatch: Callable
var poll: Callable

var _bridge: JavaScriptObject
var _pending := ""
var _origin := ""
var _settling := false
var _stage := ""
var _funded := false
var _wallet_address: Variant
var _following_desk := false
var _terminal_open := false
var _archive_open := false
var _manual_open := false
var _training := false

@onready var _world: SubViewportContainer = $World
@onready var _instruments: CanvasLayer = $Instruments
@onready var _lobby: WagerLobby = $Instruments/WagerLobby
@onready var _director := $DuelDirector
@onready var _terminal := $World/Viewport/RoomTerminal
@onready var _archive := $Instruments/TapeArchive
@onready var _manual := $World/Viewport/Desk/FieldManual
@onready var _stations: DeskStations = $World/Viewport/Desk/Stations


func _ready() -> void:
	TranslationServer.set_locale("zh_CN" if OS.get_locale().to_lower().begins_with("zh") else "en")
	get_window().title = tr("GAME_TITLE")
	if OS.has_feature("web") and not dispatch.is_valid():
		_bridge = JavaScriptBridge.get_interface("staticRoulette")
	if _bridge != null:
		dispatch = _call_bridge
		poll = _poll_bridge

	_lobby.command_requested.connect(_request.bind("lobby"))
	_lobby.desk_changed.connect(_match_changed)
	_lobby.desk_cleared.connect(_clear_desk)
	_lobby.lobby_returned.connect(_leave_desk)
	_lobby.training_requested.connect(_open_training)
	_director.command_requested.connect(_lobby.request_desk_command)
	_director.verdict.connect(_show_result)
	_terminal.bind_view(_world)
	_terminal.bind_bridge(_request.bind("terminal"))
	_terminal.inspection_changed.connect(_terminal_changed)
	_manual.reading_changed.connect(_manual_changed)
	var contract_address := str(dispatch.call("achievementAddress", [])) if dispatch.is_valid() else ""
	_archive.bind_room(_world, _request.bind("archive"), contract_address)
	_archive.inspection_changed.connect(_archive_changed)
	_stations.mount(_instruments, $World/Viewport/Camera, _terminal.inspect.bind(true), _archive.open_collection)
	_archive.cue_changed.connect(_stations.set_unlock)
	_lobby.open_lobby(str(dispatch.call("inviteGameId", [])) if dispatch.is_valid() else "")
	_world.resized.connect(_fit_world_resolution)
	_fit_world_resolution()
	if dispatch.is_valid():
		_terminal.reload_leaderboard()
		_archive.reload_collection()
		_request("resume", [], "boot")
	_refresh_controls()


func _call_bridge(command: String, arguments: Array) -> Variant:
	return _bridge.callv(command, arguments)


func _poll_bridge() -> String:
	return _bridge.poll()


func _process(_delta: float) -> void:
	if _training or not poll.is_valid():
		return
	var packet: String = poll.call()
	while not packet.is_empty():
		var message: Variant = JSON.parse_string(packet)
		if message is Dictionary:
			_receive(message)
		packet = poll.call()


func _request(command: String, arguments: Array, origin: String) -> Variant:
	var independent := command in INDEPENDENT
	var may_recover := command in ["resume", "recoverWalletRequest"]
	var busy := not _pending.is_empty() or _settling or (_lobby.has_wallet_request() and not may_recover)
	if not independent and busy:
		_deliver(_command_error(command, "ERR_BUSY"), origin)
		return null
	if not dispatch.is_valid():
		_deliver(_command_error(command, "ERR_BROWSER"), origin)
		return null
	if not independent:
		_pending = command
		_origin = origin
		if command in ENTRY_COMMANDS or (command == "resume" and origin == "lobby"):
			_following_desk = true
		elif command == "connectWallet":
			_following_desk = origin == "lobby" and arguments == [true]
		_refresh_controls()
	# The board needs its request ID and the clipboard needs the original gesture.
	return dispatch.call(command, arguments)


static func _command_error(command: String, error: String) -> Dictionary:
	return {"type": "error", "command": command, "message": error, "needsFunds": false, "requestId": null}


func _receive(message: Dictionary) -> void:
	var origin := ""
	match message.type:
		"waiting":
			if message.command == _pending or message.command == "settle":
				_stage = message.stage
				if message.command == "settle" and _pending.is_empty():
					_settling = true
		"idle", "error":
			var command: String = message.command
			if command == _pending or command in ["observe", "settle", "recover"]:
				_director.finish_transport(command, message.message if message.type == "error" else "")
			if command == _pending:
				origin = _origin
				_pending = ""
				_origin = ""
				_stage = "" if not _settling else _stage
			elif command in ["observe", "settle", "recover"]:
				_settling = false
				if _pending.is_empty():
					_stage = ""
			elif command in ["invite", "copyInvite"]:
				origin = "lobby"
			elif command == "loadLeaderboard":
				origin = "terminal"
			elif command == "loadAchievements":
				origin = "archive"
		"wallet":
			if _wallet_address != null and message.address != _wallet_address:
				_following_desk = false
			_wallet_address = message.address
			_funded = message.sessionFunded
			if not message.connected:
				_settling = false
		"session":
			_funded = message.funded
		"inviteCopied":
			origin = "lobby"
	_deliver(message, origin)
	_refresh_controls()


func _deliver(message: Dictionary, origin: String) -> void:
	if message.type in ["idle", "error"]:
		if origin == "lobby" or message.command in ["observe", "settle", "recover"]:
			_lobby.receive_message(message)
		elif origin == "terminal":
			_terminal.apply_message(message)
		elif origin == "archive":
			_archive.apply_packet(message)
		if origin == "boot" and message.type == "error":
			_lobby.receive_message(_command_error("boot", message.message))
		return

	if message.type in DESK_PACKETS:
		if not _following_desk:
			return
		if message.type != "match" and _lobby.desk_token_for(message.mode, message.gameId) == -1:
			return
		if message.type == "progress":
			_director.receive_chain_message(message)
			return
		_lobby.receive_message(message)
		_terminal.apply_message(message)
		if message.type in ["state", "clock", "spent", "knowledge"] \
			and _lobby.desk_token_for(message.mode, message.gameId) != -1:
			_director.receive_chain_message(message)
		return

	if message.type in ["queue", "deskReset"] and not _following_desk:
		return
	_lobby.receive_message(message)
	if message.type != "deskReset":
		_terminal.apply_message(message)
	if message.type == "achievementUnlockable":
		_archive.apply_packet(message, _lobby.desk_token_for(message.mode, message.gameId) != -1)
	else:
		_archive.apply_packet(message)


func _match_changed(message: Dictionary, _token: int) -> void:
	_director.receive_chain_message(message)


func _clear_desk() -> void:
	_director.clear_desk()
	_terminal.apply_message({"type": "deskReset"})
	_archive.retire_result()


func _leave_desk() -> void:
	_following_desk = false
	_refresh_controls()


func _show_result(mode: String, game_id: String, won: bool) -> void:
	var token := _lobby.desk_token_for(mode, game_id)
	if token != -1:
		_lobby.show_result(token, won)
		_archive.present_result(mode, game_id)


func _refresh_controls() -> void:
	var busy := not _pending.is_empty() or _settling
	var recovering := _lobby.has_wallet_request()
	var inspecting := _terminal_open or _manual_open or _archive_open or _training
	_terminal.set_wallet_blocked(busy or recovering)
	_archive.set_claim_blocked(busy or recovering)
	_lobby.set_bridge_status(busy, _stage if busy else "", _director.has_transport())
	_director.set_controls(_funded, busy or inspecting or _lobby.desk_blocked())
	_manual.is_enabled = not (_terminal_open or _archive_open or _training)


func _terminal_changed(open: bool) -> void:
	_terminal_open = open
	_sync_inspection()
	_fit_world_resolution()


func _fit_world_resolution() -> void:
	# The terminal close-up renders at full resolution and restores the room's value itself.
	if _terminal_open:
		return
	var pixels := _world.size.x * _world.size.y
	_world.stretch_shrink = 1 if pixels <= FULL_RESOLUTION_WORLD_PIXELS else 2


func _manual_changed(open: bool) -> void:
	_manual_open = open
	_sync_inspection()


func _archive_changed(open: bool) -> void:
	_archive_open = open
	_sync_inspection()


func _sync_inspection() -> void:
	_terminal.set_inspection_enabled(not (_manual_open or _archive_open or _training))
	_archive.visible = not (_terminal_open or _manual_open or _training)
	_lobby.visible = not (_terminal_open or _manual_open or _archive_open or _training)
	_stations.enabled = _lobby.visible
	_refresh_controls()


func _open_training(destination: WagerLobby.TrainingDestination) -> void:
	_training = true
	_world.hide()
	_world.process_mode = Node.PROCESS_MODE_DISABLED
	$DuelSounds.process_mode = Node.PROCESS_MODE_DISABLED
	$Tape.hide()
	_sync_inspection()
	match destination:
		WagerLobby.TrainingDestination.TUTORIAL:
			TutorialRoom.open(self, _return_from_training)
		WagerLobby.TrainingDestination.GALLERY:
			_mount_training(load("res://ui/training/item_gallery.gd").new())
		WagerLobby.TrainingDestination.PRACTICE:
			_mount_training(load("res://ui/training/practice_room.gd").new())


func _mount_training(activity: Node) -> void:
	activity.exited.connect(_return_from_training, CONNECT_ONE_SHOT)
	add_child(activity)


func _return_from_training(_completed := false) -> void:
	_training = false
	_world.process_mode = Node.PROCESS_MODE_INHERIT
	_world.show()
	$DuelSounds.process_mode = Node.PROCESS_MODE_INHERIT
	$Tape.show()
	_lobby.refresh_tutorial()
	_sync_inspection()
