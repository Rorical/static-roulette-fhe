extends Node3D
## Mount terminal.tscn in the room's 3D viewport and call bind_view(world_container).
## bind_bridge(dispatch) takes a synchronous dispatch(command, args) callback that
## returns the JS requestId for loadLeaderboard. Replies arrive later via apply_message.
## The host's director owns poll() and forwards wallet, session, deskReset, match,
## roll, leaderboard and command completions in order. Route board read errors here
## independently of desk errors. Serialize writes across views and use
## set_wallet_blocked() during other writes or wallet request recovery.
## Call reload_leaderboard() after binding to populate the physical screen.
## inspect(open) switches cameras. inspection_changed(open) reports input ownership.

signal inspection_changed(open: bool)

const Board := preload("res://ui/board/leaderboard.gd")
const Wallet := preload("res://ui/wallet/wallet_readout.gd")
const Roll := preload("res://ui/board/roll_readout.gd")
const PropEntry := preload("res://ui/prop_entry.gd")
const FACE_SIZE := Vector2(1.19, 1.5283)
const GLASS_DEPTH := 0.197


class PointerRelay extends Node:
	var route: Callable

	func _input(event: InputEvent) -> void:
		if route.is_valid():
			route.call(event)


@export var explorer_tx_base := "https://sepolia.etherscan.io/tx/"

var _world_view: SubViewportContainer
var _pointer: PointerRelay
var _room_camera: Camera3D
var _room_shrink := 1
var _inspecting := false
var _inspection_enabled := true
var _page_requested := false
var _game_mode := ""
var _game_id := ""
var _dispatch: Callable
var _entry: PropEntry
var _housing_bounds: AABB

@onready var _screen: SubViewport = $Screen
@onready var _board: Board = $Screen/Leaderboard
@onready var _wallet: Wallet = $Screen/Wallet
@onready var _roll: Roll = $Screen/Roll
@onready var _glass: MeshInstance3D = $Glass
@onready var _camera: Camera3D = $InspectionCamera
@onready var _housing: Node3D = $Housing


func _ready() -> void:
	var glass_material := _glass.material_override.duplicate() as ShaderMaterial
	glass_material.set_shader_parameter("picture", _screen.get_texture())
	_glass.material_override = glass_material
	_board.load_page = _request_page
	_board.roll_requested.connect(_roll.toggle)
	_board.exit_requested.connect(inspect.bind(false))
	_wallet.command_requested.connect(_request_wallet)
	_roll.transaction_requested.connect(_open_transaction)
	for mesh: MeshInstance3D in _housing.find_children("*", "MeshInstance3D", true, false):
		var bounds := (_housing.global_transform.affine_inverse() * mesh.global_transform) * mesh.get_aabb()
		_housing_bounds = bounds if not _housing_bounds.has_volume() else _housing_bounds.merge(bounds)


func bind_view(world_container: SubViewportContainer) -> void:
	_world_view = world_container
	if _pointer == null:
		# Read original window coordinates before SubViewportContainer scales the event.
		_pointer = PointerRelay.new()
		_pointer.route = _route_input
		_world_view.add_child(_pointer)
		_entry = PropEntry.new()
		_entry.accessibility_name = tr("BOARD_WALLET")
		_entry.pressed.connect(inspect.bind(true))
		_world_view.add_child(_entry)
		_world_view.resized.connect(_fit_camera)
	_fit_camera()


func bind_bridge(dispatch: Callable) -> void:
	_dispatch = dispatch
	set_wallet_blocked(not dispatch.is_valid())


func set_wallet_blocked(blocked: bool) -> void:
	_wallet.set_blocked(blocked)


func _exit_tree() -> void:
	if is_instance_valid(_pointer):
		_pointer.queue_free()
	if is_instance_valid(_entry):
		_entry.queue_free()


func _process(_delta: float) -> void:
	if not is_instance_valid(_entry):
		return
	var camera := get_viewport().get_camera_3d()
	if _inspection_enabled and not _inspecting and camera != null:
		_entry.project(_housing, camera, _housing_bounds)
	else:
		_entry.hide()


func set_inspection_enabled(enabled: bool) -> void:
	_inspection_enabled = enabled


func inspect(open: bool) -> void:
	if _world_view == null or _inspecting == open or (open and not _inspection_enabled):
		return
	_inspecting = open
	if open:
		_room_camera = get_viewport().get_camera_3d()
		_room_shrink = _world_view.stretch_shrink
		_world_view.stretch_shrink = 1
		_fit_camera()
		_camera.make_current()
		if not _page_requested:
			reload_leaderboard()
	else:
		_roll.hide()
		_room_camera.make_current()
		_world_view.stretch_shrink = _room_shrink
	inspection_changed.emit(open)


func reload_leaderboard() -> void:
	if _dispatch.is_valid():
		_board.reload()


func apply_message(message: Dictionary) -> void:
	match message.type:
		"wallet":
			if _wallet.apply_wallet(message):
				_set_game("", "")
				_board.clear_player_rank()
				if _page_requested:
					reload_leaderboard()
		"session":
			_wallet.set_session_funded(message.funded)
		"deskReset":
			_set_game("", "")
		"match":
			_set_game(message.mode, message.gameId)
		"leaderboard":
			_board.apply_leaderboard(message)
		"roll":
			if not _game_id.is_empty() and message.mode == _game_mode and message.gameId == _game_id:
				_roll.apply_roll(message)
				_board.set_roll_available(_roll.has_roll())
		"error":
			if message.command == "loadLeaderboard":
				_board.load_failed(message.requestId)
			elif message.requestId == null:
				_wallet.complete_command(message.command, message.message)
		"idle":
			_wallet.complete_command(message.command)


func _set_game(mode: String, game_id: String) -> void:
	if _game_mode == mode and _game_id == game_id:
		return
	_game_mode = mode
	_game_id = game_id
	_roll.clear()
	_board.set_roll_available(false)


func _request_page(offset: int, limit: int, mode: String) -> Variant:
	_page_requested = true
	return _dispatch.call("loadLeaderboard", [offset, limit, mode])


func _request_wallet(command: String, args: Array) -> void:
	_dispatch.call(command, args)


func _open_transaction(tx_hash: String) -> void:
	OS.shell_open(explorer_tx_base + tx_hash)


func _fit_camera() -> void:
	if _world_view == null:
		return
	var aspect := _world_view.size.x / maxf(_world_view.size.y, 1.0)
	var wide := smoothstep(0.75, 1.7, aspect)
	var distance := lerpf(1.07, 3.5, wide)
	# Leave room for the housing around the glass at both aspect extremes.
	var half_height := maxf(lerpf(0.93, 0.99, wide), 0.77 / maxf(aspect, 0.01))
	_camera.fov = rad_to_deg(2.0 * atan(half_height / distance))
	# Keep the phone centered on the terminal and put the entity beside it on wide screens.
	var shift := 0.16 * half_height * aspect * wide
	_camera.position = Vector3(shift, -0.045 * wide, GLASS_DEPTH + distance)


func _route_input(event: InputEvent) -> void:
	if not _inspecting or not _inspection_enabled or not is_visible_in_tree():
		return
	if event is InputEventMouse:
		_route_mouse(event)
	elif event is InputEventKey and _inspecting:
		get_window().set_input_as_handled()
		if event.pressed and event.keycode == KEY_ESCAPE:
			inspect(false)
		else:
			_screen.push_input(event)


func _route_mouse(event: InputEventMouse) -> void:
	var point := _screen_point(event.position)
	get_window().set_input_as_handled()
	var forwarded := event.duplicate() as InputEventMouse
	forwarded.position = point
	forwarded.global_position = point
	_screen.push_input(forwarded, true)


func _screen_point(window_point: Vector2) -> Vector2:
	var view := get_viewport()
	var camera := view.get_camera_3d()
	if camera == null:
		return Vector2(-1, -1)
	var container_point := _world_view.get_global_transform_with_canvas().affine_inverse() * window_point
	var view_point := container_point * view.get_visible_rect().size / _world_view.size
	var ray_origin := camera.project_ray_origin(view_point)
	var ray_direction := camera.project_ray_normal(view_point)
	var face := Plane(_glass.global_basis.z.normalized(), _glass.global_position)
	var world_hit: Variant = face.intersects_ray(ray_origin, ray_direction)
	if world_hit == null or face.distance_to(ray_origin) < 0.0:
		return Vector2(-1, -1)
	var local_hit := _glass.to_local(world_hit)
	var uv := Vector2(local_hit.x / FACE_SIZE.x + 0.5, 0.5 - local_hit.y / FACE_SIZE.y)
	return uv * Vector2(_screen.size)
