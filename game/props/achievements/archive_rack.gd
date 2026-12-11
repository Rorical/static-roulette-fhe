extends Node3D
## Physical cabinet. The controls project onto its front from the room camera.

const TAPE := preload("res://props/achievements/archive_tape.glb")
const CATALOG := preload("res://ui/achievements/achievement_catalog.gd")
const FONT := preload("res://fonts/fusion-pixel/fusion-pixel-12px-proportional-zh_hans.otf.woff2")
const AMBER := Color("#ffae47")
const WIDTH := 1.10

var _tapes: Dictionary[int, Node3D] = {}
var _materials: Dictionary[int, Dictionary] = {}
var _claimable: Dictionary[int, bool] = {}
var _cue_seconds := 0.0
var _cue_id := 0
var _selected := 0
var _signal_lens: StandardMaterial3D

@onready var _model: Node3D = $Model
@onready var _plate: Label3D = $Plate
@onready var _beacon: OmniLight3D = $Beacon
@onready var _task_light: SpotLight3D = $TaskLight
@onready var _signal_sound: AudioStreamPlayer3D = $SignalSound


func _ready() -> void:
	var lens: MeshInstance3D = _model.get_node("SignalLens")
	_signal_lens = lens.mesh.surface_get_material(0).duplicate() as StandardMaterial3D
	_signal_lens.emission = AMBER
	lens.material_override = _signal_lens
	for id: int in CATALOG.ENTRIES:
		var tape: Node3D = TAPE.instantiate()
		_model.get_node("Slot%d" % id).add_child(tape)
		_tapes[id] = tape
		_materials[id] = {}
		for part in [&"Paper", &"Stripe", &"Lamp", &"Reel-1", &"Reel1"]:
			var mesh := tape.get_node(String(part)) as MeshInstance3D
			var surface := mesh.mesh.surface_get_material(0).duplicate() as StandardMaterial3D
			mesh.material_override = surface
			_materials[id][part] = surface
		set_tape(id, false, false)
	_plate.font = FONT
	_refresh_plate()


func _notification(what: int) -> void:
	if what == NOTIFICATION_TRANSLATION_CHANGED and is_node_ready():
		_refresh_plate()


func _process(delta: float) -> void:
	_cue_seconds = maxf(_cue_seconds - delta, 0.0)
	var beat := 0.5 - 0.5 * cos(Time.get_ticks_msec() * TAU / 780.0)
	for id: int in _tapes:
		var tape := _tapes[id]
		var lift := 0.025 if id == _selected else 0.0
		tape.position.z = lerpf(tape.position.z, lift, 1.0 - exp(-18.0 * delta))
		var lamp: StandardMaterial3D = _materials[id][&"Lamp"]
		if _claimable[id]:
			lamp.emission_energy_multiplier = 0.85 + beat * (1.85 if id == _cue_id and _cue_seconds > 0.0 else 0.0)
	var pulsing: bool = _cue_seconds > 0.0 and _claimable.get(_cue_id, false)
	_signal_lens.emission_enabled = _claimable.values().has(true)
	_signal_lens.emission_energy_multiplier = 0.72 + beat * 2.6 if pulsing else 0.58
	_beacon.light_energy = 0.21 + beat * 0.76 if pulsing else 0.0


func set_tape(id: int, owned: bool, claimable: bool) -> void:
	_claimable[id] = claimable
	var parts := _materials[id]
	var ink: Color = CATALOG.INKS[CATALOG.ENTRIES[id].rarity]
	var paper: StandardMaterial3D = parts[&"Paper"]
	paper.albedo_color = Color("#c6b595") if owned else Color("#716158") if claimable else Color("#343832")
	paper.emission_enabled = owned or claimable
	paper.emission = paper.albedo_color
	paper.emission_energy_multiplier = 0.25 if owned else 0.15
	var stripe: StandardMaterial3D = parts[&"Stripe"]
	stripe.albedo_color = ink if owned else AMBER if claimable else Color("#43443a")
	stripe.emission_enabled = owned or claimable
	stripe.emission = stripe.albedo_color
	stripe.emission_energy_multiplier = 0.44
	for reel in [&"Reel-1", &"Reel1"]:
		parts[reel].albedo_color = Color("#9b8968") if owned or claimable else Color("#4c4d3d")
	var lamp: StandardMaterial3D = parts[&"Lamp"]
	lamp.albedo_color = AMBER if claimable else Color("#332f28")
	lamp.emission = AMBER
	lamp.emission_enabled = claimable


func signal_unlock(id: int) -> void:
	_cue_id = id
	_cue_seconds = 5.0
	if not _signal_sound.playing:
		_signal_sound.play()


func set_inspection(open: bool, selected: int) -> void:
	_plate.visible = not open
	_task_light.light_energy = 1.18 if open else 0.52
	_selected = selected if open else 0


func tape_center(id: int) -> Vector3:
	return to_local(_tapes[id].global_position) + Vector3(0, 0, 0.039)


func _refresh_plate() -> void:
	_plate.text = tr("ACHIEVEMENTS_ARCHIVE")
