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
var _unlock_hints: Dictionary[int, Dictionary] = {}
var _selected := 1
var _wallet_generation := 0
var _claim_pending := 0
var _claim_blocked := false
var _failed_claim := 0
var _open := false
var _has_snapshot := false
var _loading := false
var _load_failed := false
var _verify_claim := false
var _reload_after_claim := false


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
	_rack.set_compact(false)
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
		return
	if _claim_pending != 0:
		_reload_after_claim = true
		return
	_loading = true
	_load_failed = false
	# A read sent after an unlock can recheck eligibility, which can change before minting.
	_unlock_hints.clear()
	_refresh()
	_load_command.call()


## Clears the previous wallet's collection. Call on owner or chain changes.
func reset_wallet() -> void:
	_wallet_generation += 1
	_items.clear()
	_announced.clear()
	_rack.clear_unlock()
	_claim_pending = 0
	_failed_claim = 0
	_has_snapshot = false
	_loading = false
	_load_failed = false
	_verify_claim = false
	_reload_after_claim = false
	_selected = 1
	reload_collection()


## Capture this when associating a bridge packet with its wallet session.
func wallet_generation() -> int:
	return _wallet_generation


## Forward decoded packets from the existing bridge poller.
func receive_bridge_message(message: Dictionary, generation := -1, announce_unlock := true) -> void:
	if generation != -1 and generation != _wallet_generation:
		return
	match message.get("type"):
		"achievements":
			_apply_snapshot(message.items)
			_has_snapshot = true
			if _loading:
				_loading = false
				_verify_claim = false
			_refresh()
		"achievementUnlockable":
			_show_unlock(message, announce_unlock)
		"idle", "error":
			match message.get("command"):
				"claimAchievement":
					_finish_claim(message.type == "error")
				"loadAchievements":
					if _loading and message.type == "error":
						_loading = false
						_load_failed = true
						_refresh()


func set_claim_blocked(blocked: bool) -> void:
	if _claim_blocked != blocked:
		_claim_blocked = blocked
		_refresh()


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
	var frame := CssWindow.size(get_window())
	_rack.set_compact(frame.aspect() < 0.82)
	var cabinet := _rack.face_bounds("Cabinet")
	var height := cabinet.size.y + 0.14
	var target_width := minf(frame.x - 28.0, 670.0)
	target_width = minf(target_width, (frame.y - 28.0) * cabinet.size.x / height)
	var distance := cabinet.size.x * frame.x / (2.0 * tan(deg_to_rad(_camera.fov / 2.0)) * target_width)
	_camera.position = Vector3(0.0, 0.032, 0.080 + distance)


func _apply_snapshot(items: Array) -> void:
	# Minted tapes are soulbound within a wallet session. A delayed read cannot unmint one.
	var snapshot: Dictionary[int, Dictionary] = {}
	for id: int in _items:
		if _items[id].get("owned", false):
			snapshot[id] = _items[id]
	for item: Dictionary in items:
		var id := int(item.id)
		if not CATALOG.ENTRIES.has(id) or CATALOG.ENTRIES[id].key != item.key:
			continue
		if item.owned:
			snapshot[id] = item
			_unlock_hints.erase(id)
		elif not snapshot.has(id):
			snapshot[id] = item
	for id: int in _unlock_hints:
		var item: Dictionary = snapshot.get(id, {})
		if not item.get("owned", false) and not item.get("claimable", false):
			snapshot[id] = _with_unlock(item, _unlock_hints[id])
	for id: int in _announced.keys():
		if not snapshot.get(id, {}).get("claimable", false):
			_announced.erase(id)
	_items = snapshot


func _show_unlock(message: Dictionary, announce: bool) -> void:
	var id := int(message.id)
	if not CATALOG.ENTRIES.has(id):
		return
	var item: Dictionary = _items.get(id, {})
	if item.get("owned", false):
		return
	_unlock_hints[id] = message
	_items[id] = _with_unlock(item, message)
	if announce:
		_announce_unlock(id)
	else:
		_refresh()


func _announce_unlock(id: int) -> void:
	if not _announced.has(id):
		_announced[id] = true
		_rack.signal_unlock(id)
		if not _open:
			_selected = id
	_refresh()


func _with_unlock(item: Dictionary, message: Dictionary) -> Dictionary:
	var updated := item.duplicate()
	updated.claimable = true
	if CATALOG.ENTRIES[int(message.id)].game:
		updated.gameId = message.gameId
		updated.mode = message.mode
	return updated


func _finish_claim(failed: bool) -> void:
	if _claim_pending == 0:
		return
	if failed and not _items.get(_claim_pending, {}).get("owned", false):
		_failed_claim = _claim_pending
		_verify_claim = true
	_claim_pending = 0
	var reload_requested := _reload_after_claim
	_reload_after_claim = false
	if reload_requested and not _verify_claim:
		reload_collection()
	else:
		_refresh()


func _refresh() -> void:
	var owned_count := 0
	for id: int in CATALOG.ENTRIES:
		var item: Dictionary = _items.get(id, {})
		var owned: bool = item.get("owned", false)
		owned_count += int(owned)
		_rack.set_tape(id, owned, _can_claim(id))
	_rack.set_inspection(_open, _selected)
	var action := ""
	var status := ""
	if _loading:
		status = "ACHIEVEMENTS_LOADING"
	elif _load_failed:
		status = "ACHIEVEMENTS_LOAD_FAILED"
	elif _verify_claim:
		status = "ACHIEVEMENTS_VERIFY_CLAIM"
	if _load_failed or _verify_claim:
		action = "ACHIEVEMENTS_REFRESH"
	elif not _token_url().is_empty():
		action = "ACHIEVEMENTS_EXPLORER"
	elif _claim_pending == _selected:
		action = "ACHIEVEMENTS_CLAIMING"
	elif _can_claim(_selected):
		action = "ACHIEVEMENTS_RETRY" if _failed_claim == _selected else "ACHIEVEMENTS_CLAIM"
	_controls.update_display(
		_open, _selected, _items, owned_count if _has_snapshot else -1, status, action,
		_loading or (_claim_pending != 0 and action != "ACHIEVEMENTS_EXPLORER")
		or (_claim_blocked and action in ["ACHIEVEMENTS_CLAIM", "ACHIEVEMENTS_RETRY"])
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
	if _loading:
		return
	if _load_failed or _verify_claim:
		reload_collection()
		return
	var link := _token_url()
	if not link.is_empty():
		OS.shell_open(link)
		return
	if _claim_blocked or _claim_pending != 0 or not _can_claim(_selected):
		return
	_claim_pending = _selected
	_failed_claim = 0
	_refresh()
	if CATALOG.ENTRIES[_selected].game:
		var item := _items[_selected]
		_claim_command.call(_selected, item.gameId, item.mode)
	else:
		_claim_command.call(_selected)
