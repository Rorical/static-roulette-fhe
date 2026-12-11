extends Node
## Opens the real room with a local, replayable achievement bridge.

const ROOM := preload("res://room/monitoring_room.tscn")
const COLLECTION := preload("res://ui/achievements/achievement_collection.tscn")
const MOCK := preload("res://ui/achievements/mock_achievement_bridge.gd")
const MOCK_ADDRESS := "0x0000000000000000000000000000000000000001"

var _bridge := MOCK.new()


func _ready() -> void:
	var options := _preview_options()
	TranslationServer.set_locale(options.get("locale", "en"))
	var room := ROOM.instantiate()
	# Use the room's actual set, lighting and filter without starting a duel.
	room.set_script(null)
	room.get_node("Instruments/WagerLobby").free()
	room.get_node("Instruments/TapeArchive").free()
	room.get_node("DuelDirector").free()
	room.get_node("DuelSounds").free()
	add_child(room)
	var world: SubViewport = room.get_node("World/Viewport")
	world.get_camera_3d().set_process(false)

	add_child(_bridge)
	var owned_ids: Array = []
	match options.get("state", "partial"):
		"partial":
			owned_ids = [1, 2, 6, 8]
		"full":
			owned_ids = range(1, 12)
	_bridge.seed(owned_ids)

	var collection := COLLECTION.instantiate()
	room.get_node("Instruments").add_child(collection)
	collection.mount(
		world, Transform3D(Basis(Vector3.UP, -PI / 2.0), Vector3(2.70, 0.82, -2.39)),
		_bridge.loadAchievements, _bridge.claimAchievement, MOCK_ADDRESS
	)
	_bridge.message.connect(collection.receive_bridge_message)
	if options.get("state", "partial") == "partial":
		_bridge.finish_mock_game(4)
	if not options.has("seated"):
		collection.open_collection()
	if options.has("capture"):
		await get_tree().create_timer(0.5).timeout
		await RenderingServer.frame_post_draw
		var result := get_viewport().get_texture().get_image().save_png(options.capture)
		get_tree().quit(result)


func _unhandled_key_input(event: InputEvent) -> void:
	if event is InputEventKey and event.pressed and not event.echo and event.keycode == KEY_F8:
		_bridge.finish_mock_game(9, MOCK.FIXTURE_GAME, "pvp")
		get_viewport().set_input_as_handled()


func _preview_options() -> Dictionary:
	var options := {}
	for argument in OS.get_cmdline_user_args():
		if argument.begins_with("--"):
			var pair := argument.substr(2).split("=", true, 1)
			options[pair[0]] = pair[1] if pair.size() == 2 else true
	return options
