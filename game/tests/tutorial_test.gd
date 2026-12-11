extends "res://tests/test_case.gd"

const Run := preload("res://ui/tutorial/tutorial_run.gd")


func test_every_lesson_resolves_with_the_local_duel_rules() -> void:
	var run := Run.new()
	var used: Array[Item.Type] = []
	var inspections: Array[Run.Target] = []
	var entity_read_a_tape := false
	while not run.is_complete():
		var target := run.target()
		var actions := run.actions()
		if target == Run.Target.ITEM:
			used.append(run.item())
		if target not in [Run.Target.ITEM, Run.Target.SPEAKER, Run.Target.HEADPHONES]:
			inspections.append(target)
			check(not run.accepts(DuelAction.play_to_speaker()), "inspection requires the desk prop")
		else:
			check(run.accepts(actions[0]), "player can choose the prompted action")
			check_equal(run.duel.active_side, Desk.PLAYER_SIDE, "player can act on the prompted turn")
		for action in actions:
			check_equal(run.duel.winner, Duel.NO_WINNER, "duel survives until the final play")
			if action.kind == DuelAction.Kind.USE_ITEM:
				check(run.duel.can_use_item(action.item), "lesson item is available")
				if run.duel.active_side == Desk.ENTITY_SIDE and action.item == Item.Type.OSCILLOSCOPE:
					var tape := run.duel.tapes[0]
					run.perform(action)
					check_equal(tape.known_to, [false, true], "entity scope reading stays private")
					entity_read_a_tape = true
					continue
			run.perform(action)
		run.lesson_index += 1
	check_equal(used.size(), Item.Type.size(), "eight player item lessons")
	for item: Item.Type in Item.Type.values():
		check(used.has(item), "player uses %s" % Item.Type.keys()[item])
	for target in [Run.Target.METER, Run.Target.SPENT, Run.Target.QUEUE, Run.Target.LAMP]:
		check(inspections.has(target), "lesson visits %s" % Run.Target.keys()[target])
	check(entity_read_a_tape, "player saw the entity read the scope")
	check_equal(run.duel.winner, Desk.PLAYER_SIDE, "practice duel has a winner")


func test_confidential_readings_turn_retention_and_overload() -> void:
	var opening := Run.new()
	check(opening.announces_counts(), "opening announces the first load")
	check_equal(opening.counts(), [2, 2], "opening counts match the first load")
	var turn := _lesson("TUT_KEEP_TURN").duel
	check_equal(turn.active_side, Desk.PLAYER_SIDE, "white noise preserves turn in headphones")
	check_equal(turn.sides[0].sanity, 4, "white noise did not hurt")
	check_equal(_lesson("TUT_SCOPE").duel.sides[0].sanity, 5, "earplugs restore one mark")
	check_equal(_lesson("TUT_LOG").duel.tapes[0].known_to, [true, false], "player scope is private")
	var logged := _lesson("TUT_DEGAUSS").duel
	for index in range(1, logged.tapes.size()):
		check_equal(logged.tapes[index].known_to, [true, false], "log results stay private")
	var overwritten := _lesson("TUT_JAMMER").duel.tapes[0]
	check_equal(overwritten.kind, Tape.Kind.CONTAMINATED, "overwrite converts white noise")
	check_equal(overwritten.known_to, [true, true], "new tape type is public")
	check(overwritten.was_overwritten, "overwritten tape cannot be amplified")
	check_equal(Cassette.marking_of(overwritten, true), Cassette.Marking.REWRITTEN,
		"player sees the private overwrite stamp")
	check_equal(Cassette.marking_of(overwritten), Cassette.Marking.CONTAMINATED,
		"spent tray shows only the final type")
	check(_lesson("TUT_JAMMED_PLAY").duel.sides[1].is_jammed, "jammed entity cannot use items")
	check(not _lesson("TUT_GRAPPLE").duel.sides[1].is_jammed, "jam clears when turn passes")
	check_equal(_lesson("TUT_GRAPPLE").duel.sides[1].items.size() - 1,
		_lesson("TUT_AMP").duel.sides[1].items.size(), "hook destroys a visible item")

	var overload := _lesson("TUT_OVERLOAD").duel
	check_equal(overload.sides[0].sanity, 4, "amp recoil costs one")
	check_equal(overload.sides[1].sanity, 1, "amp damages two")
	check(overload.is_overloaded, "overload is triggered by the entity's damage")
	var final_load := _lesson("TUT_OVERLOAD_COUNTS")
	check_equal(final_load.counts(), [1, 2], "overload round announces the correct counts")
	check(final_load.duel.is_overloaded, "overload carries forward")
	check_equal(final_load.duel.active_side, Desk.PLAYER_SIDE, "last white tape retained turn")


func test_each_checkpoint_replays_the_same_deck_and_inventory() -> void:
	var live := Run.new()
	while not live.is_complete():
		check_equal(_snapshot(Run.new(live.lesson_index)), _snapshot(live), "checkpoint %d" % live.lesson_index)
		for action in live.actions():
			live.perform(action)
		live.lesson_index += 1
	check_equal(_snapshot(Run.new(live.lesson_index)), _snapshot(live), "finished checkpoint")


func _lesson(key: String) -> Run:
	for index in Run.LESSONS.size():
		if Run.LESSONS[index][0] == key:
			return Run.new(index)
	assert(false, "unknown lesson")
	return null


func _snapshot(run: Run) -> Array:
	var duel: Duel = run.duel
	var sides := []
	for side in duel.sides:
		sides.append([side.sanity, side.is_jammed, side.items.duplicate()])
	var tapes := []
	for tape: Tape in run.full_round:
		tapes.append([
			tape.kind, tape.known_to.duplicate(), tape.was_overwritten,
			tape.overwrite_known, duel.tapes.has(tape),
		])
	return [duel.round_number, duel.active_side, duel.winner, duel.is_overloaded, duel.is_amplified, sides, tapes]
