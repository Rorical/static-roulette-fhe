extends RefCounted
## Strip the live session before any node can bind the bridge or start a director.


static func instantiate() -> Node:
	var scene: PackedScene = load("res://room/monitoring_room.tscn")
	var room := scene.instantiate()
	room.set_script(null)
	var world: SubViewport = room.get_node("World/Viewport")
	world.own_world_3d = true
	room.get_node("Instruments/WagerLobby").free()
	room.get_node("Instruments/TapeArchive").free()
	room.get_node("DuelDirector").free()
	room.get_node("World/Viewport/LobbyProps").hide()
	room.get_node("World/Viewport/RoomTerminal").hide()
	return room
