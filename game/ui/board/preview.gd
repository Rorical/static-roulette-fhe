extends Node
## Preview the terminal inside the monitoring room. Optional command-line flags
## after --: --locale=zh_CN, --empty, --offline, --masked, --roll, --room,
## and --capture=/path/to/output.png for a screenshot after layout and rendering.

const MockBridge := preload("res://ui/board/mock_bridge.gd")

@onready var _terminal := $MonitoringRoom/World/Viewport/RoomTerminal
@onready var _world: SubViewportContainer = $MonitoringRoom/World


func _enter_tree() -> void:
	$MonitoringRoom.set_script(null)
	$MonitoringRoom/DuelDirector.free()
	$MonitoringRoom/Instruments/WagerLobby.free()


func _ready() -> void:
	var args := OS.get_cmdline_user_args()
	var capture_path := ""
	for arg in args:
		if arg.begins_with("--locale="):
			TranslationServer.set_locale(arg.trim_prefix("--locale="))
		elif arg.begins_with("--capture="):
			capture_path = arg.trim_prefix("--capture=")
	# The looping ambience can outlive an automated preview shutdown.
	if DisplayServer.get_name() == "headless" or not capture_path.is_empty():
		for player: AudioStreamPlayer in $MonitoringRoom/DuelSounds.get_children():
			player.stop()
	var bridge := MockBridge.new()
	add_child(bridge)
	bridge.message_received.connect(_terminal.apply_message)
	_terminal.bind_bridge(bridge.request)
	_terminal.bind_view(_world)
	bridge.configure(0 if "--empty" in args else 153, "--offline" not in args, "--masked" not in args)
	_terminal.reload_leaderboard()
	_terminal.inspect("--room" not in args)
	if "--roll" in args:
		_terminal.get_node("Screen/Roll").toggle()
	if not capture_path.is_empty():
		_capture(capture_path)


func _capture(path: String) -> void:
	await get_tree().create_timer(1.0).timeout
	await RenderingServer.frame_post_draw
	var image := get_window().get_texture().get_image()
	var result := image.save_png(path)
	if result != OK:
		push_error("Could not save preview screenshot: " + error_string(result))
	get_tree().quit(result)
