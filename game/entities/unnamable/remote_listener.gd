class_name RemoteListener
extends Node3D
## The far seat's human transmission. The forearms have their own anchor so
## the torso can breathe without dragging the listener's hands off the desk.

const HEADPHONES := preload("res://models/headphones.glb")
const SIGNAL_SHADER := preload("res://entities/unnamable/remote_signal.gdshader")

var awaiting_move := false

var _materials: Dictionary[Material, ShaderMaterial] = {}
var _interference: Tween
var _head_rest: Vector3
var _chest_rest_z: float
var _seconds := 0.0

@onready var _chest: Node3D = $Listener/Chest
@onready var _head: Node3D = $Listener/Chest/Head


func _ready() -> void:
	for mesh: MeshInstance3D in find_children("*", "MeshInstance3D", true, false):
		var surface := mesh.get_active_material(0) as StandardMaterial3D
		if not _materials.has(surface):
			var signal_material := ShaderMaterial.new()
			signal_material.shader = SIGNAL_SHADER
			signal_material.set_shader_parameter(&"surface_color", surface.albedo_color)
			_materials[surface] = signal_material
		mesh.material_override = _materials[surface]

	var headphones: Node3D = HEADPHONES.instantiate()
	_head.add_child(headphones)
	headphones.position = Vector3(0.0, 0.044, -0.012)
	headphones.scale = Vector3(1.16, 0.97, 1.13)
	_head_rest = _head.rotation
	_chest_rest_z = _chest.position.z
	set_process(false)


func show_signal(is_active: bool) -> void:
	visible = is_active
	set_process(is_active)


func glitch(seconds: float) -> void:
	if _interference:
		_interference.kill()
	_set_interference(1.0)
	_interference = create_tween()
	_interference.tween_method(_set_interference, 1.0, 0.0, seconds)


func reset_glitch() -> void:
	if _interference:
		_interference.kill()
	_set_interference(0.0)


func _set_interference(strength: float) -> void:
	for signal_material in _materials.values():
		signal_material.set_shader_parameter(&"interference", strength)


func _process(delta: float) -> void:
	_seconds += delta
	var breath := sin(_seconds * 2.1)
	var lean := 0.018 if awaiting_move else 0.0
	_chest.position.z = lerpf(_chest.position.z, _chest_rest_z + lean, 1.0 - exp(-delta * 3.0))
	_chest.position.y = breath * 0.006
	_chest.rotation.z = sin(_seconds * 0.78) * 0.011
	var bow := 0.22 if awaiting_move else -0.04
	var tilt := Vector3(bow, sin(_seconds * 0.49) * 0.13, sin(_seconds * 1.36) * 0.055)
	_head.rotation = _head.rotation.lerp(_head_rest + tilt, 1.0 - exp(-delta * 3.0))
