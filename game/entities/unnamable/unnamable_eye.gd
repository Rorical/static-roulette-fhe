class_name UnnamableEye
extends MeshInstance3D
## One eye of the entity. It mostly stares at its target, with saccades and
## blinks of its own so no two eyes move in step.

## Widest angle the iris may turn away from the socket's forward axis, so the
## pupil never slides under the lids or into the mass.
const MAX_GAZE_ANGLE := 0.75
const GAZE_SHARPNESS := 20.0
const LID_CLOSE_SPEED := 14.0
const LID_OPEN_SPEED := 6.0

var look_target: Node3D
var radius: float:
	get:
		return scale.x

var _rng := RandomNumberGenerator.new()
var _gaze := Vector3.BACK
var _wander_offset := Vector3.ZERO
var _listen_point: Variant
var _seconds_to_saccade := 0.0
var _lid := 1.0
var _resting_lid := 1.0
var _seconds_to_blink := 0.0
var _pupil := 0.5
var _pupil_goal := 0.5


func _ready() -> void:
	_seconds_to_blink = _rng.randf_range(0.5, 6.0)


func _process(delta: float) -> void:
	_update_gaze(delta)
	_update_lids(delta)
	_pupil = lerpf(_pupil, _pupil_goal, 1.0 - exp(-delta * 4.0))
	set_instance_shader_parameter(&"gaze", _gaze)
	set_instance_shader_parameter(&"lid_open", _lid)
	set_instance_shader_parameter(&"pupil_dilation", _pupil)


## Every eye fixes on the target with a narrowed pupil for `seconds`.
func stare(seconds: float) -> void:
	_wander_offset = Vector3.ZERO
	_pupil_goal = 0.05
	_seconds_to_saccade = seconds
	_resting_lid = 1.0


func release_stare() -> void:
	if _pupil_goal == 0.05:
		_seconds_to_saccade = 0.0


func listen_to(point: Variant) -> void:
	_listen_point = point
	if point != null:
		_pupil_goal = 0.24
	else:
		_seconds_to_saccade = 0.0


## Squeezes shut at once, then opens again as from a blink.
func wince() -> void:
	_seconds_to_blink = 0.0


func _update_gaze(delta: float) -> void:
	_seconds_to_saccade -= delta
	if _seconds_to_saccade <= 0.0:
		_start_saccade()

	var target: Vector3 = _listen_point if _listen_point != null else look_target.global_position + _wander_offset
	if _listen_point != null:
		_pupil_goal = 0.24 + sin(Time.get_ticks_msec() * 0.002) * 0.06
	var wanted := to_local(target).normalized()
	var angle_off_axis := Vector3.BACK.angle_to(wanted)
	if angle_off_axis > MAX_GAZE_ANGLE:
		wanted = Vector3.BACK.slerp(wanted, MAX_GAZE_ANGLE / angle_off_axis)
	_gaze = _gaze.slerp(wanted, 1.0 - exp(-delta * GAZE_SHARPNESS)).normalized()


func _start_saccade() -> void:
	var is_staring_at_target := _rng.randf() < 0.65
	if is_staring_at_target:
		_wander_offset = Vector3.ZERO
		_pupil_goal = _rng.randf_range(0.15, 0.45)
		_seconds_to_saccade = _rng.randf_range(1.0, 4.0)
		return
	_wander_offset = Vector3(
		_rng.randf_range(-3.0, 3.0), _rng.randf_range(-2.0, 2.0), _rng.randf_range(-1.0, 1.0)
	)
	_pupil_goal = _rng.randf_range(0.5, 1.0)
	_seconds_to_saccade = _rng.randf_range(0.15, 1.2)


func _update_lids(delta: float) -> void:
	_seconds_to_blink -= delta
	var is_blinking := _seconds_to_blink <= 0.0
	var lid_goal := 0.0 if is_blinking else _resting_lid
	var speed := LID_CLOSE_SPEED if is_blinking else LID_OPEN_SPEED
	_lid = move_toward(_lid, lid_goal, delta * speed)
	if is_blinking and _lid == 0.0:
		_seconds_to_blink = _rng.randf_range(1.5, 8.0)
		# Now and then an eye reopens only halfway and squints until the next blink.
		_resting_lid = 0.5 if _rng.randf() < 0.2 else 1.0
