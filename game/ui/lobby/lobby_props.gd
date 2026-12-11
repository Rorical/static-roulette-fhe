class_name LobbyProps
extends Node3D
## Equipment sits on the desk's y = 0 surface in viewport coordinates.

const CHIP_START := Vector3(0.31, 0.004, -0.57)
const PORTRAIT_CHIP_STOP := Vector3(0.12, 0.004, 0.30)
const LANDSCAPE_CHIP_STOP := Vector3(0.55, 0.004, 0.31)

@onready var _receiver: Node3D = $Phone/line_phone/Receiver
@onready var _lamp: MeshInstance3D = $Phone/line_phone/LineLamp
@onready var _chips: Node3D = $Chips

var _ringer := 0.0
var _slide: Tween
var _lamp_surface: StandardMaterial3D


func _ready() -> void:
	_lamp_surface = (_lamp.mesh.surface_get_material(0) as StandardMaterial3D).duplicate()
	_lamp_surface.emission_enabled = true
	_lamp_surface.emission = Color(1.0, 0.15, 0.018)
	_lamp.material_override = _lamp_surface
	set_line_active(false)


func set_line_active(active: bool) -> void:
	if not is_node_ready():
		return
	if active == is_processing():
		return
	set_process(active)
	_ringer = 0.0
	_set_pulse(0.0)


func _process(delta: float) -> void:
	_ringer += delta
	var burst := fmod(_ringer, 2.1)
	var pulse := 0.0
	if burst < 0.8:
		pulse = pow(absf(sin(burst * TAU * 2.5)), 3)
	_set_pulse(pulse)


func _set_pulse(pulse: float) -> void:
	_lamp_surface.emission_energy_multiplier = pulse * 2.0
	_receiver.rotation.z = sin(_ringer * 90.0) * pulse * 0.038


func reset_chips() -> void:
	if _slide != null:
		_slide.kill()
	_chips.hide()


func slide_chips() -> void:
	reset_chips()
	_chips.position = CHIP_START
	_chips.rotation.y = -0.4
	_chips.show()
	_slide = create_tween().set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT)
	_slide.tween_property(_chips, "position", Vector3(0.30, 0.004, 0.21), 0.65)
	var portrait := get_viewport().get_visible_rect().size.aspect() < 1.0
	var stop := PORTRAIT_CHIP_STOP if portrait else LANDSCAPE_CHIP_STOP
	_slide.tween_property(_chips, "position", stop, 0.30)
	_slide.parallel().tween_property(_chips, "rotation:y", 0.25, 0.30)
