extends "res://tests/test_case.gd"

const GAME := "9007199254740993"


func _packet(stage: String, started: int, expected: int, side := 0) -> Dictionary:
	return {"mode": "pve", "gameId": GAME, "stage": stage, "side": side,
		"startedAt": started, "expectedMs": expected}


func test_transport_accepts_new_stages_and_rejects_old_packets() -> void:
	var progress := TransportProgress.new()
	progress.bind("pve", GAME)
	progress.commit(0, 100)
	check_equal(progress.stage, "tx", "local intent starts the transport")
	check(progress.apply(_packet("block", 1000, 12000), 1250, 350), "broadcast activates block contact")
	check(not progress.apply(_packet("tx", 999, 1500), 1300, 400), "older packet is ignored")
	check(not progress.apply(_packet("block", 1000, 12000), 1400, 500), "duplicate cannot reset timer")
	check(progress.apply(_packet("kms", 2000, 5000), 2000, 1100), "decryption follows inclusion")
	check(progress.apply(_packet("rx", 7000, 8000), 7000, 6100), "return follows decrypt")
	check(progress.apply(_packet("kms", 9000, 5000, 1), 9100, 8200), "a new commitment can return to KMS")
	check_equal(progress.side, 1, "entity owns the new stage")
	check_equal(progress.elapsed_ms(8200), 100, "delivery delay counts toward the stage")


func test_estimate_expiry_holds_contact_until_explicit_clear() -> void:
	var progress := TransportProgress.new()
	progress.bind("pve", GAME)
	progress.apply(_packet("kms", 1000, 5000), 2000, 1000)
	check(not progress.overdue(4999), "estimate is still open before its limit")
	check(progress.overdue(5000), "estimate goes overdue at its limit")
	check_equal(progress.stage, "kms", "an overrun never advances the stage")
	check_equal(progress.elapsed_ms(12000), 12000, "elapsed time keeps increasing")
	check(progress.apply(_packet("clear", 14000, 0), 14000, 13000), "the bridge can end an overrun")
	check_equal(progress.stage, "", "the relay is clear")
	check(not progress.apply(_packet("rx", 13000, 8000), 14000, 13000), "late work cannot reopen a cleared relay")
