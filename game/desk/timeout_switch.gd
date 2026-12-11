class_name TimeoutSwitch
extends Area3D
## A physical cutoff with a lit plunger while the timeout can be claimed.

signal pressed

const CUTOFF := Color("#ff6438")
const DORMANT := Color("#562e27")

var armed := false
var _cap_material := StandardMaterial3D.new()
var _travel: Tween
var _plunger_height: float

@onready var _plunger: Node3D = $Housing/Plunger
@onready var _legend: Label3D = $Legend
@onready var _pilot: OmniLight3D = $Pilot


func _ready() -> void:
	_plunger_height = _plunger.position.y
	_cap_material.roughness = 0.40
	_cap_material.emission_enabled = true
	var cap: MeshInstance3D = $Housing/Plunger/ButtonCap
	cap.material_override = _cap_material
	input_event.connect(_on_input_event)
	_set_lit(false, 0.0)


func show_for_match(is_pvp: bool) -> void:
	visible = is_pvp
	armed = false
	_set_lit(false, 0.0)


func update_lamp(can_claim: bool, pulse: float) -> void:
	armed = can_claim
	_set_lit(can_claim, pulse)


func _set_lit(is_lit: bool, pulse: float) -> void:
	input_ray_pickable = is_lit
	_cap_material.albedo_color = CUTOFF if is_lit else DORMANT
	_cap_material.emission = CUTOFF
	_cap_material.emission_energy_multiplier = pulse * 0.7 if is_lit else 0.0
	_legend.modulate = Color("#ffd0a3") if is_lit else Color("#9f9981")
	_pilot.light_energy = pulse * 0.21 if is_lit else 0.0


func _on_input_event(
	_camera: Node, event: InputEvent, _position: Vector3, _normal: Vector3, _shape_index: int
) -> void:
	if not armed:
		return
	var mouse := event as InputEventMouseButton
	var touch := event as InputEventScreenTouch
	var mouse_pressed := mouse != null and mouse.button_index == MOUSE_BUTTON_LEFT and mouse.pressed
	if not (mouse_pressed or (touch != null and touch.pressed)):
		return
	armed = false
	_set_lit(false, 0.0)
	if _travel:
		_travel.kill()
	_travel = create_tween()
	_travel.tween_property(_plunger, "position:y", _plunger_height - 0.016, 0.065)
	_travel.tween_property(_plunger, "position:y", _plunger_height, 0.13)
	pressed.emit()
