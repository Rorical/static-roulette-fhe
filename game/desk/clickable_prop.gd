class_name ClickableProp
extends Area3D
## A desk object the player can point at and click. Expects a child Node3D
## named "Look" holding everything visible.

signal clicked
signal hover_changed(is_hovered: bool)

const HOVER_LIFT := 0.015

## Shown next to the prop while the pointer is over it.
@export var tag_text := ""

## Whether a click does anything. A disabled prop can still be pointed at.
var is_enabled := false: set = set_enabled
var is_hovered := false
var _pulse: Tween

@onready var _look: Node3D = $Look


func _ready() -> void:
	mouse_entered.connect(_set_hovered.bind(true))
	mouse_exited.connect(_set_hovered.bind(false))
	input_event.connect(_on_input_event)


func _exit_tree() -> void:
	# Whoever tracks the hovered prop must not be left holding a freed one.
	if is_hovered:
		_set_hovered(false)


func set_enabled(value: bool) -> void:
	is_enabled = value
	_refresh_look()


## Swells and settles, to show that this prop is being operated.
func play_pulse() -> void:
	if _pulse:
		_pulse.kill()
	_pulse = create_tween()
	_pulse.tween_property(_look, "scale", Vector3.ONE * 1.12, 0.1)
	_pulse.tween_property(_look, "scale", Vector3.ONE, 0.35)


func reset_pulse() -> void:
	if _pulse:
		_pulse.kill()
	_look.scale = Vector3.ONE


func _set_hovered(value: bool) -> void:
	is_hovered = value
	_refresh_look()
	hover_changed.emit(value)


func _refresh_look() -> void:
	var is_raised := is_hovered and is_enabled
	_look.position.y = HOVER_LIFT if is_raised else 0.0
	ModelTint.apply(_look, ModelTint.HIGHLIGHTED if is_raised else null)


func _on_input_event(
	_camera: Node, event: InputEvent, _position: Vector3, _normal: Vector3, _shape_index: int
) -> void:
	var button := event as InputEventMouseButton
	var is_left_press := button != null and button.pressed and button.button_index == MOUSE_BUTTON_LEFT
	if is_left_press and is_enabled:
		clicked.emit()
