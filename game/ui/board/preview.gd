extends Node
## Preview the terminal inside the monitoring room. Optional command-line flags
## after --: --locale=zh_CN, --empty, --offline, --masked, --roll, --room,
## and --capture=/path/to/output.png for a screenshot after layout and rendering.

const MockBridge := preload("res://ui/board/mock_bridge.gd")

@onready var _terminal := $MonitoringRoom/World/Viewport/RoomTerminal
@onready var _world: SubViewportContainer = $MonitoringRoom/World


func _ready() -> void:
	# The ambience loops indefinitely and can outlive a headless renderer shutdown.
	if DisplayServer.get_name() == "headless":
		for player: AudioStreamPlayer in $MonitoringRoom/DuelSounds.get_children():
			player.stop()
	var args := OS.get_cmdline_user_args()
	var capture_path := ""
	for arg in args:
		if arg.begins_with("--locale="):
			TranslationServer.set_locale(arg.trim_prefix("--locale="))
		elif arg.begins_with("--capture="):
			capture_path = arg.trim_prefix("--capture=")
	var bridge := MockBridge.new()
	add_child(bridge)
	bridge.message_received.connect(_terminal.apply_message)
	bridge.command_failed.connect(_terminal.command_failed)
	_terminal.command_requested.connect(bridge.request)
	_terminal.bind_view(_world)
	bridge.configure(0 if "--empty" in args else 153, "--offline" not in args, "--masked" not in args)
	_terminal.reload_leaderboard()
	_terminal.inspect("--room" not in args)
	if "--roll" in args:
		_terminal.get_node("Screen/Roll").show()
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
