class_name TransportReadout
extends Node3D
## A relay box behind the cassette well. Blinking amber marks an elapsed
## estimate. The relay stays on that contact until the bridge advances it.

const CONTACTS := ["tx", "block", "kms", "rx", "peer"]
const CODES := {"tx": "TX", "block": "BLK", "kms": "KMS", "rx": "RX", "peer": "LINE"}
const FONT := preload("res://fonts/fusion-pixel/fusion-pixel-12px-proportional-zh_hans.otf.woff2")
const DARK := Color("294137")
const GREEN := Color("b4f4c1")
const AMBER := Color("ffb951")

var _lamps: Array[StandardMaterial3D] = []
var _code: Label3D
var _counter: Label3D
var _side: Label3D
var _stage := "clear"
var _remote := false
var _elapsed_seconds := -1
var _estimate_seconds := -1
var _late := false
var _blink_off := false


func _ready() -> void:
	_box(Vector3(0.44, 0.18, 0.039), Vector3.ZERO, Color("373833"))
	_box(Vector3(0.416, 0.155, 0.005), Vector3(0, 0, 0.021), Color("111b16"))
	_code = _label(Vector3(-0.104, 0.032, 0.025), 28)
	_counter = _label(Vector3(0.079, 0.033, 0.025), 23)
	_side = _label(Vector3(-0.142, -0.031, 0.025), 20)
	for index in CONTACTS.size():
		_lamps.append(_box(Vector3(0.039, 0.014, 0.005),
			Vector3(-0.071 + index * 0.054, -0.031, 0.025), DARK, true))
	show_progress("", false, 0, 0, false, 0)


func show_progress(stage: String, remote: bool, elapsed: int, estimate: int, late: bool, ticks: int) -> void:
	var lit := not stage.is_empty()
	var seconds := mini(elapsed / 1000, 999)
	var changed_stage := stage != _stage
	var blink_off := late and ticks % 1000 < 320
	if lit != (not _stage.is_empty()) or seconds != _elapsed_seconds or estimate != _estimate_seconds:
		var elapsed_digits := "%02d" % seconds if lit else "--"
		var estimate_digits := "%02d" % estimate if estimate > 0 else "--"
		_counter.text = elapsed_digits + "/" + estimate_digits
		_elapsed_seconds = seconds
		_estimate_seconds = estimate
	if changed_stage:
		_code.text = CODES.get(stage, "—")
	if changed_stage or remote != _remote:
		_side.text = ("II" if remote else "I") if lit else "—"
	if changed_stage or remote != _remote or late != _late or blink_off != _blink_off:
		var ink := DARK if not lit else (AMBER if remote or late else GREEN)
		_code.modulate = ink
		_counter.modulate = ink
		_side.modulate = ink
		var contact := CONTACTS.find(stage)
		for index in _lamps.size():
			var color := ink if index == contact and not blink_off else DARK
			_lamps[index].albedo_color = color
			_lamps[index].emission = color * 0.65 if color != DARK else Color.BLACK
	_stage = stage
	_remote = remote
	_late = late
	_blink_off = blink_off


func _label(at: Vector3, size: int) -> Label3D:
	var label := Label3D.new()
	label.font = FONT
	label.font_size = size
	label.position = at
	label.pixel_size = 0.0024
	label.texture_filter = BaseMaterial3D.TEXTURE_FILTER_NEAREST
	label.outline_size = 0
	add_child(label)
	return label


func _box(size: Vector3, at: Vector3, color: Color, emissive := false) -> StandardMaterial3D:
	var mesh := BoxMesh.new()
	mesh.size = size
	var material := StandardMaterial3D.new()
	material.albedo_color = color
	material.roughness = 0.75
	material.emission_enabled = emissive
	material.emission = Color.BLACK
	mesh.material = material
	var body := MeshInstance3D.new()
	body.mesh = mesh
	body.position = at
	add_child(body)
	return material
