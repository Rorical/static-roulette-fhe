extends SceneTree
## Plays duels between two HeuristicBots and prints the figures used to
## balance the rules. The same arguments always print the same figures.
##
##   godot --headless --path . --script res://tools/simulate_duels.gd -- [games] [first_seed]

const DEFAULT_GAME_COUNT := 10000
const USAGE := "usage: simulate_duels.gd -- [games] [first_seed]"


func _init() -> void:
	var arguments := Array(OS.get_cmdline_user_args())
	var are_integers := arguments.all(func(argument: String) -> bool: return argument.is_valid_int())
	if arguments.size() > 2 or not are_integers:
		printerr(USAGE)
		quit(2)
		return
	var game_count := int(arguments[0]) if arguments.size() >= 1 else DEFAULT_GAME_COUNT
	var first_seed := int(arguments[1]) if arguments.size() == 2 else 0
	if game_count < 1:
		printerr(USAGE)
		quit(2)
		return

	var item_count := Item.Type.size()
	var first_mover_wins := 0
	var total_rounds := 0
	var draws_per_item := PackedInt32Array()
	var drawer_wins_per_item := PackedInt32Array()
	draws_per_item.resize(item_count)
	drawer_wins_per_item.resize(item_count)

	for game in game_count:
		var duel := Duel.new(first_seed + game)
		var first_mover := duel.active_side
		# The opening items are drawn inside the constructor, before anything
		# can listen for them, so they are read off the desks instead.
		var drawn_by_side := [duel.sides[0].items.duplicate(), duel.sides[1].items.duplicate()]
		duel.item_drawn.connect(
			func(side_index: int, item: Item.Type) -> void: drawn_by_side[side_index].append(item)
		)
		while duel.winner == Duel.NO_WINNER:
			duel.perform(HeuristicBot.choose(duel))

		total_rounds += duel.round_number
		if duel.winner == first_mover:
			first_mover_wins += 1
		for side_index in 2:
			for item: Item.Type in drawn_by_side[side_index]:
				draws_per_item[item] += 1
				if duel.winner == side_index:
					drawer_wins_per_item[item] += 1

	print("games              %d (seeds %d to %d)" % [game_count, first_seed, first_seed + game_count - 1])
	print("first mover wins   %.1f%%" % (100.0 * first_mover_wins / game_count))
	print("rounds per game    %.2f" % (float(total_rounds) / game_count))
	print("")
	print("%-16s %8s  %s" % ["item", "draws", "drawer wins"])
	for item in item_count:
		var win_rate := 100.0 * drawer_wins_per_item[item] / draws_per_item[item]
		print("%-16s %8d  %.1f%%" % [Item.Type.keys()[item].to_lower(), draws_per_item[item], win_rate])
	quit()
