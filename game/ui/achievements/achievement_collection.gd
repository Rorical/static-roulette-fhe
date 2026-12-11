extends Control
## Presents the mounted archive and consumes the shared bridge's achievement packets.

signal inspection_changed(is_open: bool)

const CATALOG := preload("res://ui/achievements/achievement_catalog.gd")
const RACK := preload("res://props/achievements/archive_rack.tscn")
const RACK_SCRIPT := preload("res://props/achievements/archive_rack.gd")
const FRAME := preload("res://ui/achievements/archive_controls.gd")

var _rack: RACK_SCRIPT
var _camera: Camera3D
var _room_camera: Camera3D
var _controls: FRAME
var _load_command: Callable
var _claim_command: Callable
var _token_page := ""
var _items: Dictionary[int, Dictionary] = {}
var _announced: Dictionary[int, bool] = {}
var _selected := 1
var _claim_pending := 0
var _failed_claim := 0
var _open := false
var _loading := false
var _reload := false


func _ready() -> void:
	_controls = FRAME.new()
	_controls.entered.connect(open_collection)
	_controls.exited.connect(close_collection)
	_controls.inspected.connect(inspect)
	_controls.activated.connect(_activate)
	add_child(_controls)
	_controls.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	hide()


func _exit_tree() -> void:
	if is_instance_valid(_room_camera) and is_instance_valid(_camera) and _camera.current:
		_room_camera.make_current()
	if is_instance_valid(_rack):
		_rack.queue_free()


## Call after adding the collection to the room's full-rect UI layer.
func mount(
	room: SubViewport, placement: Transform3D, load_command: Callable, claim_command: Callable,
	contract_address: String, explorer_origin := "https://sepolia.etherscan.io"
) -> void:
	_load_command = load_command
	_claim_command = claim_command
	if contract_address.length() == 42 and contract_address.is_valid_hex_number(true):
		_token_page = "%s/nft/%s/" % [explorer_origin.trim_suffix("/"), contract_address]
	_rack = RACK.instantiate()
	room.add_child(_rack)
	_rack.global_transform = placement
	_camera = Camera3D.new()
	_camera.keep_aspect = Camera3D.KEEP_WIDTH
	_camera.fov = 56.0
	_camera.near = 0.03
	_rack.add_child(_camera)
	show()
	_refresh()


func open_collection() -> void:
	if _open or not is_instance_valid(_rack):
		return
	_room_camera = _rack.get_viewport().get_camera_3d()
	_open = true
	mouse_filter = Control.MOUSE_FILTER_STOP
	_position_camera()
	_camera.make_current()
	_refresh()
	inspection_changed.emit(true)
	reload_collection()


func close_collection() -> void:
	if not _open:
		return
	_open = false
	if is_instance_valid(_room_camera) and _camera.current:
		_room_camera.make_current()
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	_refresh()
	inspection_changed.emit(false)


func inspect(id: int) -> void:
	if not CATALOG.ENTRIES.has(id):
		return
	_selected = id
	_refresh()


func reload_collection() -> void:
	if _loading:
		_reload = true
		return
	_loading = true
	_load_command.call()


## Clears the previous wallet's collection. Call on owner or chain changes.
func reset_wallet() -> void:
	_items.clear()
	_announced.clear()
	_claim_pending = 0
	_failed_claim = 0
	_selected = 1
	_refresh()
	reload_collection()


## Forward decoded packets from the existing bridge poller.
func receive_bridge_message(message: Dictionary) -> void:
	match message.get("type"):
		"achievements":
			_apply_snapshot(message.items)
			_finish_load()
		"achievementUnlockable":
			_show_unlock(message)
		"idle", "error":
			match message.get("command"):
				"claimAchievement":
					_failed_claim = _claim_pending if message.type == "error" else 0
					_claim_pending = 0
					_refresh()
				"loadAchievements":
					_finish_load()


func _notification(what: int) -> void:
	if what == NOTIFICATION_TRANSLATION_CHANGED and is_instance_valid(_rack):
		_refresh()


func _process(_delta: float) -> void:
	if not is_instance_valid(_rack) or not is_visible_in_tree():
		return
	if _open:
		_position_camera()
	var active_camera := _rack.get_viewport().get_camera_3d()
	if active_camera != null:
		_controls.project(_rack, active_camera, _open)


func _shortcut_input(event: InputEvent) -> void:
	if _open and event.is_action_pressed("ui_cancel"):
		close_collection()
		get_viewport().set_input_as_handled()


func _position_camera() -> void:
	var window_width := float(get_window().size.x)
	var target_width := minf(window_width - 28.0, 692.0)
	target_width = minf(target_width, get_window().size.y * 1.02)
	var distance := RACK_SCRIPT.WIDTH * window_width / (2.0 * tan(deg_to_rad(_camera.fov / 2.0)) * target_width)
	_camera.position = Vector3(0.0, -0.083, 0.068 + distance)


func _apply_snapshot(items: Array) -> void:
	_items.clear()
	for item: Dictionary in items:
		var id := int(item.id)
		if CATALOG.ENTRIES.has(id) and CATALOG.ENTRIES[id].key == item.key:
			_items[id] = item
			if item.owned:
				_announced.erase(id)
	_refresh()


func _show_unlock(message: Dictionary) -> void:
	var id := int(message.id)
	if not CATALOG.ENTRIES.has(id):
		return
	var item: Dictionary = _items.get(id, {})
	if item.get("owned", false):
		return
	var changed := not _announced.has(id)
	if changed:
		_announced[id] = true
		_rack.signal_unlock(id)
		if not _open:
			_selected = id
	var updated := item.duplicate()
	updated.claimable = true
	if CATALOG.ENTRIES[id].game:
		updated.gameId = message.gameId
		updated.mode = message.mode
	_items[id] = updated
	_refresh()


func _finish_load() -> void:
	_loading = false
	if _reload:
		_reload = false
		reload_collection()


func _refresh() -> void:
	var owned_count := 0
	for id: int in CATALOG.ENTRIES:
		var item: Dictionary = _items.get(id, {})
		var owned: bool = item.get("owned", false)
		owned_count += int(owned)
		_rack.set_tape(id, owned, _can_claim(id))
	_rack.set_inspection(_open, _selected)
	var action := ""
	var link := _token_url()
	if not link.is_empty():
		action = "ACHIEVEMENTS_EXPLORER"
	elif _claim_pending == _selected:
		action = "ACHIEVEMENTS_CLAIMING"
	elif _can_claim(_selected):
		action = "ACHIEVEMENTS_RETRY" if _failed_claim == _selected else "ACHIEVEMENTS_CLAIM"
	_controls.update_display(
		_open, _selected, _items, owned_count, action, _claim_pending != 0 and link.is_empty()
	)


func _can_claim(id: int) -> bool:
	var item: Dictionary = _items.get(id, {})
	if item.get("owned", false) or not item.get("claimable", false):
		return false
	return not CATALOG.ENTRIES[id].game or (
		item.get("gameId") != null and item.get("mode") in ["pve", "pvp"]
	)


func _token_url() -> String:
	var item: Dictionary = _items.get(_selected, {})
	var token: Variant = item.get("tokenId")
	if _token_page.is_empty() or not item.get("owned", false) or not token is String:
		return ""
	return _token_page + token if _positive_decimal(token) else ""


func _positive_decimal(value: String) -> bool:
	if value.is_empty() or value.begins_with("0"):
		return false
	for digit in value:
		if digit < "0" or digit > "9":
			return false
	return true


func _activate() -> void:
	var link := _token_url()
	if not link.is_empty():
		OS.shell_open(link)
		return
	if _claim_pending != 0 or not _can_claim(_selected):
		return
	_claim_pending = _selected
	_failed_claim = 0
	_refresh()
	if CATALOG.ENTRIES[_selected].game:
		var item := _items[_selected]
		_claim_command.call(_selected, item.gameId, item.mode)
	else:
		_claim_command.call(_selected)
