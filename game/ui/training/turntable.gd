extends SubViewportContainer
## The catalogue and the manual renders use the same isolated model stage.

const Catalog := preload("res://ui/training/training_catalog.gd")

var illustration := false
var stage := SubViewport.new()

var _pivot := Node3D.new()
var _pedestal := Node3D.new()
var _camera := Camera3D.new()
var _specimen: Node3D
var _touches: Dictionary[int, Vector2] = {}
var _zoom := 1.0
var _elevation := 0.48


func _ready() -> void:
	mouse_default_cursor_shape = Control.CURSOR_DRAG
	stretch = true
	stage.own_world_3d = true
	stage.transparent_bg = illustration
	stage.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	stage.msaa_3d = Viewport.MSAA_2X
	add_child(stage)

	var world := WorldEnvironment.new()
	world.environment = Environment.new()
	world.environment.background_mode = Environment.BG_COLOR
	world.environment.background_color = Color("#202925")
	world.environment.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	world.environment.ambient_light_color = Color("#d2dfce")
	world.environment.ambient_light_energy = 0.64
	stage.add_child(world)
	_light(Vector3(-48, -38, 0), Color("#ffdfaa"), 1.65, not illustration)
	_light(Vector3(-35, 145, 0), Color("#9bd2db"), 0.85)
	_light(Vector3(-20, 28, 0), Color("#f0f4e5"), 0.35)

	stage.add_child(_pivot)
	stage.add_child(_pedestal)
	_camera.projection = Camera3D.PROJECTION_ORTHOGONAL
	stage.add_child(_camera)
	_aim_camera()
	_camera.size = 2.55
	if not illustration:
		_add_platter(1.13, 0.13, -0.065, Color("#4b4b3d"))
		_add_platter(1.16, 0.04, -0.13, Color("#a58350"))
		_add_platter(1.20, 0.19, -0.24, Color("#333328"))
		_add_floor()


func show_model(index: int) -> void:
	if is_instance_valid(_specimen):
		_specimen.free()
	_specimen = Catalog.model_at(index)
	_pivot.add_child(_specimen)
	Catalog.set_markings(_specimen, index)
	var bounds := AABB()
	for mesh: MeshInstance3D in _specimen.find_children("*", "MeshInstance3D", true, false):
		var relative := _specimen.global_transform.affine_inverse() * mesh.global_transform
		var mesh_bounds := relative * mesh.get_aabb()
		bounds = mesh_bounds if not bounds.has_volume() else bounds.merge(mesh_bounds)
	var factor := 1.55 / bounds.size.length()
	_specimen.scale = Vector3.ONE * factor
	_specimen.position = -bounds.get_center() * factor
	_pedestal.position.y = -bounds.size.y * factor * 0.5 - 0.025
	_pivot.rotation_degrees.y = 29
	_elevation = 0.48
	_aim_camera()
	_zoom = 1.0
	zoom_by(1.0)


func zoom_by(factor: float) -> void:
	_zoom = clampf(_zoom * factor, 0.72, 1.85)
	_camera.size = (2.22 if illustration else 2.55) / _zoom


func _gui_input(event: InputEvent) -> void:
	if event is InputEventMouseButton:
		if event.pressed and event.button_index == MOUSE_BUTTON_WHEEL_UP:
			zoom_by(1.12)
		elif event.pressed and event.button_index == MOUSE_BUTTON_WHEEL_DOWN:
			zoom_by(1.0 / 1.12)
	elif event is InputEventMouseMotion and _touches.is_empty():
		if event.button_mask & MOUSE_BUTTON_MASK_LEFT:
			_rotate(event.relative)
	elif event is InputEventScreenTouch:
		if event.pressed:
			_touches[event.index] = event.position
		else:
			_touches.erase(event.index)
	elif event is InputEventScreenDrag and _touches.has(event.index):
		_drag_touch(event)
	elif event is InputEventMagnifyGesture:
		zoom_by(event.factor)


func _drag_touch(event: InputEventScreenDrag) -> void:
	if _touches.size() == 2:
		var fingers := _touches.keys()
		var other: int = fingers[0] if fingers[0] != event.index else fingers[1]
		var previous_distance := _touches[other].distance_to(_touches[event.index]) as float
		if previous_distance > 0.0:
			zoom_by(_touches[other].distance_to(event.position) / previous_distance)
	elif _touches.size() == 1:
		_rotate(event.relative)
	_touches[event.index] = event.position


func _rotate(relative: Vector2) -> void:
	var movement := relative * (110.0 / maxf(size.x, 1.0))
	_pivot.rotation_degrees.y += movement.x
	_elevation = clampf(_elevation + deg_to_rad(movement.y), 0.1, 1.25)
	_aim_camera()


func _aim_camera() -> void:
	var target := Vector3(0, -0.12, 0)
	_camera.position = target + Vector3(0, sin(_elevation), cos(_elevation)) * 4.0
	_camera.look_at(target)


func _light(angles: Vector3, color: Color, energy: float, casts_shadow := false) -> void:
	var lamp := DirectionalLight3D.new()
	lamp.rotation_degrees = angles
	lamp.light_color = color
	lamp.light_energy = energy
	lamp.shadow_enabled = casts_shadow
	stage.add_child(lamp)


func _add_platter(radius: float, height: float, y: float, color: Color) -> void:
	var cylinder := CylinderMesh.new()
	cylinder.top_radius = radius
	cylinder.bottom_radius = radius
	cylinder.height = height
	_add_surface(cylinder, _pedestal, y, color)


func _add_floor() -> void:
	var floor_mesh := PlaneMesh.new()
	floor_mesh.size = Vector2(30, 30)
	_add_surface(floor_mesh, stage, -1.15, Color("#242e29"))


func _add_surface(mesh: PrimitiveMesh, parent: Node, y: float, color: Color) -> void:
	var surface := StandardMaterial3D.new()
	surface.albedo_color = color
	surface.roughness = 0.84
	mesh.material = surface
	var instance := MeshInstance3D.new()
	instance.mesh = mesh
	instance.position.y = y
	parent.add_child(instance)
