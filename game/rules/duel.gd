class_name Duel
extends RefCounted
## One game between two sides, as rules only: no nodes, no timing, no display.
##
## The side whose turn it is may call `use_item` any number of times and then
## has to call `play_to_speaker` or `play_to_headphones`; `perform` takes any
## of these as a DuelAction. Callers check `can_use_item` first, and the duel
## is over once `winner` is set.
##
## All randomness comes from the seed, so a seed plus the list of actions
## reproduces a game exactly.

## Emitted when a drawn item lands on a side's desk. Draws forfeited because
## the desk is full are not reported.
signal item_drawn(side_index: int, item: Item.Type)
## Emitted when a grapple hook destroys an item on `side_index`'s desk.
signal item_destroyed(side_index: int, item: Item.Type)

const NO_WINNER := -1
const MAX_SANITY := 5
const ITEM_SLOTS := 6
## Overload begins once either side is at or below this sanity.
const OVERLOAD_SANITY := 2
const FEWEST_TAPES := 3
const MOST_TAPES := 8
const FIRST_ROUND_ITEMS := 2
const FEWEST_RESUPPLY_ITEMS := 2
const MOST_RESUPPLY_ITEMS := 3
const MONITOR_LOG_READS := 2

var sides: Array[DuelSide] = [DuelSide.new(), DuelSide.new()]
## The queue in play order; `tapes[0]` is the one in the deck.
var tapes: Array[Tape] = []
var active_side: int
var winner := NO_WINNER
var round_number := 0
## Permanent once triggered: earplugs stop working and later rounds are loaded
## at least half contaminated.
var is_overloaded := false
## The active side turned the amp knob this turn.
var is_amplified := false

var _rng := RandomNumberGenerator.new()


func _init(rng_seed: int, deal_locally := true) -> void:
	if not deal_locally:
		return
	_rng.seed = rng_seed
	active_side = _rng.randi_range(0, 1)
	_start_round()


func can_use_item(item: Item.Type) -> bool:
	var user := sides[active_side]
	var opponent := sides[1 - active_side]
	if winner != NO_WINNER or user.is_jammed or not user.items.has(item):
		return false
	# Uses that could only waste the item are refused instead of allowed.
	match item:
		Item.Type.JAMMER:
			return not opponent.is_jammed
		Item.Type.GRAPPLE_HOOK:
			return not _grapple_targets(opponent).is_empty()
		Item.Type.AMP_KNOB:
			return not is_amplified
		Item.Type.EARPLUGS:
			return not is_overloaded and user.sanity < MAX_SANITY
	return true


func perform(action: DuelAction) -> void:
	match action.kind:
		DuelAction.Kind.USE_ITEM:
			use_item(action.item)
		DuelAction.Kind.PLAY_TO_SPEAKER:
			play_to_speaker()
		DuelAction.Kind.PLAY_TO_HEADPHONES:
			play_to_headphones()


func use_item(item: Item.Type) -> void:
	assert(can_use_item(item))
	var user := sides[active_side]
	var opponent := sides[1 - active_side]
	user.items.erase(item)
	match item:
		Item.Type.OSCILLOSCOPE:
			tapes[0].known_to[active_side] = true
		Item.Type.MONITOR_LOG:
			_read_monitor_log()
		Item.Type.DEGAUSSER:
			tapes.pop_front()
			_draw_item(active_side)
			_start_round_if_out_of_tapes()
		Item.Type.OVERWRITE_HEAD:
			_overwrite_current_tape()
		Item.Type.JAMMER:
			opponent.is_jammed = true
		Item.Type.GRAPPLE_HOOK:
			var targets := _grapple_targets(opponent)
			var target := targets[_rng.randi_range(0, targets.size() - 1)]
			opponent.items.erase(target)
			item_destroyed.emit(1 - active_side, target)
		Item.Type.AMP_KNOB:
			is_amplified = true
		Item.Type.EARPLUGS:
			user.sanity += 1


## Plays the current tape at the opponent. The turn passes either way.
func play_to_speaker() -> void:
	assert(winner == NO_WINNER)
	var tape: Tape = tapes.pop_front()
	if tape.kind == Tape.Kind.CONTAMINATED:
		var is_doubled := is_amplified and not tape.was_overwritten
		_hurt(1 - active_side, 2 if is_doubled else 1)
		var opponent_survived := winner == NO_WINNER
		if is_doubled and opponent_survived:
			_hurt(active_side, 1)
	_finish_play(true)


## Plays the current tape at the active side itself. White noise keeps the turn.
func play_to_headphones() -> void:
	assert(winner == NO_WINNER)
	var tape: Tape = tapes.pop_front()
	var is_contaminated := tape.kind == Tape.Kind.CONTAMINATED
	if is_contaminated:
		_hurt(active_side, 1)
	_finish_play(is_contaminated)


func _finish_play(turn_passes: bool) -> void:
	if winner != NO_WINNER:
		return
	if turn_passes:
		sides[active_side].is_jammed = false
		is_amplified = false
		active_side = 1 - active_side
	_start_round_if_out_of_tapes()


func _hurt(side_index: int, damage: int) -> void:
	var side := sides[side_index]
	side.sanity = maxi(side.sanity - damage, 0)
	if side.sanity <= OVERLOAD_SANITY:
		is_overloaded = true
	if side.sanity == 0:
		winner = 1 - side_index


func _start_round_if_out_of_tapes() -> void:
	if tapes.is_empty():
		_start_round()


func _start_round() -> void:
	round_number += 1
	var tape_count := _rng.randi_range(FEWEST_TAPES, MOST_TAPES)
	var fewest_contaminated := ceili(tape_count / 2.0) if is_overloaded else 1
	# Never the whole queue: a round always holds at least one tape of each kind.
	var contaminated_count := _rng.randi_range(fewest_contaminated, tape_count - 1)
	for index in tape_count:
		var is_contaminated := index < contaminated_count
		tapes.append(Tape.new(Tape.Kind.CONTAMINATED if is_contaminated else Tape.Kind.WHITE_NOISE))
	_shuffle_tapes()

	var items_each := FIRST_ROUND_ITEMS
	if round_number > 1:
		items_each = _rng.randi_range(FEWEST_RESUPPLY_ITEMS, MOST_RESUPPLY_ITEMS)
	for side_index in sides.size():
		for draw in items_each:
			_draw_item(side_index)


## Fisher-Yates on the duel's own generator; Array.shuffle would use the
## global one and break reproducibility.
func _shuffle_tapes() -> void:
	for index in range(tapes.size() - 1, 0, -1):
		var swap_index := _rng.randi_range(0, index)
		var swapped := tapes[index]
		tapes[index] = tapes[swap_index]
		tapes[swap_index] = swapped


func _draw_item(side_index: int) -> void:
	var side := sides[side_index]
	if side.items.size() >= ITEM_SLOTS:
		return
	var pool := Item.Type.values()
	if is_overloaded:
		# Earplugs no longer work, and nobody should draw an item they can never use.
		pool.erase(Item.Type.EARPLUGS)
	var item: Item.Type = pool[_rng.randi_range(0, pool.size() - 1)]
	side.items.append(item)
	item_drawn.emit(side_index, item)


func _read_monitor_log() -> void:
	var unread_tapes: Array[Tape] = []
	for index in range(1, tapes.size()):
		if not tapes[index].known_to[active_side]:
			unread_tapes.append(tapes[index])
	if unread_tapes.is_empty():
		_draw_item(active_side)
		return
	for read in mini(MONITOR_LOG_READS, unread_tapes.size()):
		var tape: Tape = unread_tapes.pop_at(_rng.randi_range(0, unread_tapes.size() - 1))
		tape.known_to[active_side] = true


func _overwrite_current_tape() -> void:
	var tape := tapes[0]
	if tape.kind == Tape.Kind.WHITE_NOISE:
		tape.kind = Tape.Kind.CONTAMINATED
		tape.was_overwritten = true
	# The opponent sees the head being used, so both sides now know the tape
	# is contaminated. Only the user knows whether it was changed.
	tape.known_to = [true, true]


func _grapple_targets(side: DuelSide) -> Array[Item.Type]:
	var targets: Array[Item.Type] = []
	for item in side.items:
		if item != Item.Type.GRAPPLE_HOOK:
			targets.append(item)
	return targets
