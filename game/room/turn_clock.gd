class_name TurnClock
extends PanelContainer
## A digital relay mounted under the room's sweep clock. Its cutoff switch
## only releases when the far seat has run out of time on a settled turn.

signal claim_pressed

const TURN_SECONDS := 180.0
const URGENT_SECONDS := 30.0
const SIGNAL := Color("#8bd8ce")
const URGENT := Color("#ffbd72")
const CUTOFF := Color("#ff865d")

@export var camera: Camera3D
@export var wall_clock: Node3D

var deadline: Variant
var turn_open := false
var can_claim := false

var _lamp := ColorRect.new()
var _line := Label.new()
var _digits := Label.new()
var _cutoff := Button.new()
var _housing := StyleBoxFlat.new()
var _rest_angle: float

@onready var _sweep: Node3D = wall_clock.get_node("MinuteHand")
@onready var _hour_hand: Node3D = wall_clock.get_node("HourHand")


func _ready() -> void:
	_rest_angle = _sweep.rotation.z
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	_housing.bg_color = Color("#171d1c")
	_housing.border_color = Color("#4c5b55")
	add_theme_stylebox_override("panel", _housing)

	var column := VBoxContainer.new()
	column.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(column)
	var header := HBoxContainer.new()
	header.alignment = BoxContainer.ALIGNMENT_CENTER
	header.mouse_filter = Control.MOUSE_FILTER_IGNORE
	column.add_child(header)
	_lamp.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	_lamp.mouse_filter = Control.MOUSE_FILTER_IGNORE
	header.add_child(_lamp)
	_line.text = "PVP_LINE"
	header.add_child(_line)
	_digits.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	column.add_child(_digits)
	_cutoff.text = "PVP_CLAIM_TIMEOUT"
	_cutoff.pressed.connect(func() -> void: claim_pressed.emit())
	_cutoff.add_theme_color_override("font_color", CUTOFF.lightened(0.45))
	for state in ["normal", "hover", "pressed"]:
		var bezel := StyleBoxFlat.new()
		bezel.bg_color = Color("#49291d") if state == "hover" else Color("#34221b")
		bezel.border_color = CUTOFF.darkened(0.5)
		bezel.set_border_width_all(1)
		_cutoff.add_theme_stylebox_override(state, bezel)
	column.add_child(_cutoff)
	get_window().size_changed.connect(_fit_window)
	_fit_window()
	show_for_match(false)


func show_for_match(is_pvp: bool) -> void:
	deadline = null
	turn_open = false
	can_claim = false
	visible = is_pvp
	set_process(is_pvp)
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
	var pulse := 0.7 + 0.3 * sin(Time.get_ticks_msec() * (0.012 if color != SIGNAL else 0.004))
	_lamp.color = color * Color(pulse, pulse, pulse, 1.0)
	_line.text = "PVP_LINE" if running else "PVP_CLOCK_HOLD"
	_line.modulate = SIGNAL
	_digits.modulate = color
	_digits.text = "%02d:%02d" % [floori(seconds / 60.0), seconds % 60] if running else "--:--"
	_cutoff.visible = is_claim_available()
	_sweep.rotation.z = TAU * clampf(remaining / TURN_SECONDS, 0.0, 1.0)

	# Keep the text crisp over the low-resolution world and the switch large
	# enough to tap, while following the clock as the player's gaze moves.
	var screen_size := get_viewport_rect().size
	var is_portrait := screen_size.y > screen_size.x
	var mount_offset := Vector3(1.07, 0.26, 0.045) if is_portrait else Vector3(0.0, -0.19, 0.045)
	var mount := wall_clock.to_global(mount_offset)
	var projected := camera.unproject_position(mount) * screen_size / Vector2(camera.get_viewport().size)
	reset_size()
	position = (projected - Vector2(size.x * 0.5, 0.0)).clamp(Vector2.ZERO, (screen_size - size).max(Vector2.ZERO))


func _remaining_seconds() -> float:
	return maxf(0.0, float(deadline) - Time.get_unix_time_from_system())


func _fit_window() -> void:
	var factor := get_viewport_rect().size.x / maxf(get_window().size.x, 1.0)
	_line.add_theme_font_size_override("font_size", roundi(12 * factor))
	_digits.add_theme_font_size_override("font_size", roundi(24 * factor))
	_cutoff.add_theme_font_size_override("font_size", roundi(16 * factor))
	_cutoff.custom_minimum_size = Vector2(90.0, 44.0) * factor
	_lamp.custom_minimum_size = Vector2(5.0, 5.0) * factor
	custom_minimum_size.x = 92.0 * factor
	_housing.set_border_width_all(ceili(factor))
	_housing.content_margin_left = 5.0 * factor
	_housing.content_margin_right = 5.0 * factor
	_housing.content_margin_top = 3.0 * factor
	_housing.content_margin_bottom = 3.0 * factor
