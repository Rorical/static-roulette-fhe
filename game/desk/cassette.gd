class_name Cassette
extends Node3D
## A tape on the desk. Its label is the only thing that tells tapes apart.

enum Marking { BLANK, WHITE_NOISE, CONTAMINATED, REWRITTEN, ALREADY_CONTAMINATED }

const MARKING_COLORS: Dictionary[Marking, Color] = {
	Marking.BLANK: Color(0.02, 0.02, 0.02),
	Marking.WHITE_NOISE: Color(0.2, 0.5, 1.0),
	Marking.CONTAMINATED: Color(1.0, 0.13, 0.08),
	Marking.REWRITTEN: Color(1.0, 0.66, 0.08),
	Marking.ALREADY_CONTAMINATED: Color(1.0, 0.13, 0.08),
}
const SLIDE_SECONDS := 0.35
## Turns per second of the reels while the tape plays.
const REEL_SPEED := 1.5

## What the label shows now.
var marking := Marking.BLANK

var _label_material := StandardMaterial3D.new()
var _is_spinning := false

@onready var _label: MeshInstance3D = $Model/Label
@onready var _reels: Array[Node3D] = [$Model/ReelLeft, $Model/ReelRight]


func _ready() -> void:
	_label_material.roughness = 0.8
	_label_material.emission_enabled = true
	_label.material_override = _label_material
	show_marking(Marking.BLANK)


func _process(delta: float) -> void:
	if not _is_spinning:
		return
	for reel in _reels:
		reel.rotate_y(-TAU * REEL_SPEED * delta)


static func marking_of(tape: Tape, show_overwrite := false) -> Marking:
	if show_overwrite and tape.overwrite_known:
		return Marking.REWRITTEN if tape.was_overwritten else Marking.ALREADY_CONTAMINATED
	if tape.kind == Tape.Kind.UNKNOWN:
		return Marking.BLANK
	return Marking.CONTAMINATED if tape.kind == Tape.Kind.CONTAMINATED else Marking.WHITE_NOISE


func show_marking(shown: Marking) -> void:
	if marking == shown and _label_material.albedo_color == MARKING_COLORS[shown]:
		return
	marking = shown
	_label_material.albedo_color = MARKING_COLORS[shown]
	_label_material.albedo_texture = _overwrite_stamp() if shown in [Marking.REWRITTEN, Marking.ALREADY_CONTAMINATED] else null
	# Coloured labels glow so they read in the dark; a blank one must not.
	_label_material.emission = MARKING_COLORS[shown] * 0.6 if shown != Marking.BLANK else Color.BLACK


## A recording stripe distinguishes an inspected write from ordinary red labels.
static func _overwrite_stamp() -> GradientTexture2D:
	var stripe := Gradient.new()
	stripe.interpolation_mode = Gradient.GRADIENT_INTERPOLATE_CONSTANT
	stripe.offsets = PackedFloat32Array([0.0, 0.4, 0.6, 1.0])
	stripe.colors = PackedColorArray([Color.WHITE, Color(0.22, 0.22, 0.22), Color.WHITE, Color.WHITE])
	var texture := GradientTexture2D.new()
	texture.gradient = stripe
	return texture


func set_spinning(is_spinning: bool) -> void:
	_is_spinning = is_spinning


## Slides along the desk to `target`, lifting clear of what is in between.
func slide_to(target: Vector3) -> void:
	if position.is_equal_approx(target):
		return
	var start := position
	var tween := create_tween()
	tween.tween_method(
		func(progress: float) -> void:
			position = start.lerp(target, progress) + Vector3.UP * sin(progress * PI) * 0.05,
		0.0, 1.0, SLIDE_SECONDS
	).set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_IN_OUT)


func play_hop(height := 0.03) -> void:
	var tween := create_tween()
	tween.tween_property(self, "position:y", position.y + height, 0.1)
	tween.tween_property(self, "position:y", position.y, 0.15)
