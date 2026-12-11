class_name SeatCamera
extends Camera3D
## The player's eyes, seated at the desk. The head turns a little toward the
## pointer and breathes; the director can draw the eyes to a point, lean the
## body and shake it. All of this is layered over the pose set in the scene.

## How far the head turns toward the pointer at the screen's edges.
const LOOK_YAW := deg_to_rad(9.0)
const LOOK_PITCH := deg_to_rad(7.0)
const LOOK_SHARPNESS := 3.5
## Share of the pointer's pull that remains while the eyes are drawn elsewhere.
const LOOK_WHILE_FOCUSED := 0.3
const BREATH_RATE := 1.3
const BREATH_DEPTH := 0.004
const MAX_SHAKE_ANGLE := deg_to_rad(3.5)
const MAX_SHAKE_OFFSET := 0.03
## Trauma lost per second. Shake grows with trauma squared, so small knocks
## barely register and big ones settle quickly.
const TRAUMA_DECAY := 1.3

const PORTRAIT_CAMERA_OFFSET := Vector3(0.10, 1.09, 0.07)
const PORTRAIT_PITCH := deg_to_rad(23.0)
const PORTRAIT_FOV := 53.0

var _landscape_rest: Transform3D
var _landscape_fov: float
var _rest: Transform3D
var _portrait_weight := 0.0
var _look := Vector2.ZERO
var _focus_point := Vector3.ZERO
var _focus_weight := 0.0
var _lean := Vector3.ZERO
var _trauma := 0.0
var _seconds := 0.0
var _noise := FastNoiseLite.new()
var _focus_tween: Tween
var _lean_tween: Tween


func _ready() -> void:
	_landscape_rest = global_transform
	_landscape_fov = fov
	_noise.frequency = 0.9
	get_viewport().size_changed.connect(_fit_frame)
	_fit_frame()


func _fit_frame() -> void:
	var size := get_viewport().get_visible_rect().size
	var aspect := size.x / maxf(size.y, 1.0)
	_portrait_weight = 1.0 - smoothstep(0.46, 1.0, aspect)
	# Raise and tilt the camera as the frame narrows to fit the clock and cutoff.
	var portrait_basis := _landscape_rest.basis.rotated(Vector3.RIGHT, -PORTRAIT_PITCH)
	_rest = Transform3D(
		_landscape_rest.basis.slerp(portrait_basis, _portrait_weight),
		_landscape_rest.origin + PORTRAIT_CAMERA_OFFSET * _portrait_weight
	)
	fov = lerpf(_landscape_fov, PORTRAIT_FOV, _portrait_weight)


func _process(delta: float) -> void:
	_seconds += delta
	_trauma = maxf(_trauma - TRAUMA_DECAY * delta, 0.0)

	var pointer_pull := lerpf(1.0, LOOK_WHILE_FOCUSED, _focus_weight) * lerpf(1.0, 0.5, _portrait_weight)
	var pointer := _pointer_offset()
	var wanted_look := Vector2(-pointer.x * LOOK_YAW, -pointer.y * LOOK_PITCH) * pointer_pull
	_look = _look.lerp(wanted_look, 1.0 - exp(-delta * LOOK_SHARPNESS))

	var facing := _rest.basis
	if _focus_weight > 0.0:
		var toward_focus := Basis.looking_at(_focus_point - _rest.origin)
		facing = facing.slerp(toward_focus, _focus_weight)

	var shake := _trauma * _trauma
	var breath := sin(_seconds * BREATH_RATE)
	var yaw := _look.x + _shake_noise(0.0) * MAX_SHAKE_ANGLE * shake
	var pitch := _look.y + breath * BREATH_DEPTH + _shake_noise(100.0) * MAX_SHAKE_ANGLE * shake
	var roll := _shake_noise(200.0) * MAX_SHAKE_ANGLE * shake
	var turned := Basis(Vector3.UP, yaw) * facing * Basis(Vector3.RIGHT, pitch) * Basis(Vector3.BACK, roll)

	var shake_offset := Vector3(_shake_noise(300.0), _shake_noise(400.0), 0.0) * MAX_SHAKE_OFFSET * shake
	var offset := _rest.basis * (_lean + shake_offset) + Vector3.UP * breath * BREATH_DEPTH
	global_transform = Transform3D(turned.orthonormalized(), _rest.origin + offset)


## Draws the eyes to `point` in world space. `weight` 1 looks straight at it.
func focus_on(point: Vector3, weight := 1.0, seconds := 0.6) -> void:
	if _focus_weight == 0.0:
		_focus_point = point
	_focus_tween = _restart(_focus_tween)
	_focus_tween.set_parallel()
	_focus_tween.tween_property(self, "_focus_point", point, seconds)
	_focus_tween.tween_property(self, "_focus_weight", weight, seconds)


func release_focus(seconds := 0.8) -> void:
	_focus_tween = _restart(_focus_tween)
	_focus_tween.tween_property(self, "_focus_weight", 0.0, seconds)


## Moves the head by `offset` in the camera's own frame (+Z is backward).
func lean(offset: Vector3, seconds := 0.5) -> void:
	_lean_tween = _restart(_lean_tween)
	_lean_tween.tween_property(self, "_lean", offset, seconds)


## Adds to how hard the view shakes; 1 is the most it ever shakes.
func add_trauma(amount: float) -> void:
	_trauma = minf(_trauma + amount, 1.0)


func reset_motion() -> void:
	if _focus_tween:
		_focus_tween.kill()
	if _lean_tween:
		_lean_tween.kill()
	_focus_weight = 0.0
	_lean = Vector3.ZERO
	_trauma = 0.0


func _restart(tween: Tween) -> Tween:
	if tween != null:
		tween.kill()
	return create_tween().set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_IN_OUT)


func _shake_noise(lane: float) -> float:
	return _noise.get_noise_2d(_seconds * 40.0, lane)


## Where the pointer is, from -1 to 1 across the window on each axis.
func _pointer_offset() -> Vector2:
	var window := get_tree().root
	var fraction := window.get_mouse_position() / window.get_visible_rect().size
	return (fraction * 2.0 - Vector2.ONE).clamp(-Vector2.ONE, Vector2.ONE)
