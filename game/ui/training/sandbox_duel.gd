extends Duel
## Each round uses the operator's mix, subject to the normal overload minimum.

var tape_count: int
var contaminated_count: int


func _init(rng_seed: int, total: int, contaminated: int) -> void:
	super(rng_seed, false)
	_rng.seed = rng_seed
	tape_count = clampi(total, FEWEST_TAPES, MOST_TAPES)
	contaminated_count = clampi(contaminated, 1, tape_count - 1)
	active_side = Desk.PLAYER_SIDE
	_start_round()


func restock(item: Item.Type) -> bool:
	var tray := sides[Desk.PLAYER_SIDE].items
	if winner != NO_WINNER or tray.size() >= ITEM_SLOTS:
		return false
	tray.append(item)
	item_drawn.emit(Desk.PLAYER_SIDE, item)
	return true


func _start_round() -> void:
	# Let Duel deal the stock and advance the round before loading the chosen mix.
	super()
	tapes.clear()
	var minimum_dirty := ceili(tape_count / 2.0) if is_overloaded else 1
	var dirty := maxi(contaminated_count, minimum_dirty)
	for index in tape_count:
		tapes.append(Tape.new(Tape.Kind.CONTAMINATED if index < dirty else Tape.Kind.WHITE_NOISE))
	_shuffle_tapes()
