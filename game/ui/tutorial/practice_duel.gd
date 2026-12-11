extends Duel
## Fixed training stock. Playback, information, damage, and turn passing
## still go through Duel, including its normal round and draw triggers.

const WHITE := Tape.Kind.WHITE_NOISE
const DIRTY := Tape.Kind.CONTAMINATED
const STOCK := [
	{
		"tapes": [DIRTY, DIRTY, WHITE, WHITE],
		"player": [Item.Type.EARPLUGS, Item.Type.OSCILLOSCOPE],
		"entity": [Item.Type.OSCILLOSCOPE, Item.Type.OVERWRITE_HEAD],
	},
	{
		"tapes": [WHITE, DIRTY, WHITE, WHITE],
		"player": [Item.Type.MONITOR_LOG, Item.Type.DEGAUSSER, Item.Type.OVERWRITE_HEAD],
		"entity": [Item.Type.AMP_KNOB, Item.Type.JAMMER],
	},
	{
		"tapes": [DIRTY, WHITE, WHITE],
		"player": [Item.Type.GRAPPLE_HOOK, Item.Type.AMP_KNOB],
		"entity": [Item.Type.OSCILLOSCOPE, Item.Type.DEGAUSSER],
	},
	{
		"tapes": [DIRTY, DIRTY, WHITE],
		"player": [Item.Type.JAMMER, Item.Type.MONITOR_LOG],
		"entity": [Item.Type.OVERWRITE_HEAD, Item.Type.AMP_KNOB],
	},
]


func _init() -> void:
	super(1977)
	active_side = Desk.PLAYER_SIDE


func _start_round() -> void:
	var stock: Dictionary = STOCK[round_number]
	round_number += 1
	for kind: Tape.Kind in stock.tapes:
		tapes.append(Tape.new(kind))
	for item: Item.Type in stock.player:
		_supply(Desk.PLAYER_SIDE, item)
	for item: Item.Type in stock.entity:
		_supply(Desk.ENTITY_SIDE, item)


## The only in-round draw in the exercise comes from the player's degausser.
func _draw_item(side_index: int) -> void:
	_supply(side_index, Item.Type.JAMMER)


func _overwrite_current_tape() -> void:
	super()
	# The exercise lets the player compare their private stamp with the public label.
	if active_side == Desk.PLAYER_SIDE:
		tapes[0].overwrite_known = true


func _supply(side_index: int, item: Item.Type) -> void:
	var items := sides[side_index].items
	if items.size() < ITEM_SLOTS:
		items.append(item)
		item_drawn.emit(side_index, item)
