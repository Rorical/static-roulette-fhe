class_name ItemTray
extends Node3D
## The row of items in front of one side, in the order the side holds them.

signal item_clicked(item: Item.Type)
signal prop_hover_changed(is_hovered: bool, prop: ClickableProp)

const PROP_SCENE := preload("res://desk/item_prop.tscn")
const SLOT_SPACING := 0.22

var _props: Array[ItemProp] = []


## Brings the row in line with `items`. The rules only ever remove items and
## add new ones at the end, so props are matched up in order: unmatched ones
## are removed, new items drop in at the end, and the rest close up.
func sync(items: Array[Item.Type], animate := true) -> void:
	var kept: Array[ItemProp] = []
	for prop in _props:
		if kept.size() < items.size() and prop.item == items[kept.size()]:
			kept.append(prop)
		else:
			prop.queue_free()
	for index in range(kept.size(), items.size()):
		var prop := _add_prop(items[index], index)
		if animate:
			prop.drop_in()
		kept.append(prop)
	_props = kept
	for slot in _props.size():
		if animate:
			_props[slot].slide_to(_slot_x(slot))
		else:
			_props[slot].position.x = _slot_x(slot)


## Call after `sync`; `slot` follows the order of the items given to it.
func set_state(slot: int, dimmed: bool, clickable: bool) -> void:
	_props[slot].set_state(dimmed, clickable)


func peek(item: Item.Type) -> ItemProp:
	for prop in _props:
		if prop.item == item:
			return prop
	return null


## Takes the first prop holding `item` off the row, the same one the rules
## remove, so it can be acted out. The caller is left to free it.
func take(item: Item.Type) -> ItemProp:
	var prop := peek(item)
	if prop:
		_props.erase(prop)
		prop.detach()
	return prop


func _add_prop(item: Item.Type, slot: int) -> ItemProp:
	var prop: ItemProp = PROP_SCENE.instantiate()
	prop.position.x = _slot_x(slot)
	add_child(prop)
	prop.setup(item)
	prop.clicked.connect(func() -> void: item_clicked.emit(prop.item))
	prop.hover_changed.connect(func(is_hovered: bool) -> void: prop_hover_changed.emit(is_hovered, prop))
	return prop


static func _slot_x(slot: int) -> float:
	return (slot - (Duel.ITEM_SLOTS - 1) / 2.0) * SLOT_SPACING
