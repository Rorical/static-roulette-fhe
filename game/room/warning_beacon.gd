class_name WarningBeacon
extends Node3D
## The red light on the back wall. It starts turning when overload begins.
## The lamp itself is part of the room model; its light lives here.

const TURNS_PER_SECOND := 0.7

@export var pivot: Node3D
@export var bulb: MeshInstance3D

var is_active := false: set = set_active

var _bulb_material := StandardMaterial3D.new()

@onready var _lights: Node3D = $Lights


func _ready() -> void:
	_bulb_material.albedo_color = Color(0.4, 0.05, 0.02)
	_bulb_material.emission = Color(1.0, 0.1, 0.04)
	_bulb_material.emission_energy_multiplier = 6.0
	bulb.material_override = _bulb_material
	set_active(false)


func _process(delta: float) -> void:
	if not is_active:
		return
	var turn := TAU * TURNS_PER_SECOND * delta
	pivot.rotate_y(turn)
	_lights.rotate_y(turn)


func set_active(value: bool) -> void:
	is_active = value
	_lights.visible = value
	_bulb_material.emission_enabled = value
