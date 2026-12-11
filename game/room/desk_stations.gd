extends Node3D
## The wired station selector keeps both inspections reachable from a narrow seat.

const PropEntry := preload("res://ui/prop_entry.gd")
const KEY_SIZE := Vector3(0.15, 0.027, 0.13)
const PHOSPHOR := Color("#a6dfb3")
const AMBER := Color("#ffae47")

var enabled := true:
	set(value):
		enabled = value
		if not enabled:
			for entry in _entries:
				entry.hide()
var _room_camera: Camera3D
var _entries: Dictionary[PropEntry, Node3D] = {}
var _archive_icon: StandardMaterial3D
var _unlock := false


func mount(canvas: CanvasLayer, camera: Camera3D, open_terminal: Callable, open_archive: Callable) -> void:
	_room_camera = camera
	_box(self, Vector3(0.39, 0.054, 0.17), Vector3.ZERO, _material(Color("#51483a")))
	var terminal := _key(canvas, -0.105, "BOARD_WALLET", open_terminal)
	var archive := _key(canvas, 0.105, "ACHIEVEMENTS_ARCHIVE", open_archive)
	var green := _material(PHOSPHOR, 0.65)
	_archive_icon = _material(AMBER, 0.60)
	var dark := _material(Color("#352718"))

	# Raised legends in the shape of the glass and a two-reel cassette.
	_box(terminal, Vector3(0.088, 0.002, 0.065), Vector3(0, 0.015, -0.009), green)
	for scanline in [-0.024, -0.010, 0.004]:
		_box(terminal, Vector3(0.069, 0.001, 0.005), Vector3(0, 0.016, scanline), dark)
	_box(terminal, Vector3(0.035, 0.002, 0.007), Vector3(0, 0.015, 0.035), green)
	_box(archive, Vector3(0.097, 0.002, 0.059), Vector3(0, 0.015, 0), _archive_icon)
	_box(archive, Vector3(0.060, 0.001, 0.010), Vector3(0, 0.016, -0.004), dark)
	for x in [-0.026, 0.026]:
		var reel := CylinderMesh.new()
		reel.top_radius = 0.011
		reel.bottom_radius = 0.011
		reel.height = 0.002
		reel.radial_segments = 12
		_mesh(archive, reel, Vector3(x, 0.016, -0.004), dark)
	_box(archive, Vector3(0.042, 0.001, 0.010), Vector3(0, 0.016, 0.021), dark)


func set_unlock(lit: bool) -> void:
	_unlock = lit


func _process(_delta: float) -> void:
	if _room_camera == null:
		return
	var frame := CssWindow.size(get_window())
	visible = frame.x < frame.y
	var seated := enabled and visible and _room_camera.current
	for entry in _entries:
		if seated:
			entry.project(_entries[entry], _room_camera, AABB(-KEY_SIZE * 0.5, KEY_SIZE))
		else:
			entry.hide()
	if visible:
		var pulse := 0.5 + 0.5 * sin(Time.get_ticks_msec() * 0.009)
		_archive_icon.emission_energy_multiplier = 1.5 + pulse * 1.8 if _unlock else 0.60


func _key(canvas: CanvasLayer, x: float, label: String, open: Callable) -> Node3D:
	var key := Node3D.new()
	add_child(key)
	key.position = Vector3(x, 0.038, 0.0)
	_box(key, KEY_SIZE, Vector3.ZERO, _material(Color("#262820")))
	var target := PropEntry.new()
	target.accessibility_name = tr(label)
	target.pressed.connect(open)
	canvas.add_child(target)
	_entries[target] = key
	return key


func _material(color: Color, emission := 0.0) -> StandardMaterial3D:
	var material := StandardMaterial3D.new()
	material.albedo_color = color
	material.roughness = 0.74
	material.emission_enabled = emission > 0.0
	material.emission = color
	material.emission_energy_multiplier = emission
	return material


func _box(parent: Node3D, dimensions: Vector3, at: Vector3, material: Material) -> void:
	var shape := BoxMesh.new()
	shape.size = dimensions
	_mesh(parent, shape, at, material)


func _mesh(parent: Node3D, shape: Mesh, at: Vector3, material: Material) -> void:
	var part := MeshInstance3D.new()
	part.mesh = shape
	part.material_override = material
	part.position = at
	parent.add_child(part)
