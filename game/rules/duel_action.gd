class_name DuelAction
extends RefCounted
## One decision by the side whose turn it is.

enum Kind { USE_ITEM, PLAY_TO_SPEAKER, PLAY_TO_HEADPHONES }

var kind: Kind
## Only meaningful when `kind` is USE_ITEM.
var item: Item.Type


static func use_item(item_to_use: Item.Type) -> DuelAction:
	var action := DuelAction.new()
	action.kind = Kind.USE_ITEM
	action.item = item_to_use
	return action


static func play_to_speaker() -> DuelAction:
	var action := DuelAction.new()
	action.kind = Kind.PLAY_TO_SPEAKER
	return action


static func play_to_headphones() -> DuelAction:
	var action := DuelAction.new()
	action.kind = Kind.PLAY_TO_HEADPHONES
	return action
