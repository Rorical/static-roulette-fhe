class_name HeuristicBot
extends RefCounted
## Plays whichever side is active by fixed rules of thumb. It exists to run
## the rules in bulk for balancing, so it aims to be plausible, not strong.
##
## It reads only what its own side knows about each tape. One shortcut: it
## counts the true mix of the tapes it has not identified, which gives away
## whether the opponent's overwrite head actually changed a tape.

const NO_ITEM := -1


static func choose(duel: Duel) -> DuelAction:
	var item := _item_worth_using(duel)
	if item != NO_ITEM:
		return DuelAction.use_item(item)
	if _contamination_chance(duel) >= 0.5:
		return DuelAction.play_to_speaker()
	return DuelAction.play_to_headphones()


static func _item_worth_using(duel: Duel) -> int:
	var me := duel.sides[duel.active_side]
	var opponent := duel.sides[1 - duel.active_side]
	var current := duel.tapes[0]
	var knows_current := current.known_to[duel.active_side]
	var contamination_chance := _contamination_chance(duel)

	if duel.can_use_item(Item.Type.EARPLUGS):
		return Item.Type.EARPLUGS
	if duel.can_use_item(Item.Type.GRAPPLE_HOOK):
		return Item.Type.GRAPPLE_HOOK
	if duel.can_use_item(Item.Type.JAMMER) and opponent.items.size() >= 2:
		return Item.Type.JAMMER
	if duel.can_use_item(Item.Type.MONITOR_LOG):
		return Item.Type.MONITOR_LOG
	if not knows_current and duel.can_use_item(Item.Type.OSCILLOSCOPE):
		return Item.Type.OSCILLOSCOPE
	if contamination_chance < 1.0 and duel.can_use_item(Item.Type.OVERWRITE_HEAD):
		return Item.Type.OVERWRITE_HEAD
	if not knows_current and duel.can_use_item(Item.Type.DEGAUSSER):
		return Item.Type.DEGAUSSER

	var amp_would_double := contamination_chance == 1.0 and not current.was_overwritten
	var is_lethal := opponent.sanity <= 2
	# Short of a kill the knob trades one sanity for one extra damage, which
	# only pays when ahead.
	var amp_pays_off := is_lethal or me.sanity > opponent.sanity
	if amp_would_double and amp_pays_off and duel.can_use_item(Item.Type.AMP_KNOB):
		return Item.Type.AMP_KNOB
	return NO_ITEM


## Chance that the current tape is contaminated, as the active side sees it.
static func _contamination_chance(duel: Duel) -> float:
	var current := duel.tapes[0]
	if current.known_to[duel.active_side]:
		return 1.0 if current.kind == Tape.Kind.CONTAMINATED else 0.0
	var unidentified := 0
	var unidentified_contaminated := 0
	for tape in duel.tapes:
		if tape.known_to[duel.active_side]:
			continue
		unidentified += 1
		if tape.kind == Tape.Kind.CONTAMINATED:
			unidentified_contaminated += 1
	return float(unidentified_contaminated) / unidentified
