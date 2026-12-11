extends RefCounted
## The single script for both live play and deterministic checkpoint replay.
## A row gives the subtitle, the prop (also the player action for action rows),
## and any entity replies to play after the player's gesture.

enum Target { SPEAKER, HEADPHONES, QUEUE, METER, SPENT, LAMP, ITEM }

const PracticeDuel := preload("res://ui/tutorial/practice_duel.gd")
const LESSONS := [
	["TUT_SPEAKER", Target.SPEAKER, [Target.SPEAKER]],
	["TUT_HEADPHONES", Target.HEADPHONES],
	["TUT_KEEP_TURN", Target.SPEAKER],
	["TUT_COUNTS", Target.QUEUE, [Target.ITEM, Item.Type.OSCILLOSCOPE], [Target.SPEAKER]],
	["TUT_METER", Target.METER],
	["TUT_SPENT", Target.SPENT],
	["TUT_OVERLOAD_MARK", Target.METER],
	["TUT_EARPLUGS", Target.ITEM, Item.Type.EARPLUGS],
	["TUT_SCOPE", Target.ITEM, Item.Type.OSCILLOSCOPE],
	["TUT_LOG", Target.ITEM, Item.Type.MONITOR_LOG],
	["TUT_DEGAUSS", Target.ITEM, Item.Type.DEGAUSSER],
	["TUT_OVERWRITE", Target.ITEM, Item.Type.OVERWRITE_HEAD],
	["TUT_JAMMER", Target.ITEM, Item.Type.JAMMER],
	["TUT_JAMMED_PLAY", Target.SPEAKER, [Target.SPEAKER]],
	["TUT_COUNTS", Target.QUEUE],
	["TUT_GRAPPLE", Target.ITEM, Item.Type.GRAPPLE_HOOK],
	["TUT_AMP", Target.ITEM, Item.Type.AMP_KNOB],
	["TUT_AMP_PLAY", Target.SPEAKER],
	["TUT_OVERLOAD", Target.LAMP, [Target.SPEAKER]],
	["TUT_SAFE_PLAY", Target.HEADPHONES],
	["TUT_OVERLOAD_COUNTS", Target.QUEUE],
	["TUT_FINISH", Target.SPEAKER],
]

var duel: Duel = PracticeDuel.new()
var full_round: Array[Tape] = duel.tapes.duplicate()
var lesson_index := 0


func _init(checkpoint := 0) -> void:
	for _index in clampi(checkpoint, 0, LESSONS.size()):
		for action in actions():
			perform(action)
		lesson_index += 1


func is_complete() -> bool:
	return lesson_index == LESSONS.size()


func subtitle_key() -> String:
	return "TUT_DONE" if is_complete() else LESSONS[lesson_index][0]


func target() -> Target:
	return LESSONS[lesson_index][1]


func item() -> Item.Type:
	return LESSONS[lesson_index][2]


func announces_counts() -> bool:
	return not is_complete() and (lesson_index == 0 or target() == Target.QUEUE)


func accepts(action: DuelAction) -> bool:
	if is_complete():
		return false
	var expected := _action(target(), item() if target() == Target.ITEM else 0)
	return expected != null and action.kind == expected.kind and (
		action.kind != DuelAction.Kind.USE_ITEM or action.item == expected.item
	)


func counts() -> Array[int]:
	var white := 0
	for tape in full_round:
		if tape.kind == Tape.Kind.WHITE_NOISE:
			white += 1
	return [white, full_round.size() - white]


func actions() -> Array[DuelAction]:
	var sequence: Array[DuelAction] = []
	var player_action := _action(target(), item() if target() == Target.ITEM else 0)
	if player_action != null:
		sequence.append(player_action)
	var reply_start := 3 if target() == Target.ITEM else 2
	var lesson: Array = LESSONS[lesson_index]
	for reply: Array in lesson.slice(reply_start):
		sequence.append(_action(reply[0], reply[1] if reply.size() > 1 else 0))
	return sequence


func perform(action: DuelAction) -> void:
	var previous_round := duel.round_number
	duel.perform(action)
	if duel.round_number != previous_round:
		full_round = duel.tapes.duplicate()


static func _action(action_target: Target, item_type: Item.Type) -> DuelAction:
	match action_target:
		Target.SPEAKER:
			return DuelAction.play_to_speaker()
		Target.HEADPHONES:
			return DuelAction.play_to_headphones()
		Target.ITEM:
			return DuelAction.use_item(item_type)
	return null
