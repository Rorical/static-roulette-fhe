extends Node
## Local achievement bridge for the preview, with decoded packets emitted as a signal.

signal message(packet: Dictionary)

const CATALOG := preload("res://ui/achievements/achievement_catalog.gd")
const FIXTURE_GAME := "9007199254740993"

var _items: Dictionary[int, Dictionary] = {}
var _claiming := false


func seed(owned_ids: Array) -> void:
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
	if not item.claimable or item.owned or not _matches_claim(item, gameId, mode):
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
	return (
		game_id is String and game_id.length() <= 78 and _is_decimal(game_id)
		and not game_id.lstrip("0").is_empty() and (mode == null or mode in ["pve", "pvp"])
	)


func _matches_claim(item: Dictionary, game_id: Variant, mode: Variant) -> bool:
	return item.kind == 0 or (
		item.gameId == game_id.lstrip("0") and (mode == null or item.mode == mode)
	)


func _is_decimal(value: String) -> bool:
	if value.is_empty():
		return false
	for digit in value:
		if digit < "0" or digit > "9":
			return false
	return true


func _emit_error(key: String) -> void:
	message.emit({"type": "error", "command": "claimAchievement", "message": key, "needsFunds": false})
