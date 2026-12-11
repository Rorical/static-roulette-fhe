class_name TurnClock
extends Node3D
## Drives the wall clock and its wired desk cutoff from the chain deadline.

signal claim_pressed

const TURN_SECONDS := 180.0
const URGENT_SECONDS := 30.0
const SIGNAL := Color("#a6dbb3")
const URGENT := Color("#ffca7b")
const CUTOFF := Color("#ff865d")

@export var wall_clock: Node3D
@export var cutoff_switch: TimeoutSwitch

var deadline := 0
var _chain_time := 0
var _synchronized_at := 0
var turn_open := false
var can_claim := false

var _rest_angle: float

@onready var _sweep: Node3D = wall_clock.get_node("MinuteHand")
@onready var _hour_hand: Node3D = wall_clock.get_node("HourHand")
@onready var _digits: Label3D = $Digits
@onready var _display_light: OmniLight3D = $DisplayLight


func _ready() -> void:
	_rest_angle = _sweep.rotation.z
	cutoff_switch.pressed.connect(func() -> void: claim_pressed.emit())
	show_for_match(false)


func show_for_match(is_pvp: bool) -> void:
	deadline = 0
	_chain_time = 0
	revoke_turn()
	visible = is_pvp
	set_process(is_pvp)
	cutoff_switch.show_for_match(is_pvp)
	_hour_hand.visible = not is_pvp
	_sweep.rotation.z = 0.0 if is_pvp else _rest_angle


## Deadline, block time, pending status and actor must come from one state.
func sync_turn(turn_deadline: int, chain_time: int) -> void:
	deadline = turn_deadline
	_chain_time = chain_time
	_synchronized_at = Time.get_ticks_msec()
	turn_open = deadline > 0 and _chain_time > 0


func revoke_turn() -> void:
	turn_open = false
	can_claim = false
	cutoff_switch.update_lamp(false, 0.0)


func is_claim_available() -> bool:
	return can_claim and is_expired()


func is_expired() -> bool:
	return turn_open and _chain_time >= deadline


func has_time_left() -> bool:
	return turn_open and _chain_time < deadline


func _process(_delta: float) -> void:
	var running := turn_open
	var remaining := _remaining_seconds() if running else 0.0
	var seconds := ceili(remaining)
	var color := SIGNAL
	if running and remaining <= URGENT_SECONDS:
		color = CUTOFF if seconds == 0 else URGENT
	var pulse := 0.84 + 0.16 * sin(Time.get_ticks_msec() * (0.012 if color != SIGNAL else 0.004))
	_digits.modulate = color.darkened(1.0 - pulse)
	_digits.text = "%02d:%02d" % [floori(seconds / 60.0), seconds % 60] if running else "--:--"
	_display_light.light_color = color
	_display_light.light_energy = pulse * 0.32
	_sweep.rotation.z = TAU * clampf(remaining / TURN_SECONDS, 0.0, 1.0)
	cutoff_switch.update_lamp(is_claim_available(), pulse)


func _remaining_seconds() -> float:
	if is_expired():
		return 0.0
	# Interpolate the display only. A halted chain cannot open the switch or
	# close a local turn, even after this display reaches its final second.
	var elapsed := (Time.get_ticks_msec() - _synchronized_at) / 1000.0
	return maxf(1.0, float(deadline - _chain_time) - elapsed)
