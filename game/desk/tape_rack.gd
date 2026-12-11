class_name TapeRack
extends Node3D
## The deck and the two trays beside it. A round's tapes lie in the queue
## tray in play order, the one about to play sits in the deck, and played
## tapes move to the spent tray with their labels showing.

const CASSETTE_SCENE := preload("res://desk/cassette.tscn")
const LID_OPEN_ANGLE := deg_to_rad(-75.0)
const LID_SECONDS := 0.18
const KEY_TRAVEL := 0.007
## Left of the deck, on the user's side of it, where an oscilloscope is
## clipped on. In the rack's frame, for the player; the entity's is mirrored.
const PROBE_POINT := Vector3(-0.3, 0.0, 0.12)

var _cassettes: Dictionary[Tape, Cassette] = {}
var _spent_cassettes: Dictionary[Tape, Cassette] = {}
## The queue cell each tape of the round was dealt into. It keeps that cell
## until it is played, so the cells read as the play order.
var _home_cells: Dictionary[Tape, int] = {}
var _spent_count := 0
var _tape_in_deck: Tape
var _committed_tape: Tape
var _lid_motion: Tween
var _key_motion: Dictionary[Node3D, Tween] = {}
var _key_rest: Dictionary[Node3D, float] = {}

@onready var _deck: Node3D = $Deck
@onready var _deck_slot: Node3D = $Deck/TapeSlot
@onready var _lid: Node3D = $Deck/LidHinge
@onready var _queue_tray: Node3D = $QueueTray
@onready var _spent_tray: Node3D = $SpentTray
@onready var _cassette_parent: Node3D = $Cassettes


## Deals a new queue into the tray with its labels showing. The labels are
## sorted by kind, so they tell how many of each there are and nothing about
## the order.
func load_round(tapes: Array[Tape], contaminated_count := -1, reveal := true) -> void:
	stop_committed_play()
	for cassette in _cassette_parent.get_children():
		cassette.queue_free()
	_cassettes.clear()
	_spent_cassettes.clear()
	_home_cells.clear()
	_spent_count = 0
	_tape_in_deck = null

	var white_noise_count := tapes.size() - contaminated_count
	if contaminated_count < 0:
		white_noise_count = tapes.filter(func(tape: Tape) -> bool: return tape.kind == Tape.Kind.WHITE_NOISE).size()
	for index in tapes.size():
		var cassette: Cassette = CASSETTE_SCENE.instantiate()
		_cassette_parent.add_child(cassette)
		cassette.position = _cell_position(_queue_tray, index)
		var is_white_noise := index < white_noise_count
		if reveal:
			cassette.show_marking(Cassette.Marking.WHITE_NOISE if is_white_noise else Cassette.Marking.CONTAMINATED)
		_cassettes[tapes[index]] = cassette
		_home_cells[tapes[index]] = index


func hide_markings() -> void:
	for cassette: Cassette in _cassettes.values():
		cassette.show_marking(Cassette.Marking.BLANK)
		cassette.play_hop()


## Moves every cassette to where its tape now is. A tape still in the queue
## shows its label only if `viewer` has learned what it is.
func show_queue(tapes: Array[Tape], viewer: int, animate := true) -> void:
	var next_in_deck: Tape = null if tapes.is_empty() else tapes[0]
	if next_in_deck != _tape_in_deck:
		if animate:
			_cycle_lid()
		_tape_in_deck = next_in_deck

	for tape: Tape in _cassettes.keys():
		if tapes.has(tape):
			continue
		var spent_cassette := _cassettes[tape]
		spent_cassette.show_marking(Cassette.marking_of(tape))
		spent_cassette.set_spinning(false)
		_place(spent_cassette, _cell_position(_spent_tray, _spent_count), animate)
		_spent_count += 1
		_cassettes.erase(tape)
		_spent_cassettes[tape] = spent_cassette

	for index in tapes.size():
		var tape := tapes[index]
		var cassette := _cassettes[tape]
		var target := _to_rack(_deck_slot) if index == 0 else _cell_position(_queue_tray, _home_cells[tape])
		_place(cassette, target, animate)
		var marking := Cassette.marking_of(tape, true) if tape.known_to[viewer] else Cassette.Marking.BLANK
		# A tape the viewer has just learned about jumps, so the change is seen.
		if animate and cassette.marking == Cassette.Marking.BLANK and marking != Cassette.Marking.BLANK:
			cassette.play_hop(0.05)
		cassette.show_marking(marking)


func refresh_spent_labels() -> void:
	for tape: Tape in _spent_cassettes:
		_spent_cassettes[tape].show_marking(Cassette.marking_of(tape))


func _place(cassette: Cassette, location: Vector3, animate: bool) -> void:
	if animate:
		cassette.slide_to(location)
	else:
		cassette.position = location


## The tape is already loaded at turn start. Engage the transport without
## touching the cassette marking or spending the tape.
func commit_play() -> void:
	if _tape_in_deck == null:
		return
	press_key(&"KeyPlay")
	_committed_tape = _tape_in_deck
	_cassettes[_committed_tape].set_spinning(true)


func stop_committed_play() -> void:
	if _cassettes.has(_committed_tape):
		_cassettes[_committed_tape].set_spinning(false)
	_committed_tape = null


## Presses play: shows what the tape is and spins its reels.
func play(tape: Tape) -> void:
	if _committed_tape == tape:
		_committed_tape = null
	else:
		press_key(&"KeyPlay")
	var cassette := _cassettes[tape]
	cassette.show_marking(Cassette.marking_of(tape))
	cassette.set_spinning(true)


## Throws the tape up out of the deck with its label showing, as a degausser
## does. `show_queue` then sends it on to the spent tray.
func eject(tape: Tape) -> void:
	press_key(&"KeyEject")
	var cassette := _cassettes[tape]
	cassette.show_marking(Cassette.marking_of(tape))
	cassette.play_hop(0.12)


func press_key(key_name: StringName) -> void:
	var key: Node3D = _deck.get_node(NodePath(key_name))
	if _key_motion.has(key):
		_key_motion[key].kill()
	else:
		_key_rest[key] = key.position.y
	var rest_y := _key_rest[key]
	var tween := create_tween()
	_key_motion[key] = tween
	tween.tween_property(key, "position:y", rest_y - KEY_TRAVEL, 0.06)
	tween.tween_interval(0.2)
	tween.tween_property(key, "position:y", rest_y, 0.1)


func reset_motion() -> void:
	if _lid_motion:
		_lid_motion.kill()
	_lid.rotation.x = 0.0
	for key in _key_motion:
		_key_motion[key].kill()
		key.position.y = _key_rest[key]


## A point just above the tape in the deck, in world space.
func deck_point() -> Vector3:
	return _deck_slot.global_position


func probe_point(side: int) -> Vector3:
	var point := PROBE_POINT if side == Desk.PLAYER_SIDE else PROBE_POINT * Vector3(1, 1, -1)
	return to_global(point)


## Opens the lid while one tape slides out and the next slides in.
func _cycle_lid() -> void:
	if _lid_motion:
		_lid_motion.kill()
	_lid_motion = create_tween()
	_lid_motion.tween_property(_lid, "rotation:x", LID_OPEN_ANGLE, LID_SECONDS).set_trans(Tween.TRANS_CUBIC)
	_lid_motion.tween_interval(Cassette.SLIDE_SECONDS + 0.1)
	_lid_motion.tween_property(_lid, "rotation:x", 0.0, LID_SECONDS).set_trans(Tween.TRANS_BOUNCE).set_ease(Tween.EASE_OUT)


func _cell_position(tray: Node3D, cell: int) -> Vector3:
	return _to_rack(tray.get_node("Cell%d" % cell))


func _to_rack(marker: Node3D) -> Vector3:
	return to_local(marker.global_position)
