extends "res://tests/test_case.gd"

const Catalog := preload("res://ui/training/training_catalog.gd")
const Gallery := preload("res://ui/training/item_gallery.gd")
const Practice := preload("res://ui/training/practice_room.gd")
const TrainingVisit := preload("res://ui/training/training_visit.gd")
const ROOM := preload("res://room/monitoring_room.tscn")


func test_gallery_steps_through_all_models_and_wraps() -> void:
	var gallery := Gallery.new()
	_root().add_child(gallery)
	check_equal(gallery.index, 0, "gallery starts at the oscilloscope")
	var seen := {}
	for index in Catalog.count():
		check_equal(gallery.index, index, "next selects each entry in order")
		check(is_instance_valid(gallery._stage._specimen), "entry %d has a 3D model" % index)
		seen[gallery._nameplate.text] = true
		if index < Catalog.ITEMS.size():
			check_equal(gallery._stage._specimen.scene_file_path,
				ItemLook.MODELS[Catalog.ITEMS[index]].resource_path, "entry uses the desk model")
			check(ResourceLoader.exists(Catalog.illustration_path(index)), "item has a manual render")
		gallery.step(1)
	check_equal(seen.size(), Item.Type.size() + 6, "all item and prop names are distinct")
	check_equal(gallery.index, 0, "next wraps to the beginning")
	gallery.step(-1)
	check_equal(gallery.index, Catalog.count() - 1, "previous wraps to the end")
	gallery.free()


func test_practice_controls_restock_load_and_reset_legal_states() -> void:
	var practice := Practice.new()
	_root().add_child(practice)
	var console := practice._console
	var stocked := practice.duel.sides[Desk.PLAYER_SIDE].items
	for item in Catalog.ITEMS:
		stocked.clear()
		console._stock.item_selected.emit(Catalog.ITEMS.find(item) + 1)
		check_equal(stocked, [item], "restock adds the selected item")
	for count in Duel.ITEM_SLOTS:
		console.restock_requested.emit(Item.Type.OSCILLOSCOPE)
	check_equal(stocked.size(), Duel.ITEM_SLOTS, "restock respects the tray limit")

	console._total.select(Duel.MOST_TAPES - Duel.FEWEST_TAPES)
	console._total.item_selected.emit(console._total.selected)
	console._dirty.select(0)
	console._load.pressed.emit()
	check_equal(practice.duel.tapes.size(), Duel.MOST_TAPES, "load changes the tape count")
	check_equal(_dirty_count(practice.duel), 1, "load selects the contamination count")
	practice.duel.is_overloaded = true
	practice.duel.tapes.resize(1)
	practice.duel.play_to_speaker()
	check_equal(_dirty_count(practice.duel), 4, "overload raises the next round's dirty minimum")
	console._reset.pressed.emit()
	check_equal(practice.duel.tapes.size(), Duel.MOST_TAPES, "reset retains the selected tape count")
	check_equal(_dirty_count(practice.duel), 1, "reset retains the selected mix")
	check_equal(practice.duel.round_number, 1, "reset deals a fresh duel")
	check_equal(practice.duel.active_side, Desk.PLAYER_SIDE, "the player starts after reset")
	check_equal(practice.duel.winner, Duel.NO_WINNER, "reset clears the result")
	check(not practice.duel.is_overloaded, "reset clears overload")
	for side in practice.duel.sides:
		check_equal(side.sanity, Duel.MAX_SANITY, "reset restores sanity")
		check_equal(side.items.size(), Duel.FIRST_ROUND_ITEMS, "reset restores starting tray limit")
	practice.free()


func test_order_cheat_and_reset_during_play() -> void:
	var practice := Practice.new()
	_root().add_child(practice)
	practice._switch.pressed.emit()
	check(practice._console._order.visible, "physical switch shows tape order")
	for tape: Tape in practice.duel.tapes:
		check_equal(tape.known_to, [false, false], "display leaves the bot's knowledge sealed")
	practice._switch.pressed.emit()
	check(not practice._console._order.visible, "switch hides the order again")

	practice._desk.action_chosen.emit(DuelAction.play_to_speaker())
	var previous := practice.duel
	check_equal(previous.active_side, Desk.ENTITY_SIDE, "a speaker play passes to the entity")
	practice._console._reset.pressed.emit()
	check(practice.duel != previous, "reset replaces a duel during playback")
	check_equal(practice.duel.active_side, Desk.PLAYER_SIDE, "the new duel awaits the player")
	check_equal(practice.duel.tapes.size(), 4, "reset restores the full chosen load")
	practice.free()


func test_practice_leaves_during_play_and_restores_the_lobby() -> void:
	var calls: Array[String] = []
	var room := ROOM.instantiate()
	room.dispatch = func(command: String, _args: Array) -> void: calls.append(command)
	_root().add_child(room)
	var lobby: WagerLobby = room.get_node("Instruments/WagerLobby")
	var before := calls.duplicate()
	lobby.training_requested.emit(WagerLobby.TrainingDestination.PRACTICE)
	var practice: Node = room.get_child(-1)
	check(not lobby.visible and not lobby._display.visible, "lobby and its display are hidden during practice")
	check(lobby._display.layer > room.get_node("Tape").layer, "key text is drawn above the VHS effect")
	var live_camera: SeatCamera = room.get_node("World/Viewport/Camera")
	check_equal(practice._camera._landscape_rest, live_camera._landscape_rest, "practice uses the normal seat")
	check_equal(practice._camera._landscape_fov, live_camera._landscape_fov, "practice uses the normal field of view")
	practice._desk.action_chosen.emit(DuelAction.play_to_speaker())
	practice._console.leave_requested.emit()
	var tree := Engine.get_main_loop() as SceneTree
	await tree.process_frame
	await tree.process_frame
	check(not is_instance_valid(practice), "leaving frees the local desk and pending playback")
	check(lobby.visible and room.get_node("World").visible, "lobby and live world return")
	check_equal(calls, before, "training sends no bridge commands")
	room.free()


func test_first_visit_lamp_and_legacy_progress() -> void:
	var path := "user://training_visit_test_%d" % Time.get_ticks_usec()
	var console := LobbyConsole.new()
	_root().add_child(console)
	console.training_key(func() -> void: pass, TrainingVisit.lamp_active(false, path))
	var lamp := console.find_child("TrainingLamp", true, false)
	check(lamp.is_processing(), "first-visit lamp blinks")
	check(not TrainingVisit.lamp_active(true, path), "a saved tutorial counts as prior progress")
	TrainingVisit.mark_visited(path)
	console.clear_face()
	console.training_key(func() -> void: pass, TrainingVisit.lamp_active(false, path))
	lamp = console.find_child("TrainingLamp", true, false)
	check(not lamp.is_processing(), "returning visitors see a steady lamp")
	DirAccess.remove_absolute(path)
	console.free()


func _dirty_count(duel: Duel) -> int:
	return duel.tapes.filter(func(tape: Tape) -> bool: return tape.kind == Tape.Kind.CONTAMINATED).size()


func _root() -> Window:
	return (Engine.get_main_loop() as SceneTree).root
