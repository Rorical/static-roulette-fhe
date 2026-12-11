@tool
extends EditorScenePostImport
## Runs on every generated model as it is imported. The Blender scripts give
## each material a flat colour; this lays shared grime over all of them so
## the props and the room read as old equipment, worn the same way.

const GRIME := preload("res://rendering/grime.tres")
## Grime repeats this many times per metre, the same on every model.
const GRIME_SCALE := 2.0
## Colours are pulled this far towards grey, so the room shares one palette.
const DESATURATION := 0.2


func _post_import(scene: Node) -> Object:
	var worn: Dictionary[Material, Material] = {}
	for mesh: MeshInstance3D in scene.find_children("*", "MeshInstance3D", true, false):
		for surface in mesh.mesh.get_surface_count():
			var original := mesh.mesh.surface_get_material(surface) as StandardMaterial3D
			if original == null:
				continue
			if not worn.has(original):
				worn[original] = _wear(original)
			mesh.mesh.surface_set_material(surface, worn[original])
	return scene


func _wear(original: StandardMaterial3D) -> StandardMaterial3D:
	var material := original.duplicate() as StandardMaterial3D
	# Glass stays clean, and glowing parts must keep their colour to read.
	if material.transparency != BaseMaterial3D.TRANSPARENCY_DISABLED or material.emission_enabled:
		return material
	var color := material.albedo_color
	var grey := color.get_luminance()
	material.albedo_color = color.lerp(Color(grey, grey, grey, color.a), DESATURATION)
	material.uv1_triplanar = true
	material.uv1_world_triplanar = true
	material.uv1_scale = Vector3.ONE * GRIME_SCALE
	material.detail_enabled = true
	material.detail_albedo = GRIME
	material.detail_blend_mode = BaseMaterial3D.BLEND_MODE_MUL
	material.detail_uv_layer = BaseMaterial3D.DETAIL_UV_1
	# Worn patches are duller than clean ones.
	material.roughness_texture = GRIME
	material.roughness_texture_channel = BaseMaterial3D.TEXTURE_CHANNEL_RED
	return material
