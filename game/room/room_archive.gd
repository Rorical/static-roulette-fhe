extends "res://ui/achievements/achievement_collection.gd"
## Associates archive commands with their originating wallet until they drain.

const Face := preload("res://ui/board/terminal_face.gd")

var _dispatch: Callable
var _load_generation := -1
var _claim_generation := -1
var _load_queued := false
var _wallet_address: Variant
var _result := ""
var _unlock_games: Dictionary[String, bool] = {}
var _cue := false
var _key: Button


func bind_room(
	world: SubViewportContainer, dispatch: Callable, contract_address: String, navigation_theme: Theme
) -> void:
	_dispatch = dispatch
	var placement := Transform3D(Basis(Vector3.UP, -PI / 2.0), Vector3(2.70, 0.82, -2.39))
	mount(world.get_node("Viewport"), placement, _load_collection, _claim_tape, contract_address)
	_key = Face.button("ACHIEVEMENTS_ARCHIVE", Face.AMBER, 44)
	_key.theme = navigation_theme
	_key.pressed.connect(open_collection)
	add_child(_key)
	resized.connect(_fit_key)
	inspection_changed.connect(_acknowledge)
	_fit_key()


func apply_packet(message: Dictionary) -> void:
	match message.type:
		"wallet":
			if _wallet_address != message.address:
				_wallet_address = message.address
				_result = ""
				_unlock_games.clear()
				_set_cue(false)
				reset_wallet()
		"achievements":
			if _load_generation != -1:
				_finish_load(message)
			elif _claim_generation != -1:
				receive_bridge_message(message, _claim_generation)
		"achievementUnlockable":
			receive_bridge_message(message, wallet_generation())
			if not _can_claim(int(message.id)):
				return
			var game := _game_key(message.mode, message.gameId)
			_unlock_games[game] = true
			if game == _result:
				_set_cue(true)
		"idle", "error":
			match message.command:
				"claimAchievement":
					var generation := _claim_generation
					_claim_generation = -1
					receive_bridge_message(message, generation)
					_drain_load()
				"loadAchievements":
					if _load_generation != -1:
						_finish_load(message)


func present_result(mode: String, game_id: String) -> void:
	_result = _game_key(mode, game_id)
	_set_cue(_unlock_games.has(_result))


static func _game_key(mode: String, game_id: String) -> String:
	return "%s:%s" % [mode, game_id]


func _load_collection() -> void:
	if _claim_generation != -1 or _load_generation != -1:
		_load_queued = true
		return
	_load_generation = wallet_generation()
	_dispatch.call("loadAchievements", [])


func _claim_tape(id: int, game_id := "", mode := "") -> void:
	_claim_generation = wallet_generation()
	var arguments := [id] if game_id.is_empty() else [id, game_id, mode]
	_dispatch.call("claimAchievement", arguments)


func _finish_load(message: Dictionary) -> void:
	var generation := _load_generation
	_load_generation = -1
	receive_bridge_message(message, generation)
	_drain_load()


func _drain_load() -> void:
	if _load_queued and _load_generation == -1 and _claim_generation == -1:
		_load_queued = false
		_load_collection()


func _acknowledge(open: bool) -> void:
	if open:
		_unlock_games.clear()
		_set_cue(false)
	_key.visible = not open


func _set_cue(lit: bool) -> void:
	_cue = lit
	_key.text = "ACHIEVEMENTS_UNLOCKED" if _cue else "ACHIEVEMENTS_ARCHIVE"
	_fit_key()


func _fit_key() -> void:
	var units := maxf(1.0, size.x / 390.0) if size.x < size.y else 1.0
	_key.reset_size()
	_key.scale = Vector2.ONE * units
	_key.position = Vector2(size.x - (_key.size.x + 16.0) * units, 14.0 * units)
