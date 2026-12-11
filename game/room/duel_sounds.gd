class_name DuelSounds
extends Node
## Every sound of a duel. Nothing here is positional: how a tape sounds
## depends on whether it is aimed at the player, not on where it sits.

const TRANSPORT_LOOP := preload("res://audio/transport_loop.wav")
const TURN_RETURN := preload("res://audio/turn_return.wav")
const AMBIENCE := preload("res://audio/ambience.wav")
const WHITE_NOISE := preload("res://audio/white_noise.wav")
const CONTAMINATED := preload("res://audio/contaminated.wav")
const DECK_CLUNK := preload("res://audio/deck_clunk.wav")
const BUTTON_CLICK := preload("res://audio/button_click.wav")
const ITEM_USE := preload("res://audio/item_use.wav")
const TAPE_RATTLE := preload("res://audio/tape_rattle.wav")
const HURT_PLAYER := preload("res://audio/hurt_player.wav")
const HURT_ENTITY := preload("res://audio/hurt_entity.wav")
const OVERLOAD_ALARM := preload("res://audio/overload_alarm.wav")
const DUEL_LOST := preload("res://audio/duel_lost.wav")
const DUEL_WON := preload("res://audio/duel_won.wav")
const ITEM_SOUNDS: Dictionary[Item.Type, AudioStream] = {
	Item.Type.OSCILLOSCOPE: preload("res://audio/scope_blip.wav"),
	Item.Type.MONITOR_LOG: preload("res://audio/page_flip.wav"),
	Item.Type.DEGAUSSER: preload("res://audio/degauss_hum.wav"),
	Item.Type.OVERWRITE_HEAD: ITEM_USE,
	Item.Type.JAMMER: preload("res://audio/jam_burst.wav"),
	Item.Type.GRAPPLE_HOOK: preload("res://audio/hook_throw.wav"),
	Item.Type.AMP_KNOB: preload("res://audio/knob_crank.wav"),
	Item.Type.EARPLUGS: preload("res://audio/earplug_squish.wav"),
}

## A speaker pointed away from the player: duller and quieter.
const AWAY_BUS := &"Away"
## What escapes from headphones on someone else's head: thin and faint.
const LEAK_BUS := &"Leak"

var _transport: AudioStreamPlayer


func _ready() -> void:
	_play(AMBIENCE, -10.0)


## Plays a tape. It is heard in full only when aimed at the player: through
## the player's own headphones, or through the entity's speaker.
func play_tape(tape: Tape, is_through_speaker: bool, is_played_by_player: bool) -> void:
	var stream := CONTAMINATED if tape.kind == Tape.Kind.CONTAMINATED else WHITE_NOISE
	var is_aimed_at_player := is_through_speaker != is_played_by_player
	if is_aimed_at_player:
		_play(stream)
	elif is_through_speaker:
		_play(stream, -6.0, AWAY_BUS)
	else:
		_play(stream, -12.0, LEAK_BUS)


func play_hurt(is_player: bool) -> void:
	_play(HURT_PLAYER if is_player else HURT_ENTITY, -4.0)


func play_result(has_player_won: bool) -> void:
	_play(DUEL_WON if has_player_won else DUEL_LOST)


func play_deck_clunk() -> void:
	_play(DECK_CLUNK, -4.0)


func play_button_click() -> void:
	_play(BUTTON_CLICK)


func play_item(item: Item.Type) -> void:
	_play(ITEM_SOUNDS[item])


func play_tape_rattle() -> void:
	_play(TAPE_RATTLE)


func play_overload_alarm() -> void:
	_play(OVERLOAD_ALARM, -4.0)


func play_relay() -> void:
	_play(BUTTON_CLICK, -10.0)


func play_turn_return() -> void:
	_play(TURN_RETURN, -9.0)


func set_transport(active: bool, from_far_seat: bool) -> void:
	if DisplayServer.get_name() == "headless":
		return
	if not active:
		if _transport:
			_transport.stop()
		return
	if not _transport:
		_transport = AudioStreamPlayer.new()
		_transport.stream = TRANSPORT_LOOP
		add_child(_transport)
	_transport.bus = AWAY_BUS if from_far_seat else &"Master"
	_transport.volume_db = -17.0 if from_far_seat else -21.0
	if not _transport.playing:
		_transport.play()


func stop_duel_effects() -> void:
	for player: AudioStreamPlayer in get_children():
		if player == _transport:
			player.stop()
		elif player.stream != AMBIENCE:
			player.stop()
			player.queue_free()


## Each sound gets its own player so that sounds can overlap. A player frees
## itself when its sound ends; the looping ambience never does.
func _play(stream: AudioStream, volume_db := 0.0, bus := &"Master") -> void:
	if DisplayServer.get_name() == "headless":
		return
	var player := AudioStreamPlayer.new()
	player.stream = stream
	player.volume_db = volume_db
	player.bus = bus
	player.finished.connect(player.queue_free)
	add_child(player)
	player.play()
