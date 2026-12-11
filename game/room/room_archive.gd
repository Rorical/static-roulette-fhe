extends "res://ui/achievements/achievement_collection.gd"
## Associates archive commands with their originating wallet until they drain.

signal cue_changed(lit: bool)

var _dispatch: Callable
var _load_generation := -1
var _claim_generation := -1
var _load_queued := false
var _wallet_address: Variant
var _result := ""
var _unlock_games: Dictionary[String, int] = {}
var _cue := false


func bind_room(world: SubViewportContainer, dispatch: Callable, contract_address: String) -> void:
	_dispatch = dispatch
	var placement := Transform3D(Basis(Vector3.UP, deg_to_rad(-48.0)), Vector3(2.45, 0.82, -2.48))
	mount(world.get_node("Viewport"), placement, _load_collection, _claim_tape, contract_address)
	inspection_changed.connect(_acknowledge)


func apply_packet(message: Dictionary, current_desk := false) -> void:
	match message.type:
		"wallet":
			if _wallet_address != message.address:
				_wallet_address = message.address
				retire_result()
				reset_wallet()
		"achievementClaimRecovered":
			if message.address == _wallet_address:
				if _load_generation != -1 or _claim_generation != -1:
					_load_queued = true
				else:
					reload_collection()
		"achievements":
			if _load_generation != -1:
				_finish_load(message)
			elif _claim_generation != -1:
				receive_bridge_message(message, _claim_generation)
		"achievementUnlockable":
			receive_bridge_message(message, wallet_generation(), false)
			var id := int(message.id)
			if not current_desk or not _can_claim(id):
				return
			var game := _game_key(message.mode, message.gameId)
			if not _unlock_games.has(game):
				_unlock_games[game] = id
			if game == _result and not _open:
				_light_cue(id)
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
	if not _open and _unlock_games.has(_result):
		_light_cue(_unlock_games[_result])


func retire_result() -> void:
	_result = ""
	_unlock_games.clear()
	_rack.clear_unlock()
	_set_cue(false)


func _light_cue(id: int) -> void:
	_announce_unlock(id)
	_set_cue(true)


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
		if _loading:
			_load_collection()
		else:
			reload_collection()


func _acknowledge(open: bool) -> void:
	if open:
		_unlock_games.clear()
		_rack.clear_unlock()
		_set_cue(false)


func _set_cue(lit: bool) -> void:
	if _cue == lit:
		return
	_cue = lit
	cue_changed.emit(lit)
