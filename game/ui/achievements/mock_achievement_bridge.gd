extends Node
## Local achievement bridge for the preview, with decoded packets emitted as a signal.

signal message(packet: Dictionary)

const CATALOG := preload("res://ui/achievements/achievement_catalog.gd")
const FIXTURE_GAME := "9007199254740993"
const MAX_GAME_ID := "115792089237316195423570985008687907853269984665640564039457584007913129639935"

var _items: Dictionary[int, Dictionary] = {}
var _qualifying_modes: Dictionary[int, Dictionary] = {}
var _claiming := false


func seed(owned_ids: Array) -> void:
	_qualifying_modes.clear()
	var english := TranslationServer.get_translation_object("en")
	for id: int in CATALOG.ENTRIES:
		var definition: Dictionary = CATALOG.ENTRIES[id]
		var owned := owned_ids.has(id)
		_items[id] = {
			"id": id, "key": definition.key, "title": english.get_message(CATALOG.title_key(id)),
			"rarity": definition.rarity.capitalize(), "kind": int(definition.game),
			"owned": owned, "claimable": false, "tokenId": str(id) if owned else null,
			"claimedAt": 1796947200 if owned else null, "gameId": null, "mode": null,
		}


func loadAchievements() -> void:
	message.emit({"type": "achievements", "items": _items.values().duplicate(true)})


func claimAchievement(id: Variant, gameId: Variant = null, mode: Variant = null) -> void:
	if _claiming:
		_emit_error("ERR_BUSY")
		return
	var achievement_id := _catalog_id(id)
	var item: Dictionary = _items.get(achievement_id, {})
	if item.is_empty() or not _valid_claim_arguments(item.kind, gameId, mode):
		_emit_error("ERR_INPUT")
		return
	if not item.claimable or item.owned:
		_emit_error("ERR_TX_FAILED")
		return
	if item.kind == 1:
		var modes: Array = _qualifying_modes[achievement_id].get(gameId.lstrip("0"), [])
		if mode == null and modes.size() > 1:
			_emit_error("ERR_INPUT")
			return
		if modes.is_empty() or (mode != null and not modes.has(mode)):
			_emit_error("ERR_TX_FAILED")
			return
	_claiming = true
	await get_tree().create_timer(0.35).timeout
	_claiming = false
	item.owned = true
	item.claimable = false
	item.tokenId = str(achievement_id)
	item.claimedAt = int(Time.get_unix_time_from_system())
	item.gameId = null
	item.mode = null
	loadAchievements()
	message.emit({"type": "idle", "command": "claimAchievement"})


func finish_mock_game(id: int, game_id := FIXTURE_GAME, mode := "pve") -> void:
	var item: Dictionary = _items[id]
	if item.owned:
		return
	item.claimable = true
	if item.kind == 1:
		var games: Dictionary = _qualifying_modes.get_or_add(id, {})
		var modes: Array = games.get_or_add(game_id, [])
		if not modes.has(mode):
			modes.append(mode)
		item.gameId = game_id
		item.mode = mode
	message.emit({"type": "achievementUnlockable", "id": id, "gameId": game_id, "mode": mode})


func _catalog_id(id: Variant) -> int:
	if id is int:
		return id
	if id is String and id.length() <= 78 and _is_decimal(id):
		var significant: String = id.lstrip("0")
		if significant.length() <= 3:
			return significant.to_int()
	return 0


func _valid_claim_arguments(kind: int, game_id: Variant, mode: Variant) -> bool:
	if kind == 0:
		return game_id == null and mode == null
	if not game_id is String or game_id.length() > MAX_GAME_ID.length() or not _is_decimal(game_id):
		return false
	var significant: String = game_id.lstrip("0")
	return not significant.is_empty() and (
		significant.length() < MAX_GAME_ID.length() or significant <= MAX_GAME_ID
	) and (mode == null or mode in ["pve", "pvp"])


func _is_decimal(value: String) -> bool:
	if value.is_empty():
		return false
	for digit in value:
		if digit < "0" or digit > "9":
			return false
	return true


func _emit_error(key: String) -> void:
	message.emit({
		"type": "error", "command": "claimAchievement", "message": key,
		"needsFunds": false, "requestId": null,
	})
