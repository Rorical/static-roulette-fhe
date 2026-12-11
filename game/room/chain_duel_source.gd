class_name ChainDuelSource
extends RefCounted
## A desk view of a confirmed game. Tape identity follows the original
## round position, even after that tape has moved into the spent tray.

var duel := Duel.new(0, false)
var game_id: String
var round_tapes: Array[Tape] = []
var contaminated_count := 0
var can_act := false


func deal(round_number: int, tape_count: int, announced_count: int) -> void:
	duel.round_number = round_number
	contaminated_count = announced_count
	round_tapes.clear()
	for position in tape_count:
		round_tapes.append(Tape.new(Tape.Kind.UNKNOWN))
	duel.tapes = round_tapes.duplicate()


## Rebuilds the desk from the live queue and the public outcomes in position order.
func restore(view: Dictionary, knowledge: Array, spent: Array) -> void:
	deal(int(view.roundNumber), int(view.tapeCount), int(view.contaminatedCount))
	apply_spent(spent)
	sync(view, knowledge)


func apply_spent(spent: Array) -> void:
	for position in spent.size():
		round_tapes[position].kind = Tape.Kind.CONTAMINATED if spent[position] else Tape.Kind.WHITE_NOISE


## Updates the same Tape objects after event playback so the rack retains
## its cassette assignments.
func sync(view: Dictionary, knowledge: Array) -> void:
	duel.active_side = int(view.activeSide)
	duel.winner = Duel.NO_WINNER if int(view.winner) == 2 else int(view.winner)
	duel.is_overloaded = view.overloaded
	duel.is_amplified = view.amplified
	can_act = int(view.status) == 1 and duel.active_side == Desk.PLAYER_SIDE and int(view.pending) == 0
	duel.tapes = round_tapes.slice(int(view.head))
	for side in duel.sides.size():
		duel.sides[side].sanity = int(view.sanity[side])
		duel.sides[side].is_jammed = view.jammed[side]
		duel.sides[side].items.clear()
		for item: float in view.items[side]:
			duel.sides[side].items.append(int(item) as Item.Type)
		var known_mask := int(view.knownMask[side])
		for position in range(int(view.head), round_tapes.size()):
			round_tapes[position].known_to[side] = (known_mask & (1 << position)) != 0
	apply_knowledge(knowledge, duel.round_number, int(view.roundNumber))


func apply_knowledge(knowledge: Array, action_round: int, snapshot_round: int) -> void:
	if action_round != snapshot_round:
		return
	for read: Dictionary in knowledge:
		var tape := round_tapes[int(read.position)]
		if not tape.known_to[Desk.PLAYER_SIDE]:
			continue
		tape.kind = Tape.Kind.CONTAMINATED if read.contaminated else Tape.Kind.WHITE_NOISE
		if read.overwritten != null:
			tape.overwrite_known = true
			tape.was_overwritten = read.overwritten


func apply_item(item: Item.Type, side: int) -> void:
	duel.sides[side].items.erase(item)
	match item:
		Item.Type.JAMMER:
			duel.sides[1 - side].is_jammed = true
		Item.Type.AMP_KNOB:
			duel.is_amplified = true
		Item.Type.OVERWRITE_HEAD:
			duel.tapes[0].kind = Tape.Kind.CONTAMINATED


func apply_effect(event: Dictionary) -> void:
	var data: Dictionary = event.data
	match event.name:
		"ItemDrawn":
			duel.sides[int(data.side)].items.append(int(data.item) as Item.Type)
		"ItemDestroyed":
			duel.sides[int(data.side)].items.erase(int(data.item) as Item.Type)
		"TapesLearned":
			for position in round_tapes.size():
				if (int(data.positionsMask) & (1 << position)) != 0:
					round_tapes[position].known_to[int(data.side)] = true
		"TapeEjected":
			var ejected := round_tapes[int(data.position)]
			ejected.kind = Tape.Kind.CONTAMINATED if data.contaminated else Tape.Kind.WHITE_NOISE
			duel.tapes.pop_front()
		"SanityChanged":
			duel.sides[int(data.side)].sanity = int(data.sanity)
		"Overloaded":
			duel.is_overloaded = true
		"TurnPassed":
			duel.sides[duel.active_side].is_jammed = false
			duel.is_amplified = false
			duel.active_side = int(data.activeSide)
		"GameFinished":
			duel.winner = int(data.winner)


## Action events open a group. Following events are its effects until the
## next action or deal. The desk can then animate against its pre-move props.
static func group_events(events: Array) -> Array[Array]:
	var groups: Array[Array] = []
	var group: Array = []
	for event: Dictionary in events:
		if event.name in ["GameStarted", "RoundStarted", "ItemUsed", "TapePlayed"]:
			if not group.is_empty():
				groups.append(group)
			group = []
		group.append(event)
	if not group.is_empty():
		groups.append(group)
	return groups
