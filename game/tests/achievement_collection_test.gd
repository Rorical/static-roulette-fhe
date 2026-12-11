extends "res://tests/test_case.gd"

const COLLECTION := preload("res://ui/achievements/achievement_collection.tscn")
const ARCHIVE := preload("res://ui/achievements/achievement_collection.gd")
const CATALOG := preload("res://ui/achievements/achievement_catalog.gd")
const MOCK := preload("res://ui/achievements/mock_achievement_bridge.gd")
const ADDRESS := "0x0000000000000000000000000000000000000001"
const GAME_ID := "9007199254740993"
const TOKEN_ID := "9007199254740995"
const GAME_ACHIEVEMENT := 9
const STATS_ACHIEVEMENT := 11

var _fixture: Node
var _archive: ARCHIVE
var _loads := 0
var _claims: Array[Array] = []


func test_stale_snapshot_after_claim_cannot_undo_ownership() -> void:
	_mount(_claim_game)
	_snapshot([_claimable_game()])
	_archive.inspect(GAME_ACHIEVEMENT)
	_archive._activate()
	_snapshot([_owned(GAME_ACHIEVEMENT)])
	_complete("claimAchievement")
	_snapshot([_claimable_game()])
	check_equal(_archive._controls._count.text, "01 / 11", "stale read preserves count")
	check(not _archive._can_claim(GAME_ACHIEVEMENT), "stale read cannot reoffer claim")
	check_equal(
		_archive._token_url(), "https://sepolia.etherscan.io/nft/%s/%s" % [ADDRESS, TOKEN_ID],
		"stale read preserves explorer link and the full decimal token ID"
	)
	_fixture.free()


func test_snapshot_started_before_unlock_preserves_eligibility() -> void:
	_mount(_claim_game)
	_archive.reload_collection()
	_archive.receive_bridge_message(_unlock(GAME_ACHIEVEMENT))
	_snapshot([_item(GAME_ACHIEVEMENT)])
	check(_archive._can_claim(GAME_ACHIEVEMENT), "in-flight read preserves the later unlock")
	check(_archive._rack._claimable[GAME_ACHIEVEMENT], "illuminated tape remains lit")
	_archive.reload_collection()
	_snapshot([_item(GAME_ACHIEVEMENT)])
	check(not _archive._can_claim(GAME_ACHIEVEMENT), "a fresh read can revoke unowned eligibility")
	_fixture.free()


func test_reset_wallet_rejects_old_snapshots_unlocks_and_claim_completions() -> void:
	_mount(_claim_game)
	var old_generation := _archive.wallet_generation()
	_snapshot([_owned(1), _claimable_game()])
	_archive.inspect(GAME_ACHIEVEMENT)
	_archive._activate()
	_archive.receive_bridge_message(_unlock(STATS_ACHIEVEMENT))
	_archive.reset_wallet()
	check_equal(_loads, 1, "wallet reset starts a fresh read")
	check_equal(_archive._controls._count.text, "– / 11", "new wallet ownership is unknown")
	check_equal(_archive._rack._cue_id, 0, "reset clears the previous wallet cue")
	_snapshot([_owned(1)], old_generation)
	_archive.receive_bridge_message(_unlock(STATS_ACHIEVEMENT), old_generation)
	check_equal(_archive._token_url(), "", "old wallet token remains hidden")
	check(not _archive._can_claim(STATS_ACHIEVEMENT), "old wallet unlock is discarded")
	_snapshot([_claimable_game()], _archive.wallet_generation())
	_archive.inspect(GAME_ACHIEVEMENT)
	_archive._activate()
	_complete("claimAchievement", "idle", old_generation)
	_complete("claimAchievement", "error", old_generation)
	check_equal(_archive._claim_pending, GAME_ACHIEVEMENT, "old completions cannot clear the new claim")
	check_equal(_claims.size(), 2, "new wallet can claim after its own read")
	_snapshot([_owned(GAME_ACHIEVEMENT)], _archive.wallet_generation())
	_complete("claimAchievement", "idle", _archive.wallet_generation())
	check_equal(_archive._claim_pending, 0, "current wallet claim completes")
	_fixture.free()


func test_double_claim_dispatches_once_and_defers_refresh() -> void:
	_mount(_claim_game)
	_snapshot([_claimable_game()])
	_archive.inspect(GAME_ACHIEVEMENT)
	_archive.reload_collection()
	_archive._activate()
	check(_claims.is_empty(), "claim waits for the in-flight read")
	_snapshot([_claimable_game()])
	_archive._activate()
	_archive._activate()
	_archive.reload_collection()
	check_equal(_claims, [[GAME_ACHIEVEMENT, GAME_ID, "pvp"]], "one claim with all three arguments")
	check_equal(_loads, 1, "refresh waits for the pending claim")
	_snapshot([_owned(GAME_ACHIEVEMENT)])
	check_equal(_loads, 1, "claim snapshot does not drain reads before idle")
	_complete("claimAchievement")
	check_equal(_loads, 2, "deferred refresh starts at claim completion")
	_fixture.free()


func test_unlock_for_owned_item_has_no_cue() -> void:
	_mount(_claim_game)
	_snapshot([_owned(GAME_ACHIEVEMENT)])
	_archive.receive_bridge_message(_unlock(GAME_ACHIEVEMENT))
	check_equal(_archive._rack._cue_id, 0, "no new cue for an owned tape")
	check_equal(_archive._selected, 1, "owned unlock leaves the current selection")
	check(not _archive._can_claim(GAME_ACHIEVEMENT), "no claim for an owned tape")
	_fixture.free()


func test_load_error_distinguishes_unknown_ownership_from_empty_collection() -> void:
	_mount(_claim_game)
	_archive.reload_collection()
	_complete("loadAchievements", "error")
	check_equal(_archive._controls._count.text, "– / 11", "failed first read leaves the count unknown")
	check_equal(_archive._controls._condition.text, tr("ACHIEVEMENTS_LOAD_FAILED"), "visible read failure")
	_archive._activate()
	check_equal(_loads, 2, "refresh action retries only the read")
	_snapshot([_item(GAME_ACHIEVEMENT)])
	check_equal(_archive._controls._count.text, "00 / 11", "successful empty snapshot displays zero")
	_fixture.free()


func test_claim_error_requires_read_before_retry_and_stats_claim_has_one_argument() -> void:
	_mount(_claim_stats)
	var claimable := _item(STATS_ACHIEVEMENT)
	claimable.claimable = true
	_archive.receive_bridge_message(_unlock(STATS_ACHIEVEMENT))
	_snapshot([claimable])
	_archive._activate()
	_complete("claimAchievement", "error")
	check_equal(_archive._controls._condition.text, tr("ACHIEVEMENTS_VERIFY_CLAIM"), "visible verification step")
	_archive._activate()
	_archive._activate()
	check_equal(_claims, [[STATS_ACHIEVEMENT]], "the verification action must not resubmit")
	_snapshot([claimable])
	check_equal(_archive._controls._action.text, tr("ACHIEVEMENTS_RETRY"), "read confirms a retry is available")
	_archive._activate()
	_complete("claimAchievement", "error")
	_archive._activate()
	_snapshot([_owned(STATS_ACHIEVEMENT)])
	check_equal(_archive._controls._action.text, tr("ACHIEVEMENTS_EXPLORER"), "read finds the token after claim error")
	check_equal(_claims, [[STATS_ACHIEVEMENT], [STATS_ACHIEVEMENT]], "no extra transaction after ownership is confirmed")
	_fixture.free()


func test_mock_reports_ambiguous_mode_and_invalid_uint256_input() -> void:
	var bridge := MOCK.new()
	var packets: Array[Dictionary] = []
	bridge.message.connect(packets.append)
	bridge.seed([])
	bridge.finish_mock_game(1, GAME_ID, "pve")
	bridge.finish_mock_game(1, GAME_ID, "pvp")
	bridge.claimAchievement(1, GAME_ID)
	bridge.claimAchievement(
		1, "115792089237316195423570985008687907853269984665640564039457584007913129639936", "pve"
	)
	var error := {
		"type": "error", "command": "claimAchievement", "message": "ERR_INPUT",
		"needsFunds": false, "requestId": null,
	}
	check_equal(packets.slice(2), [error, error], "mock matches the bridge error packets")
	bridge.free()


func _mount(claim: Callable) -> void:
	var tree := Engine.get_main_loop() as SceneTree
	_fixture = Node.new()
	tree.root.add_child(_fixture)
	var world := SubViewport.new()
	_fixture.add_child(world)
	world.add_child(Camera3D.new())
	_archive = COLLECTION.instantiate()
	_fixture.add_child(_archive)
	_archive.mount(world, Transform3D.IDENTITY, _load, claim, ADDRESS)


func _load() -> void:
	_loads += 1


func _claim_game(id: int, game_id: String, mode: String) -> void:
	_claims.append([id, game_id, mode])


func _claim_stats(id: int) -> void:
	_claims.append([id])


func _snapshot(items: Array, generation := -1) -> void:
	_archive.receive_bridge_message({"type": "achievements", "items": items}, generation)


func _complete(command: String, type := "idle", generation := -1) -> void:
	_archive.receive_bridge_message({"type": type, "command": command}, generation)


func _unlock(id: int) -> Dictionary:
	return {"type": "achievementUnlockable", "id": id, "gameId": GAME_ID, "mode": "pvp"}


func _item(id: int) -> Dictionary:
	var entry: Dictionary = CATALOG.ENTRIES[id]
	return {
		"id": id, "key": entry.key, "title": tr(CATALOG.title_key(id)), "rarity": entry.rarity,
		"kind": int(entry.game), "owned": false, "claimable": false, "tokenId": null,
		"claimedAt": null, "gameId": null, "mode": null,
	}


func _owned(id: int) -> Dictionary:
	var owned := _item(id)
	owned.owned = true
	owned.tokenId = TOKEN_ID
	owned.claimedAt = 1796947200
	return owned


func _claimable_game() -> Dictionary:
	var item := _item(GAME_ACHIEVEMENT)
	item.claimable = true
	item.gameId = GAME_ID
	item.mode = "pvp"
	return item
