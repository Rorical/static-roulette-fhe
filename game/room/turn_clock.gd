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

var deadline: Variant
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
	deadline = null
	turn_open = false
	can_claim = false
	visible = is_pvp
	set_process(is_pvp)
	cutoff_switch.show_for_match(is_pvp)
	_hour_hand.visible = not is_pvp
	_sweep.rotation.z = 0.0 if is_pvp else _rest_angle


func is_claim_available() -> bool:
	return can_claim and turn_open and deadline != null and _remaining_seconds() <= 0.0


func has_time_left() -> bool:
	return turn_open and deadline != null and _remaining_seconds() > 0.0


func _process(_delta: float) -> void:
	var running := turn_open and deadline != null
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
	return maxf(0.0, float(deadline) - Time.get_unix_time_from_system())
