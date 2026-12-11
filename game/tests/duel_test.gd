extends "res://tests/test_case.gd"

const WHITE := Tape.Kind.WHITE_NOISE
const RED := Tape.Kind.CONTAMINATED
const ME := 0
const OPPONENT := 1


## A duel put into a known position: side 0 to act, the given queue, the given desks.
func _duel(
	tape_kinds: Array, my_items: Array = [], opponent_items: Array = [], rng_seed := 1
) -> Duel:
	var duel := Duel.new(rng_seed)
	duel.active_side = ME
	duel.tapes.clear()
	for kind: Tape.Kind in tape_kinds:
		duel.tapes.append(Tape.new(kind))
	duel.sides[ME].items.assign(my_items)
	duel.sides[OPPONENT].items.assign(opponent_items)
	return duel


func test_speaker_with_contaminated_tape_hurts_opponent_and_passes_turn() -> void:
	var duel := _duel([RED, WHITE])
	duel.play_to_speaker()
	check_equal(duel.sides[OPPONENT].sanity, 4, "opponent sanity")
	check_equal(duel.sides[ME].sanity, 5, "own sanity")
	check_equal(duel.active_side, OPPONENT, "active side")


func test_speaker_with_white_noise_only_passes_turn() -> void:
	var duel := _duel([WHITE, RED])
	duel.play_to_speaker()
	check_equal(duel.sides[OPPONENT].sanity, 5, "opponent sanity")
	check_equal(duel.active_side, OPPONENT, "active side")


func test_headphones_with_white_noise_keep_the_turn() -> void:
	var duel := _duel([WHITE, RED])
	duel.play_to_headphones()
	check_equal(duel.sides[ME].sanity, 5, "own sanity")
	check_equal(duel.active_side, ME, "active side")
	check_equal(duel.tapes.size(), 1, "tapes left")


func test_headphones_with_contaminated_tape_hurt_self_and_pass_turn() -> void:
	var duel := _duel([RED, WHITE])
	duel.play_to_headphones()
	check_equal(duel.sides[ME].sanity, 4, "own sanity")
	check_equal(duel.active_side, OPPONENT, "active side")


func test_sanity_reaching_zero_ends_the_duel() -> void:
	var duel := _duel([RED, WHITE])
	duel.sides[OPPONENT].sanity = 1
	duel.play_to_speaker()
	check_equal(duel.winner, ME, "winner")
	check(not duel.can_use_item(Item.Type.OSCILLOSCOPE), "no items after the duel is over")


func test_new_rounds_follow_the_loading_rules() -> void:
	for rng_seed in 300:
		var duel := Duel.new(rng_seed)
		var contaminated := duel.tapes.filter(func(tape: Tape) -> bool: return tape.kind == RED).size()
		check(duel.tapes.size() >= 3 and duel.tapes.size() <= 8, "seed %d: 3 to 8 tapes" % rng_seed)
		check(contaminated >= 1, "seed %d: at least one contaminated tape" % rng_seed)
		check(contaminated < duel.tapes.size(), "seed %d: at least one white noise tape" % rng_seed)
		check_equal(duel.sides[ME].items.size(), 2, "seed %d: first round items" % rng_seed)
		check_equal(duel.sides[OPPONENT].items.size(), 2, "seed %d: first round items" % rng_seed)


func test_emptying_the_queue_starts_a_round_with_two_or_three_items_each() -> void:
	for rng_seed in 100:
		var duel := _duel([WHITE], [], [], rng_seed)
		duel.play_to_headphones()
		var my_items := duel.sides[ME].items.size()
		check_equal(duel.round_number, 2, "round number")
		check(not duel.tapes.is_empty(), "queue is loaded again")
		check(my_items == 2 or my_items == 3, "seed %d: 2 or 3 items, got %d" % [rng_seed, my_items])
		check_equal(duel.sides[OPPONENT].items.size(), my_items, "both sides get the same number")
		check_equal(duel.active_side, ME, "white noise on headphones keeps the turn across rounds")


func test_items_drawn_onto_a_full_desk_are_forfeited() -> void:
	var full_desk := [0, 0, 0, 0, 0, 0]
	var duel := _duel([WHITE], full_desk, full_desk)
	duel.play_to_headphones()
	check_equal(duel.sides[ME].items.size(), 6, "own desk")
	check_equal(duel.sides[OPPONENT].items.size(), 6, "opponent desk")


func test_overload_starts_at_two_sanity_and_loads_at_least_half_contaminated() -> void:
	for rng_seed in 300:
		var duel := _duel([RED], [], [], rng_seed)
		duel.sides[OPPONENT].sanity = 3
		check(not duel.is_overloaded, "not overloaded at 3 sanity")
		duel.play_to_speaker()
		check(duel.is_overloaded, "overloaded at 2 sanity")
		var contaminated := duel.tapes.filter(func(tape: Tape) -> bool: return tape.kind == RED).size()
		check(contaminated * 2 >= duel.tapes.size(), "seed %d: at least half contaminated" % rng_seed)
		check(contaminated < duel.tapes.size(), "seed %d: still one white noise tape" % rng_seed)
		check(not duel.sides[ME].items.has(Item.Type.EARPLUGS), "seed %d: no earplugs drawn" % rng_seed)


func test_oscilloscope_shows_the_current_tape_to_its_user_only() -> void:
	var duel := _duel([RED, WHITE], [Item.Type.OSCILLOSCOPE])
	duel.use_item(Item.Type.OSCILLOSCOPE)
	check_equal(duel.tapes[0].known_to, [true, false], "current tape")
	check_equal(duel.tapes[1].known_to, [false, false], "next tape")
	check(duel.sides[ME].items.is_empty(), "item is used up")


func test_monitor_log_reads_two_future_tapes() -> void:
	var duel := _duel([RED, WHITE, RED, WHITE], [Item.Type.MONITOR_LOG])
	duel.use_item(Item.Type.MONITOR_LOG)
	var read_by_me := duel.tapes.filter(func(tape: Tape) -> bool: return tape.known_to[ME])
	check_equal(read_by_me.size(), 2, "tapes read")
	check(not duel.tapes[0].known_to[ME], "current tape stays unread")
	check(duel.tapes.all(func(tape: Tape) -> bool: return not tape.known_to[OPPONENT]), "opponent learns nothing")


func test_monitor_log_draws_an_item_when_nothing_is_left_to_read() -> void:
	var duel := _duel([RED, WHITE], [Item.Type.MONITOR_LOG, Item.Type.MONITOR_LOG])
	duel.use_item(Item.Type.MONITOR_LOG)
	check(duel.tapes[1].known_to[ME], "the only future tape is read")
	check_equal(duel.sides[ME].items.size(), 1, "first use draws nothing")
	duel.use_item(Item.Type.MONITOR_LOG)
	check_equal(duel.sides[ME].items.size(), 1, "second use is replaced by a drawn item")


func test_degausser_destroys_the_current_tape_and_draws_an_item() -> void:
	var duel := _duel([RED, WHITE], [Item.Type.DEGAUSSER])
	duel.use_item(Item.Type.DEGAUSSER)
	check_equal(duel.tapes.size(), 1, "tapes left")
	check_equal(duel.tapes[0].kind, WHITE, "current tape")
	check_equal(duel.sides[ME].items.size(), 1, "one item drawn")
	check_equal(duel.active_side, ME, "the turn continues")


func test_degaussing_the_last_tape_starts_a_round() -> void:
	var duel := _duel([RED], [Item.Type.DEGAUSSER])
	duel.use_item(Item.Type.DEGAUSSER)
	check_equal(duel.round_number, 2, "round number")
	check_equal(duel.active_side, ME, "the turn continues")


func test_overwrite_head_contaminates_white_noise() -> void:
	var duel := _duel([WHITE, WHITE], [Item.Type.OVERWRITE_HEAD])
	duel.use_item(Item.Type.OVERWRITE_HEAD)
	check_equal(duel.tapes[0].kind, RED, "current tape")
	check_equal(duel.tapes[0].known_to, [true, true], "both sides know it is contaminated")
	duel.play_to_speaker()
	check_equal(duel.sides[OPPONENT].sanity, 4, "opponent sanity")


func test_amp_knob_does_not_double_an_overwritten_tape() -> void:
	var duel := _duel([WHITE, WHITE], [Item.Type.OVERWRITE_HEAD, Item.Type.AMP_KNOB])
	duel.use_item(Item.Type.AMP_KNOB)
	duel.use_item(Item.Type.OVERWRITE_HEAD)
	duel.play_to_speaker()
	check_equal(duel.sides[OPPONENT].sanity, 4, "opponent sanity")
	check_equal(duel.sides[ME].sanity, 5, "no backlash")


func test_amp_knob_doubles_a_tape_the_overwrite_head_left_unchanged() -> void:
	var duel := _duel([RED, WHITE], [Item.Type.OVERWRITE_HEAD, Item.Type.AMP_KNOB])
	duel.use_item(Item.Type.OVERWRITE_HEAD)
	duel.use_item(Item.Type.AMP_KNOB)
	duel.play_to_speaker()
	check_equal(duel.sides[OPPONENT].sanity, 3, "opponent sanity")


func test_amp_knob_doubles_damage_and_backlashes_when_not_lethal() -> void:
	var duel := _duel([RED, WHITE], [Item.Type.AMP_KNOB])
	duel.use_item(Item.Type.AMP_KNOB)
	duel.play_to_speaker()
	check_equal(duel.sides[OPPONENT].sanity, 3, "opponent sanity")
	check_equal(duel.sides[ME].sanity, 4, "own sanity after backlash")
	check(not duel.is_amplified, "amplification ends with the turn")


func test_amp_knob_kill_has_no_backlash() -> void:
	var duel := _duel([RED, WHITE], [Item.Type.AMP_KNOB])
	duel.sides[OPPONENT].sanity = 2
	duel.use_item(Item.Type.AMP_KNOB)
	duel.play_to_speaker()
	check_equal(duel.winner, ME, "winner")
	check_equal(duel.sides[ME].sanity, 5, "own sanity")


func test_amp_knob_backlash_can_lose_the_duel() -> void:
	var duel := _duel([RED, WHITE], [Item.Type.AMP_KNOB])
	duel.sides[ME].sanity = 1
	duel.use_item(Item.Type.AMP_KNOB)
	duel.play_to_speaker()
	check_equal(duel.winner, OPPONENT, "winner")


func test_amp_knob_stays_on_through_a_kept_turn_and_cannot_be_stacked() -> void:
	var duel := _duel([WHITE, RED, WHITE], [Item.Type.AMP_KNOB, Item.Type.AMP_KNOB])
	duel.use_item(Item.Type.AMP_KNOB)
	check(not duel.can_use_item(Item.Type.AMP_KNOB), "second knob is refused")
	duel.play_to_headphones()
	duel.play_to_speaker()
	check_equal(duel.sides[OPPONENT].sanity, 3, "opponent sanity")


func test_jammer_blocks_the_opponents_items_for_one_whole_turn() -> void:
	var duel := _duel([WHITE, WHITE, WHITE, WHITE], [Item.Type.JAMMER], [Item.Type.OSCILLOSCOPE])
	duel.use_item(Item.Type.JAMMER)
	duel.play_to_speaker()
	check(not duel.can_use_item(Item.Type.OSCILLOSCOPE), "jammed at the start of the turn")
	duel.play_to_headphones()
	check(not duel.can_use_item(Item.Type.OSCILLOSCOPE), "still jammed after keeping the turn")
	duel.play_to_speaker()
	duel.play_to_speaker()
	check(duel.can_use_item(Item.Type.OSCILLOSCOPE), "free again on the following turn")


func test_grapple_hook_destroys_an_opponent_item_but_never_a_grapple_hook() -> void:
	var opponent_items := [Item.Type.GRAPPLE_HOOK, Item.Type.EARPLUGS, Item.Type.GRAPPLE_HOOK]
	var duel := _duel([RED, WHITE], [Item.Type.GRAPPLE_HOOK], opponent_items)
	duel.use_item(Item.Type.GRAPPLE_HOOK)
	var expected_left: Array[Item.Type] = [Item.Type.GRAPPLE_HOOK, Item.Type.GRAPPLE_HOOK]
	check_equal(duel.sides[OPPONENT].items, expected_left, "opponent desk")
	check(duel.sides[ME].items.is_empty(), "own hook is used up")


func test_grapple_hook_reports_the_item_it_destroys() -> void:
	var opponent_items := [Item.Type.EARPLUGS, Item.Type.JAMMER]
	var duel := _duel([RED, WHITE], [Item.Type.GRAPPLE_HOOK], opponent_items)
	var destroyed: Array = []
	duel.item_destroyed.connect(func(side_index: int, item: Item.Type) -> void: destroyed.append([side_index, item]))
	duel.use_item(Item.Type.GRAPPLE_HOOK)
	check_equal(destroyed.size(), 1, "reports")
	check_equal(destroyed[0][0], OPPONENT, "side that lost an item")
	check(not duel.sides[OPPONENT].items.has(destroyed[0][1]), "the reported item is the one gone")


func test_grapple_hook_needs_a_target() -> void:
	var duel := _duel([RED, WHITE], [Item.Type.GRAPPLE_HOOK], [Item.Type.GRAPPLE_HOOK])
	check(not duel.can_use_item(Item.Type.GRAPPLE_HOOK), "only hooks on the other desk")


func test_earplugs_restore_one_sanity_up_to_the_maximum() -> void:
	var duel := _duel([RED, WHITE], [Item.Type.EARPLUGS, Item.Type.EARPLUGS])
	check(not duel.can_use_item(Item.Type.EARPLUGS), "refused at full sanity")
	duel.sides[ME].sanity = 4
	duel.use_item(Item.Type.EARPLUGS)
	check_equal(duel.sides[ME].sanity, 5, "own sanity")
	check(not duel.can_use_item(Item.Type.EARPLUGS), "refused again at full sanity")


func test_earplugs_stop_working_once_overloaded() -> void:
	var duel := _duel([RED, WHITE, WHITE], [], [Item.Type.EARPLUGS])
	duel.sides[OPPONENT].sanity = 3
	duel.play_to_speaker()
	check(duel.is_overloaded, "overloaded")
	check(not duel.can_use_item(Item.Type.EARPLUGS), "earplugs refused")


func test_same_seed_and_same_decisions_replay_the_same_duel() -> void:
	var first := _play_out(77)
	var second := _play_out(77)
	check_equal(first, second, "outcome of two runs")


func _play_out(rng_seed: int) -> Array:
	var duel := Duel.new(rng_seed)
	var action_count := 0
	while duel.winner == Duel.NO_WINNER:
		duel.perform(HeuristicBot.choose(duel))
		action_count += 1
	return [duel.winner, duel.round_number, action_count, duel.sides[0].sanity, duel.sides[1].sanity]
