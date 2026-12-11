class_name Unnamable
extends Node3D
## 不可名状之物: a knot of tentacles studded with eyes that follow `look_target`.
## The body is generated from `shape_seed`, so one seed always grows the same
## creature. It faces +Z.

const EYE_SCENE := preload("res://entities/unnamable/unnamable_eye.tscn")

const KNOT_LOOP_COUNT := 16
const LIMB_COUNT := 7
const SMALL_EYE_COUNT := 7
const KNOT_LOOP_SAMPLES := 96
const LIMB_SAMPLES := 48
const SOCKET_SAMPLES := 32
const GRIP_REACH_SAMPLES := 40
const GRIP_REST_SAMPLES := 14
## How far a grip lies across the surface past the edge, in the entity's units.
const GRIP_REST_LENGTH := 0.4
const MAIN_EYE_DIRECTION := Vector3(0.08, 0.04, 1.0)
const MAIN_EYE_RADIUS := 0.36
## Keeps an eye outside the black core where no tentacle passes under it.
const INNERMOST_EYE_DISTANCE := 0.8
## Share of its radius that an eye sinks below the tentacles it sits on.
const EYE_SINK := 0.45

@export var shape_seed := 20
@export var look_target: Node3D
## Points in the room, on the edge of a surface, that limbs reach out and
## hold. Each gets one limb draped over the edge.
@export var grip_points: Array[Node3D] = []

var eyes: Array[UnnamableEye] = []

var _resting_scale: Vector3
var _recoil: Tween
var _listening := false

@onready var _tentacles: MeshInstance3D = $Tentacles
@onready var _eye_parent: Node3D = $Eyes
@onready var _remote: RemoteListener = $RemoteSignal


func _ready() -> void:
	_resting_scale = scale
	var rng := RandomNumberGenerator.new()
	rng.seed = shape_seed
	var builder := TentacleMeshBuilder.new()
	for loop in KNOT_LOOP_COUNT:
		_add_knot_loop(builder, rng)
	# Eyes rest on top of the knot, so the knot has to exist first. Limbs come
	# after the eyes, otherwise an eye could settle far out on one of them.
	_grow_eyes(builder, rng)
	for limb in LIMB_COUNT:
		_add_limb(builder, rng)
	# The body no longer sways as a whole: that would drag these grips across
	# whatever they hold. The tentacles move on their own instead.
	for grip in grip_points:
		_add_grip(builder, rng, to_local(grip.global_position))
	_tentacles.mesh = builder.build()


## The far seat can carry a remote human transmission on the same rig.
func show_remote(is_remote: bool) -> void:
	_remote.show_signal(is_remote)
	$Core.visible = not is_remote
	_tentacles.visible = not is_remote
	_eye_parent.visible = not is_remote
	for eye in eyes:
		eye.set_process(not is_remote)


func show_remote_wait(is_waiting: bool) -> void:
	_remote.awaiting_move = is_waiting


## The pupils settle on the tape well while the entity listens for its signal.
func listen_to(point: Variant) -> void:
	var listening := point != null
	if listening == _listening:
		return
	_listening = listening
	for eye in eyes:
		eye.listen_to(point)


## Recoils from a hit: the mass clenches and every eye shuts.
func flinch() -> void:
	if _remote.visible:
		_remote.glitch(0.6)
	else:
		for eye in eyes:
			eye.wince()
	if _recoil:
		_recoil.kill()
	_recoil = create_tween()
	_recoil.tween_property(self, "scale", _resting_scale * 0.86, 0.08)
	_recoil.tween_property(self, "scale", _resting_scale * 1.04, 0.18)
	_recoil.tween_property(self, "scale", _resting_scale, 0.4)


func reset_reaction() -> void:
	if _recoil:
		_recoil.kill()
	scale = _resting_scale
	_remote.reset_glitch()
	for eye in eyes:
		eye.release_stare()


## Fixes every eye on its target, for when it turns something on the player.
func stare(seconds: float) -> void:
	for eye in eyes:
		eye.stare(seconds)


func glitch_remote_action() -> void:
	if _remote.visible:
		_remote.glitch(0.55)


## A closed loop wound around the core. Each loop wanders in and out of its
## own plane, which is what makes the loops weave through each other.
func _add_knot_loop(builder: TentacleMeshBuilder, rng: RandomNumberGenerator) -> void:
	var axis := _random_direction(rng)
	var side := axis.cross(_random_direction(rng)).normalized()
	var other_side := axis.cross(side)
	var loop_radius := rng.randf_range(0.55, 1.0)
	var tube_radius := rng.randf_range(0.11, 0.22)
	var lobes := rng.randi_range(2, 4)
	var radius_phase := rng.randf() * TAU
	var lift_phase := rng.randf() * TAU
	var thickness_phase := rng.randf() * TAU

	var path := PackedVector3Array()
	var radii := PackedFloat32Array()
	for sample in KNOT_LOOP_SAMPLES:
		var angle := TAU * sample / KNOT_LOOP_SAMPLES
		var distance := loop_radius * (1.0 + 0.18 * sin(lobes * angle + radius_phase))
		var lift := 0.3 * sin((lobes + 1) * angle + lift_phase)
		path.append((side * cos(angle) + other_side * sin(angle)) * distance + axis * lift)
		radii.append(tube_radius * (1.0 + 0.25 * sin(2.0 * angle + thickness_phase)))
	builder.add_tube(path, radii, true, rng.randf())


## An open tentacle that leaves the knot, curls and tapers to a point.
func _add_limb(builder: TentacleMeshBuilder, rng: RandomNumberGenerator) -> void:
	# Limbs leave from the flanks so none of them hangs in front of the eyes.
	var flank := 1.0 if rng.randf() < 0.5 else -1.0
	var heading := Vector3.BACK.rotated(Vector3.UP, flank * rng.randf_range(0.35, 0.7) * PI)
	heading.y = rng.randf_range(-0.6, 0.5)
	heading = heading.normalized()
	var curl_axis := heading.cross(_random_direction(rng)).normalized()
	var curl_angle := rng.randf_range(1.0, 2.4)
	var step_length := rng.randf_range(1.6, 2.8) / LIMB_SAMPLES
	var root_radius := rng.randf_range(0.13, 0.2)

	var path := PackedVector3Array()
	var radii := PackedFloat32Array()
	var position_on_path := heading * 0.5
	for sample in LIMB_SAMPLES:
		var along := float(sample) / (LIMB_SAMPLES - 1)
		path.append(position_on_path)
		radii.append(lerpf(root_radius, 0.012, pow(along, 0.8)))
		var curled_heading := heading.rotated(curl_axis, curl_angle * along * along)
		position_on_path += (curled_heading + Vector3.DOWN * along * 0.5) * step_length
	builder.add_tube(path, radii, false, rng.randf())


## A limb that leaves the knot toward `edge`, comes down onto it from above
## and lies across the surface beyond it, its tip curled. Away from the
## entity is taken to be +Z, the way it faces.
func _add_grip(builder: TentacleMeshBuilder, rng: RandomNumberGenerator, edge: Vector3) -> void:
	var resting_radius := 0.07
	var over_edge := edge + Vector3.UP * resting_radius
	var start := edge.normalized() * 0.65
	var arch := over_edge + Vector3.UP * 0.9 + Vector3.FORWARD * 0.35
	var lift := start + Vector3(start.x, 0.0, start.z).normalized() * 0.5 + Vector3.UP * 0.4

	var path := PackedVector3Array()
	var radii := PackedFloat32Array()
	for sample in GRIP_REACH_SAMPLES:
		var along := float(sample) / GRIP_REACH_SAMPLES
		path.append(_bezier(start, lift, arch, over_edge, along))
		radii.append(lerpf(0.17, resting_radius, along))
	var sideways := rng.randf_range(-0.15, 0.15)
	for sample in GRIP_REST_SAMPLES:
		var along := float(sample) / (GRIP_REST_SAMPLES - 1)
		var radius := lerpf(resting_radius, 0.015, along * along)
		# The tip curls sideways and lifts off the surface as it narrows.
		var curl := Vector3(sideways * along * along, 0.0, 0.0) + Vector3.UP * 0.12 * pow(along, 3.0)
		var point := edge + Vector3.BACK * GRIP_REST_LENGTH * along + curl
		path.append(point + Vector3.UP * radius)
		radii.append(radius)
	builder.add_tube(path, radii, false, rng.randf(), true)


static func _bezier(a: Vector3, b: Vector3, c: Vector3, d: Vector3, t: float) -> Vector3:
	var u := 1.0 - t
	return a * u * u * u + b * 3.0 * u * u * t + c * 3.0 * u * t * t + d * t * t * t


func _grow_eyes(builder: TentacleMeshBuilder, rng: RandomNumberGenerator) -> void:
	var main_direction := MAIN_EYE_DIRECTION.normalized()
	var main_position := _eye_position(builder, main_direction, MAIN_EYE_RADIUS)
	_grow_eye(builder, rng, main_position, MAIN_EYE_RADIUS)
	for attempt in 200:
		if eyes.size() == SMALL_EYE_COUNT + 1:
			break
		var direction := Vector3.BACK.rotated(Vector3.UP, rng.randf_range(-0.95, 0.95))
		direction = direction.rotated(Vector3.RIGHT, rng.randf_range(-0.8, 0.8))
		var eye_radius := rng.randf_range(0.14, 0.25)
		var eye_position := _eye_position(builder, direction, eye_radius)
		if _has_room_for_eye(eye_position, eye_radius):
			_grow_eye(builder, rng, eye_position, eye_radius)


## Where an eye looking out along `direction` rests on the tentacles.
func _eye_position(builder: TentacleMeshBuilder, direction: Vector3, eye_radius: float) -> Vector3:
	var surface_distance := builder.reach_along(direction, eye_radius)
	var eye_distance := surface_distance - eye_radius * EYE_SINK
	return direction * maxf(eye_distance, INNERMOST_EYE_DISTANCE)


func _has_room_for_eye(eye_position: Vector3, eye_radius: float) -> bool:
	for eye in eyes:
		var clearance := (eye.radius + eye_radius) * 1.7
		if eye.position.distance_to(eye_position) < clearance:
			return false
	return true


## Adds an eye facing away from the core and a tentacle ring around it as its socket.
func _grow_eye(
	builder: TentacleMeshBuilder, rng: RandomNumberGenerator, eye_position: Vector3, eye_radius: float
) -> void:
	var direction := eye_position.normalized()
	var socket_basis := Basis.looking_at(direction, Vector3.UP, true)
	var eye: UnnamableEye = EYE_SCENE.instantiate()
	eye.transform = Transform3D(socket_basis.scaled(Vector3.ONE * eye_radius), eye_position)
	eye.look_target = look_target
	_eye_parent.add_child(eye)
	eyes.append(eye)

	var ring_center := eye_position - direction * eye_radius * 0.25
	var wobble_phase := rng.randf() * TAU
	var path := PackedVector3Array()
	var radii := PackedFloat32Array()
	for sample in SOCKET_SAMPLES:
		var angle := TAU * sample / SOCKET_SAMPLES
		var distance := eye_radius * (1.08 + 0.06 * sin(3.0 * angle + wobble_phase))
		path.append(ring_center + (socket_basis.x * cos(angle) + socket_basis.y * sin(angle)) * distance)
		radii.append(eye_radius * 0.3)
	builder.add_tube(path, radii, true, rng.randf())


static func _random_direction(rng: RandomNumberGenerator) -> Vector3:
	var height := rng.randf_range(-1.0, 1.0)
	var angle := rng.randf() * TAU
	var ring := sqrt(1.0 - height * height)
	return Vector3(ring * cos(angle), height, ring * sin(angle))
