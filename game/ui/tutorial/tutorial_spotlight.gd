extends Node
## Tints the prop for the current instruction. Inspection props
## have pick volumes only while they are the target, so they cannot steal a
## click from a neighbouring game prop.

signal inspected

const Run := preload("res://ui/tutorial/tutorial_run.gd")

var _desk: Desk
var _camera: SeatCamera
var _inspections: Dictionary[Run.Target, Area3D] = {}
var _active_area: Area3D
var _lit_model: Node3D
var _cue_tint: Material
var _opening_tint := ModelTint.HIGHLIGHTED.duplicate() as StandardMaterial3D


func setup(desk: Desk, camera: SeatCamera, beacon: Node3D) -> void:
	_opening_tint.albedo_color = Color(0.16, 0.85, 0.81)
	_desk = desk
	_camera = camera
	_inspections[Run.Target.QUEUE] = _pick_volume(
		desk.get_node("TapeRack/QueueTray"), Vector3(0.58, 0.09, 0.21), Vector3(0, 0.035, 0)
	)
	_inspections[Run.Target.SPENT] = _pick_volume(
		desk.get_node("TapeRack/SpentTray"), Vector3(0.58, 0.09, 0.21), Vector3(0, 0.035, 0)
	)
	_inspections[Run.Target.METER] = _pick_volume(
		desk.get_node("PlayerMeter"), Vector3(0.25, 0.20, 0.12), Vector3(0, 0.09, 0)
	)
	_inspections[Run.Target.LAMP] = _pick_volume(
		beacon, Vector3(0.24, 0.24, 0.26), Vector3(0, 0.035, 0.1)
	)


func show_target(run: Run) -> void:
	var deck_prop: ClickableProp
	_cue_tint = _opening_tint if run.lesson_index == 0 else ModelTint.HIGHLIGHTED
	match run.target():
		Run.Target.SPEAKER:
			deck_prop = _desk.get_node("Speaker")
		Run.Target.HEADPHONES:
			deck_prop = _desk.get_node("PlayerHeadphones")
		Run.Target.ITEM:
			for prop in _desk.get_node("PlayerTray").get_children():
				if prop is ItemProp and prop.item == run.item() and not prop.is_queued_for_deletion():
					deck_prop = prop
					break
	if deck_prop != null:
		_active_area = deck_prop
		deck_prop.is_enabled = true
		deck_prop.hover_changed.connect(_restore_tint)
		_lit_model = deck_prop.get_node("Look")
		var focus_weight := 0.50 if run.lesson_index == 0 else 0.35
		_camera.focus_on(deck_prop.global_position + Vector3.UP * 0.09, focus_weight)
	else:
		_active_area = _inspections[run.target()]
		_active_area.input_ray_pickable = true
		_lit_model = _active_area.get_parent()
		var focus_weight := 0.54 if run.target() == Run.Target.LAMP else 0.36
		_camera.focus_on(_active_area.global_position, focus_weight)
	_restore_tint(false)


func clear() -> void:
	if _active_area is ClickableProp:
		_active_area.hover_changed.disconnect(_restore_tint)
		_active_area.is_enabled = false
	elif _active_area != null:
		_active_area.input_ray_pickable = false
	if is_instance_valid(_lit_model):
		ModelTint.apply(_lit_model, null)
	_active_area = null
	_lit_model = null


func _restore_tint(_hovered: bool) -> void:
	ModelTint.apply(_lit_model, _cue_tint)


func _pick_volume(model: Node3D, extent: Vector3, center: Vector3) -> Area3D:
	var area := Area3D.new()
	area.position = center
	area.collision_mask = 0
	area.input_ray_pickable = false
	var box := BoxShape3D.new()
	box.size = extent
	var shape := CollisionShape3D.new()
	shape.shape = box
	area.add_child(shape)
	model.add_child(area)
	area.input_event.connect(_on_inspection)
	return area


func _on_inspection(
	_camera_node: Node, event: InputEvent, _hit: Vector3, _normal: Vector3, _shape_index: int
) -> void:
	if event is InputEventMouseButton and event.pressed and event.button_index == MOUSE_BUTTON_LEFT:
		inspected.emit()
