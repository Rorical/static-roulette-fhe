class_name Tape
extends RefCounted
## One tape in the deck's queue.

enum Kind { WHITE_NOISE, CONTAMINATED, UNKNOWN }

var kind: Kind
## Set when an overwrite head turned this tape from white noise into contamination.
var was_overwritten := false
## The viewer has decrypted the overwrite result for this tape.
var overwrite_known := false
## Per side: whether that side has learned what this tape is.
var known_to: Array[bool] = [false, false]


func _init(tape_kind: Kind) -> void:
	kind = tape_kind
