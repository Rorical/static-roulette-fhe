class_name SpeakerProp
extends ClickableProp
## The loudspeaker on its turntable. Whoever plays a tape through it turns
## it on the other side first.

const TURN_SECONDS := 0.45
## Where the horn points between plays: across the desk, at neither side.
const RESTING_YAW := deg_to_rad(-90.0)
const LAMP_ON := Color(1.0, 0.3, 0.05)

## Lights the lamp on the horn while the amp knob is turned up.
var is_amplified := false: set = set_amplified

var _lamp_material := StandardMaterial3D.new()
var _turn: Tween

@onready var _swivel: Node3D = $Look/Model/Swivel
@onready var _amp_lamp: MeshInstance3D = $Look/Model/Swivel/AmpLamp


func _ready() -> void:
	super()
	_lamp_material.albedo_color = Color(0.3, 0.05, 0.02)
	_lamp_material.roughness = 0.2
	_lamp_material.emission = LAMP_ON
	_lamp_material.emission_energy_multiplier = 4.0
	_amp_lamp.material_override = _lamp_material
	_swivel.rotation.y = RESTING_YAW
	set_amplified(false)


func set_amplified(value: bool) -> void:
	is_amplified = value
	_lamp_material.emission_enabled = value


## Turns the horn until it points at `target`, a point in world space.
func aim_at(target: Vector3) -> void:
	var direction := _swivel.global_position.direction_to(target)
	var local_direction := global_basis.inverse() * direction
	var yaw := atan2(local_direction.x, local_direction.z)
	await _turn_to(yaw)


func return_to_rest() -> void:
	_turn_to(RESTING_YAW)


func reset_motion() -> void:
	if _turn:
		_turn.kill()
	_swivel.rotation.y = RESTING_YAW
	reset_pulse()


## Turns the short way round, so the horn never sweeps past the player on
## its way to the entity.
func _turn_to(yaw: float) -> void:
	var target := _swivel.rotation.y + wrapf(yaw - _swivel.rotation.y, -PI, PI)
	if _turn:
		_turn.kill()
	_turn = create_tween()
	_turn.tween_property(_swivel, "rotation:y", target, TURN_SECONDS).set_trans(Tween.TRANS_CUBIC)
	await _turn.finished
