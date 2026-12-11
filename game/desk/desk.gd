class_name Desk
extends Node3D
## The monitoring desk: everything a duel looks like and every way the player
## can act on it. It shows a Duel and reports what the player picks; it never
## changes the Duel itself.

signal action_chosen(action: DuelAction)
## Emitted the moment a tape starts playing, once it is aimed at its listener.
signal tape_started(tape: Tape, is_through_speaker: bool, side_index: int)

const PLAYER_SIDE := 0
const ENTITY_SIDE := 1
const NO_ITEM := -1
const TAPE_PLAY_SECONDS := 0.9
const HEADPHONES_SECONDS := 0.35
const LAMP_COLOR := Color(1.0, 0.84, 0.62)
const OVERLOAD_LAMP_COLOR := Color(1.0, 0.18, 0.1)
## Between the deck and the queue tray, in the rack's frame.
const RACK_FOCUS := Vector3(0.3, 0.0, 0.0)
## Where on the desk the lamp's light is centred.
const LAMP_AIM := Vector3(-0.1, 0.0, 0.05)
## Where headphones are held up to be seen before they go on, from each
## side's seat: in front of the player's eyes, in front of the entity's mass.
## The entity's offset clears its main eye, which bulges about 0.45 out.
const SHOWING_OFFSETS: Array[Vector3] = [Vector3(0.0, -0.1, -0.3), Vector3(0.0, 0.0, 0.62)]
## Above and behind the player's eyes, out of view: the headphones are on.
const WORN_OFFSET := Vector3(0.0, 0.12, 0.08)

## The prop under the pointer, or null.
var hovered_prop: ClickableProp

## The round whose tapes are on the rack.
var _loaded_round := 0
var _moves: ItemMoves
var _action_token := 0
var _headphone_motion: Tween
var _committed_item: ItemProp
var _pickup: Tween
var _headphone_rest: Array[Transform3D] = []

@onready var _lamp_light: SpotLight3D = $LampLight
## The lamp's light thrown back up off the desk, which is all that lights the
## entity from the front. It takes the lamp's colour.
@onready var _lamp_spill: SpotLight3D = $LampSpill
@onready var _rack: TapeRack = $TapeRack
@onready var _trays: Array[ItemTray] = [$PlayerTray, $EntityTray]
@onready var _meters: Array[SanityMeter] = [$PlayerMeter, $EntityMeter]
@onready var _speaker: SpeakerProp = $Speaker
@onready var _headphones: Array[ClickableProp] = [$PlayerHeadphones, $EntityHeadphones]
## Where each side's head is, for whatever is aimed at them.
@onready var _seats: Array[Marker3D] = [$PlayerSeat, $EntitySeat]


func _ready() -> void:
	# The light hangs inside the lamp's shade, wherever the model puts it.
	_lamp_light.global_position = ($Lamp/LightAnchor as Node3D).global_position
	_lamp_light.look_at(to_global(LAMP_AIM))
	_moves = ItemMoves.new(self, _rack, _speaker, _trays, _seats)
	for headphones in _headphones:
		_headphone_rest.append(headphones.transform)
	_trays[PLAYER_SIDE].item_clicked.connect(
		func(item: Item.Type) -> void: action_chosen.emit(DuelAction.use_item(item))
	)
	_speaker.clicked.connect(
		func() -> void: action_chosen.emit(DuelAction.play_to_speaker())
	)
	_headphones[PLAYER_SIDE].clicked.connect(
		func() -> void: action_chosen.emit(DuelAction.play_to_headphones())
	)
	for tray in _trays:
		tray.prop_hover_changed.connect(_on_prop_hover_changed)
	for prop: ClickableProp in [_speaker] + _headphones:
		prop.hover_changed.connect(_on_prop_hover_changed.bind(prop))


## The human listener's headset is worn as part of the transmission.
func show_remote_listener(is_remote: bool) -> void:
	_headphones[ENTITY_SIDE].visible = not is_remote
	_lamp_spill.shadow_opacity = 0.49 if is_remote else 1.0


## Brings the desk in line with `duel`. With `accepts_input` the player may
## pick an action, which is then reported through `action_chosen`.
func show_duel(duel: Duel, accepts_input: bool) -> void:
	_show_sides(duel, accepts_input)
	# Between rounds the rack still holds the old queue: all of it is spent.
	var no_tapes: Array[Tape] = []
	var queue := duel.tapes if duel.round_number == _loaded_round else no_tapes
	_rack.show_queue(queue, PLAYER_SIDE)


## Where the player's eyes rest while reading the tapes on the rack.
func rack_focus_point() -> Vector3:
	return _rack.to_global(RACK_FOCUS)


## Sets out the tapes of a new round with their markings showing.
func set_out_round(duel: Duel, announced_count := -1, full_round: Array[Tape] = []) -> void:
	_loaded_round = duel.round_number
	_show_sides(duel, false)
	_rack.load_round(duel.tapes if full_round.is_empty() else full_round, announced_count)


func restore_round(duel: Duel, full_round: Array[Tape], rebuild_rack: bool) -> void:
	_loaded_round = duel.round_number
	_show_sides(duel, false, false)
	if rebuild_rack:
		_rack.load_round(full_round, -1, false)
	_rack.show_queue(duel.tapes, PLAYER_SIDE, false)


func refresh_spent_labels() -> void:
	_rack.refresh_spent_labels()


## Turns the tapes set out by `set_out_round` into identical black cassettes.
func hide_markings() -> void:
	_rack.hide_markings()


## Acts out `action`, taken by `side` with `tape` in the deck. Call it after
## the action is applied to the duel but before `show_duel`, while the desk
## still shows the state the action was taken in. `destroyed_item` is what a
## grapple hook took from the opponent, or NO_ITEM.
func play_action(action: DuelAction, side: int, tape: Tape, destroyed_item: int) -> void:
	var token := _action_token
	match action.kind:
		DuelAction.Kind.USE_ITEM:
			var prop := _trays[side].take(action.item)
			if is_instance_valid(_committed_item) and prop == _committed_item:
				_pickup.kill()
				_committed_item = null
			var target: ItemProp = null
			if destroyed_item != NO_ITEM:
				target = _trays[1 - side].take(destroyed_item)
			await _moves.play(prop, side, tape, target)
		DuelAction.Kind.PLAY_TO_SPEAKER:
			await _speaker.aim_at(_seats[1 - side].global_position)
			if token != _action_token:
				return
			await _play_tape(tape, side, _speaker, true)
			if token == _action_token:
				_speaker.return_to_rest()
		DuelAction.Kind.PLAY_TO_HEADPHONES:
			await _play_through_headphones(token, tape, side)



func commit_action(action: DuelAction) -> void:
	if action.kind != DuelAction.Kind.USE_ITEM:
		_rack.commit_play()
		return
	_committed_item = _trays[PLAYER_SIDE].peek(action.item)
	if _committed_item:
		_pickup = create_tween()
		_pickup.tween_property(_committed_item, "position:y", 0.085, 0.22).set_trans(Tween.TRANS_CUBIC)


func release_commitment() -> void:
	_rack.stop_committed_play()
	if _pickup:
		_pickup.kill()
	if is_instance_valid(_committed_item):
		_committed_item.position.y = 0.0
	_committed_item = null


func deck_point() -> Vector3:
	return _rack.deck_point()

func cancel_action() -> void:
	release_commitment()
	_action_token += 1
	_moves.cancel()
	_speaker.reset_motion()
	_rack.reset_motion()
	if _headphone_motion:
		_headphone_motion.kill()
	for side in _headphones.size():
		_headphones[side].transform = _headphone_rest[side]
		_headphones[side].reset_pulse()


func _play_tape(tape: Tape, side: int, through: ClickableProp, is_through_speaker: bool) -> void:
	_rack.play(tape)
	through.play_pulse()
	tape_started.emit(tape, is_through_speaker, side)
	await get_tree().create_timer(TAPE_PLAY_SECONDS).timeout


## The headphones come up to be seen, then go on. The player's pair is held
## square to the camera first, then passes over the head out of view; the
## entity's pair hangs in front of it while the tape plays.
func _play_through_headphones(token: int, tape: Tape, side: int) -> void:
	var headphones := _headphones[side]
	var resting := headphones.global_transform
	var seat := _seats[side].global_position
	var facing := resting.basis if side == ENTITY_SIDE else Basis.IDENTITY
	var showing := Transform3D(facing, seat + SHOWING_OFFSETS[side])
	await _move_prop(headphones, showing)
	if token != _action_token:
		return
	if side == PLAYER_SIDE:
		await _move_prop(headphones, Transform3D(facing, seat + WORN_OFFSET))
		if token != _action_token:
			return
	await _play_tape(tape, side, headphones, false)
	if token != _action_token:
		return
	if side == PLAYER_SIDE:
		await _move_prop(headphones, showing)
	if token == _action_token:
		await _move_prop(headphones, resting)


func _move_prop(prop: Node3D, target: Transform3D) -> void:
	_headphone_motion = create_tween()
	_headphone_motion.tween_property(prop, "global_transform", target, HEADPHONES_SECONDS).set_trans(Tween.TRANS_CUBIC)
	await _headphone_motion.finished


func _show_sides(duel: Duel, accepts_input: bool, animate := true) -> void:
	_lamp_light.light_color = OVERLOAD_LAMP_COLOR if duel.is_overloaded else LAMP_COLOR
	_lamp_spill.light_color = _lamp_light.light_color
	_speaker.is_amplified = duel.is_amplified
	_speaker.is_enabled = accepts_input and duel.active_side == PLAYER_SIDE
	for side_index in duel.sides.size():
		var side := duel.sides[side_index]
		var is_their_turn := duel.active_side == side_index
		var is_players_move := accepts_input and side_index == PLAYER_SIDE and is_their_turn
		_meters[side_index].show_sanity(side.sanity, animate)
		_meters[side_index].show_turn(is_their_turn)
		_headphones[side_index].is_enabled = is_players_move
		_show_tray(duel, side_index, is_players_move, animate)


func _show_tray(duel: Duel, side_index: int, is_players_move: bool, animate: bool) -> void:
	var tray := _trays[side_index]
	var side := duel.sides[side_index]
	var is_their_turn := duel.active_side == side_index
	tray.sync(side.items, animate)
	for slot in side.items.size():
		var can_use := is_their_turn and duel.can_use_item(side.items[slot])
		# An item is dimmed when its owner cannot use it at their next chance.
		var is_dimmed := side.is_jammed or (is_their_turn and not can_use)
		tray.set_state(slot, is_dimmed, is_players_move and can_use)


func _on_prop_hover_changed(is_hovered: bool, prop: ClickableProp) -> void:
	if is_hovered:
		hovered_prop = prop
	elif hovered_prop == prop:
		hovered_prop = null
