class_name TransportProgress
extends RefCounted
## Drive the readout from ordered bridge observations. The estimate is a
## meter scale. Only a packet or a desk lifecycle change can advance it.

const STAGES := ["tx", "block", "kms", "rx", "peer", "clear"]

var stage := ""
var side := -1
var expected_ms := 0

var _mode := ""
var _game_id := ""
var _stamp := -1
var _started_ticks := 0


func bind(mode: String, game_id: String) -> void:
	if _mode == mode and _game_id == game_id:
		return
	_mode = mode
	_game_id = game_id
	_stamp = -1
	clear()


func commit(seat: int, ticks_ms: int) -> void:
	stage = "tx"
	side = seat
	expected_ms = 0
	_started_ticks = ticks_ms


func apply(packet: Dictionary, unix_ms: int, ticks_ms: int) -> bool:
	if _game_id.is_empty() or packet.gameId != _game_id or packet.mode != _mode:
		return false
	var stamp := int(packet.startedAt)
	if stamp <= _stamp or packet.stage not in STAGES:
		return false
	_stamp = stamp
	if packet.stage == "clear":
		clear()
	else:
		stage = packet.stage
		side = int(packet.side)
		expected_ms = int(packet.expectedMs)
		_started_ticks = ticks_ms - maxi(0, unix_ms - stamp)
	return true


func elapsed_ms(ticks_ms: int) -> int:
	return maxi(0, ticks_ms - _started_ticks) if not stage.is_empty() else 0


func overdue(ticks_ms: int) -> bool:
	return expected_ms > 0 and elapsed_ms(ticks_ms) >= expected_ms


func clear() -> void:
	stage = ""
	side = -1
	expected_ms = 0
