class_name SanityMeter
extends Node3D
## A panel meter showing one side's sanity, with a lamp on top that is lit
## while it is that side's turn. The scale is printed on the model.

## How far the needle swings to either side of upright; matches the model.
const NEEDLE_SWING := deg_to_rad(55.0)
const LAMP_ON := Color(1.0, 0.55, 0.1)

var _lamp_material := StandardMaterial3D.new()
var _needle_motion: Tween

@onready var _needle: Node3D = $Model/NeedlePivot
@onready var _turn_lamp: MeshInstance3D = $Model/TurnLamp


func _ready() -> void:
	_lamp_material.albedo_color = Color(0.3, 0.12, 0.02)
	_lamp_material.roughness = 0.2
	_lamp_material.emission = LAMP_ON
	_lamp_material.emission_energy_multiplier = 3.0
	_turn_lamp.material_override = _lamp_material
	_needle.rotation.z = _needle_angle(Duel.MAX_SANITY)
	show_turn(false)


func show_sanity(sanity: int, animate := true) -> void:
	if _needle_motion:
		_needle_motion.kill()
	if not animate:
		_needle.rotation.z = _needle_angle(sanity)
		return
	_needle_motion = create_tween()
	_needle_motion.tween_property(_needle, "rotation:z", _needle_angle(sanity), 0.6).set_trans(Tween.TRANS_BACK)


func show_turn(is_their_turn: bool) -> void:
	_lamp_material.emission_enabled = is_their_turn


## Zero is at the left end of the dial.
static func _needle_angle(sanity: int) -> float:
	return lerpf(NEEDLE_SWING, -NEEDLE_SWING, float(sanity) / Duel.MAX_SANITY)
