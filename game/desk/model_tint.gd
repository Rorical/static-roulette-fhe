class_name ModelTint
extends RefCounted
## Darkens or lightens a whole imported model without touching its materials,
## by laying one extra material over every mesh in it.

const DIMMED := preload("res://desk/tint_dimmed.tres")
const HIGHLIGHTED := preload("res://desk/tint_highlighted.tres")


## Pass null to remove the tint.
static func apply(model: Node, tint: Material) -> void:
	for mesh: MeshInstance3D in model.find_children("*", "MeshInstance3D", true, false):
		mesh.material_overlay = tint
