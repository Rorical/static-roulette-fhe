extends Node3D
## Instance terminal.tscn inside the room's 3D viewport and bind_view(world_container).
## Connect command_requested(command, args) to the JS bridge. Dispatch wallet,
## session, leaderboard and roll dictionaries through apply_message(message).
## Call command_failed(command, message_key) for the corresponding failed command.
## Call reload_leaderboard() after wiring the bridge to populate the physical screen.
## inspect(open) switches cameras and inspection_changed(open) reports ownership.
## SeedRevealed arrives as {type: "roll", gameId, kind, seed, txHash}. IDs and seeds
## are decimal strings. Route the active game's roll or send seed: null to clear it.
## Wallet commands: connectWallet, faucet, revealBalance, fund, approveOperator(mode).
## Leaderboard command: loadLeaderboard(offset, limit, mode), mode "pve" or "pvp".
## Use explorer_tx_base for the deployed chain's Etherscan transaction URL prefix.

signal command_requested(command: String, args: Array)
signal inspection_changed(open: bool)

const Board := preload("res://ui/board/leaderboard.gd")
const Wallet := preload("res://ui/wallet/wallet_readout.gd")
const Roll := preload("res://ui/board/roll_readout.gd")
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
var _page_requested := false
var _player: Variant = null
var _ignore_release := false

@onready var _screen: SubViewport = $Screen
@onready var _board: Board = $Screen/Leaderboard
@onready var _wallet: Wallet = $Screen/Wallet
@onready var _roll: Roll = $Screen/Roll
@onready var _glass: MeshInstance3D = $Glass
@onready var _camera: Camera3D = $InspectionCamera


func _ready() -> void:
	var glass_material := _glass.material_override.duplicate() as ShaderMaterial
	glass_material.set_shader_parameter("picture", _screen.get_texture())
	_glass.material_override = glass_material
	_board.load_requested.connect(_request_page)
	_board.roll_requested.connect(_roll.toggle)
	_board.exit_requested.connect(inspect.bind(false))
	_wallet.command_requested.connect(_request_wallet)
	_roll.transaction_requested.connect(_open_transaction)


func bind_view(world_container: SubViewportContainer) -> void:
	_world_view = world_container
	if _pointer == null:
		# Read original window coordinates before SubViewportContainer scales the event.
		_pointer = PointerRelay.new()
		_pointer.route = _route_input
		_world_view.add_child(_pointer)
		_world_view.resized.connect(_fit_camera)
	_fit_camera()


func _exit_tree() -> void:
	if is_instance_valid(_pointer):
		_pointer.queue_free()


func inspect(open: bool) -> void:
	if _world_view == null or _inspecting == open:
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
	_board.reload()


func apply_message(message: Dictionary) -> void:
	match message.type:
		"wallet":
			_wallet.apply_wallet(message)
			_update_player(message.address if message.connected else null)
		"session":
			_wallet.set_session_funded(message.funded)
		"leaderboard":
			_board.apply_leaderboard(message)
		"roll":
			_roll.apply_roll(message)
			_board.set_roll_available(_roll.has_roll())


func command_failed(command: String, message_key := "") -> void:
	match command:
		"loadLeaderboard":
			_board.load_failed()
		"connectWallet", "faucet", "approveOperator", "revealBalance", "fund":
			_wallet.command_failed(message_key)


func _update_player(player: Variant) -> void:
	if _player == player:
		return
	_player = player
	_board.clear_player_rank()
	if _page_requested:
		reload_leaderboard.call_deferred()


func _request_page(offset: int, limit: int, mode: String) -> void:
	_page_requested = true
	command_requested.emit("loadLeaderboard", [offset, limit, mode])


func _request_wallet(command: String, args: Array) -> void:
	command_requested.emit(command, args)


func _open_transaction(tx_hash: String) -> void:
	OS.shell_open(explorer_tx_base + tx_hash)


func _fit_camera() -> void:
	if _world_view == null:
		return
	var aspect := _world_view.size.x / maxf(_world_view.size.y, 1.0)
	var wide := smoothstep(0.75, 1.7, aspect)
	var distance := lerpf(1.07, 3.5, wide)
	var half_height := maxf(lerpf(0.93, 1.06, wide), 0.745 / maxf(aspect, 0.01))
	_camera.fov = rad_to_deg(2.0 * atan(half_height / distance))
	# Keep the phone centered on the terminal and put the entity beside it on wide screens.
	var shift := clampf(half_height * aspect - 0.82, 0.0, 1.06)
	_camera.position = Vector3(shift, -0.08 * wide, GLASS_DEPTH + distance)


func _route_input(event: InputEvent) -> void:
	if _world_view == null or not is_visible_in_tree():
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
	var button := event as InputEventMouseButton
	var left := button != null and button.button_index == MOUSE_BUTTON_LEFT
	if not _inspecting:
		if left and button.pressed and Rect2(Vector2.ZERO, _screen.size).has_point(point):
			get_window().set_input_as_handled()
			_ignore_release = true
			inspect(true)
		return
	get_window().set_input_as_handled()
	if left and not button.pressed and _ignore_release:
		_ignore_release = false
		return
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
