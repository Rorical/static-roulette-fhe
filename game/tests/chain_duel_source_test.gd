extends "res://tests/test_case.gd"


func test_seat_one_snapshot_uses_near_side_for_the_local_player() -> void:
	var source := ChainDuelSource.new("7", true, 1)
	var snapshot := _view()
	source.restore(snapshot, [
		{"position": 0, "contaminated": false, "overwritten": null},
		{"position": 1, "contaminated": true, "overwritten": true},
	], [])

	var near := source.duel.sides[Desk.PLAYER_SIDE]
	var far := source.duel.sides[Desk.ENTITY_SIDE]
	check_equal(near.sanity, 2, "guest sanity is on the near meter")
	check_equal(far.sanity, 4, "host sanity is on the far meter")
	check_equal(near.items, [Item.Type.OSCILLOSCOPE], "guest inventory is in the near tray")
	check_equal(far.items, [Item.Type.GRAPPLE_HOOK], "host inventory is in the far tray")
	check(near.is_jammed and not far.is_jammed, "guest jam flag follows the near tray")
	check_equal(source.duel.active_side, Desk.PLAYER_SIDE, "chain side 1 is the local turn")
	check(source.can_act, "the guest can act while their turn is open")
	check_equal(source.round_tapes[0].known_to, [false, true], "host-only knowledge stays far")
	check_equal(source.round_tapes[0].kind, Tape.Kind.UNKNOWN, "host-only labels stay hidden")
	check_equal(source.round_tapes[1].known_to, [true, false], "guest knowledge moves near")
	check_equal(source.round_tapes[1].kind, Tape.Kind.CONTAMINATED, "guest private read is applied")
	check(source.round_tapes[1].was_overwritten, "guest's overwrite flag is applied")

	snapshot.pending = 1
	source.sync(snapshot, [])
	check(not source.can_act and not source.has_open_turn, "pending decryption closes input for both seats")
	snapshot.status = 2
	snapshot.pending = 0
	snapshot.winner = 1
	source.sync(snapshot, [])
	check_equal(source.duel.winner, Desk.PLAYER_SIDE, "guest winner becomes the near-seat verdict")
	check(not source.can_act, "a finished game closes input")


func test_seat_one_replays_host_actions_from_the_far_side() -> void:
	var source := ChainDuelSource.new("7", true, 1)
	source.deal(1, 2, 1)
	source.apply_effect({"name": "GameStarted", "data": {"firstSide": 0}})
	var actor := source.desk_side(0)
	check_equal(actor, Desk.ENTITY_SIDE, "host actions animate from the far side")
	check_equal(source.duel.active_side, actor, "host starts on the far side")
	source.apply_effect({"name": "ItemDrawn", "data": {"side": 0, "item": Item.Type.GRAPPLE_HOOK}})
	source.apply_effect({"name": "ItemDrawn", "data": {"side": 1, "item": Item.Type.AMP_KNOB}})
	source.apply_item(Item.Type.GRAPPLE_HOOK, actor)
	source.apply_effect({"name": "ItemDestroyed", "data": {"side": 1, "item": Item.Type.AMP_KNOB}})
	check(source.duel.sides[actor].items.is_empty(), "far grapple leaves the host tray")
	check(source.duel.sides[1 - actor].items.is_empty(), "far grapple removes the near amp")
	source.apply_item(Item.Type.JAMMER, actor)
	check(source.duel.sides[Desk.PLAYER_SIDE].is_jammed, "far jammer targets the near tray")
	source.apply_effect({"name": "TapesLearned", "data": {"side": 1, "positionsMask": 1}})
	check_equal(source.round_tapes[0].known_to, [true, false], "guest learn event marks the near seat")
	source.apply_effect({"name": "SanityChanged", "data": {"side": 1, "sanity": 1}})
	check_equal(source.duel.sides[Desk.PLAYER_SIDE].sanity, 1, "host hit moves the near needle")
	source.apply_effect({"name": "TurnPassed", "data": {"activeSide": 1}})
	check_equal(source.duel.active_side, Desk.PLAYER_SIDE, "host passes to the near seat")
	source.apply_effect({"name": "GameFinished", "data": {"winner": 0}})
	check_equal(source.duel.winner, Desk.ENTITY_SIDE, "host winner becomes the far-seat verdict")


func test_seat_zero_and_pve_keep_chain_order() -> void:
	for source: ChainDuelSource in [ChainDuelSource.new("7", true, 0), ChainDuelSource.new("7", false, 1)]:
		source.restore(_view(), [], [])
		check_equal(source.duel.active_side, Desk.ENTITY_SIDE, "chain side 1 stays far")
		check_equal(source.duel.sides[Desk.PLAYER_SIDE].sanity, 4, "chain side 0 stays near")
		check_equal(source.duel.winner, Duel.NO_WINNER, "the chain's no-winner sentinel stays neutral")
		check(not source.can_act and source.has_open_turn, "an open opponent turn allows no local action")


func test_same_round_snapshot_keeps_the_rack_tape_identities() -> void:
	var source := ChainDuelSource.new("7", true, 1)
	var snapshot := _view()
	source.restore(snapshot, [], [])
	var original_head := source.round_tapes[0]
	var next_tape := source.round_tapes[1]
	snapshot.head = 1
	source.restore(snapshot, [], [true])
	check_equal(source.round_tapes[0], original_head, "spent cassette retains its tape")
	check_equal(original_head.kind, Tape.Kind.CONTAMINATED, "spent label is restored")
	check_equal(source.duel.tapes[0], next_tape, "next tape retains its cassette")


func _view() -> Dictionary:
	return {
		"status": 1, "winner": 2, "activeSide": 1, "roundNumber": 1,
		"overloaded": false, "amplified": false, "sanity": [4, 2], "jammed": [false, true],
		"items": [[Item.Type.GRAPPLE_HOOK], [Item.Type.OSCILLOSCOPE]],
		"tapeCount": 2, "contaminatedCount": 1, "head": 0, "knownMask": [1, 2], "pending": 0,
	}
