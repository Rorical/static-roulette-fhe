extends RefCounted

const CASSETTE := preload("res://desk/cassette.tscn")
const METER := preload("res://desk/sanity_meter.tscn")
const ROOM_MODEL := preload("res://models/room.glb")
const SPEAKER := preload("res://models/horn_speaker.glb")
const HEADPHONES := preload("res://models/headphones.glb")

const ITEMS: Array[Item.Type] = [
	Item.Type.OSCILLOSCOPE, Item.Type.MONITOR_LOG, Item.Type.DEGAUSSER, Item.Type.OVERWRITE_HEAD,
	Item.Type.JAMMER, Item.Type.GRAPPLE_HOOK, Item.Type.AMP_KNOB, Item.Type.EARPLUGS,
]
const ITEM_NOTES := [
	["TRAINING_SCOPE_EFFECT", "TRAINING_SCOPE_PRIVACY"],
	["TRAINING_LOG_EFFECT", "TRAINING_LOG_PRIVACY"],
	["TRAINING_DEGAUSS_EFFECT", "TRAINING_DEGAUSS_PRIVACY"],
	["TRAINING_OVERWRITE_EFFECT", "TRAINING_OVERWRITE_PRIVACY"],
	["TRAINING_JAMMER_EFFECT", "TRAINING_JAMMER_PRIVACY"],
	["TRAINING_HOOK_EFFECT", "TRAINING_HOOK_PRIVACY"],
	["TRAINING_AMP_EFFECT", "TRAINING_AMP_PRIVACY"],
	["TRAINING_EARPLUGS_EFFECT", "TRAINING_EARPLUGS_PRIVACY"],
]
enum Prop { SPEAKER, HEADPHONES, WHITE_NOISE, CONTAMINATED, METER, OVERLOAD }
const PROPS := [
	["SPEAKER", "TRAINING_SPEAKER_EFFECT", "TRAINING_PLAY_PRIVACY"],
	["HEADPHONES", "TRAINING_HEADPHONES_EFFECT", "TRAINING_PLAY_PRIVACY"],
	["TRAINING_WHITE", "TRAINING_WHITE_EFFECT", "TRAINING_TAPE_PRIVACY"],
	["TRAINING_DIRTY", "TRAINING_DIRTY_EFFECT", "TRAINING_TAPE_PRIVACY"],
	["TUT_MANUAL_METERS", "TRAINING_METER_EFFECT", "TRAINING_METER_PRIVACY"],
	["TUT_MANUAL_OVERLOAD", "TRAINING_OVERLOAD_EFFECT", "TRAINING_OVERLOAD_PRIVACY"],
]


static func count() -> int:
	return ITEMS.size() + PROPS.size()


static func notes(index: int) -> Array:
	if index < ITEMS.size():
		return [ItemLook.NAMES[ITEMS[index]]] + ITEM_NOTES[index]
	return PROPS[index - ITEMS.size()]


static func model_at(index: int) -> Node3D:
	if index < ITEMS.size():
		return ItemLook.MODELS[ITEMS[index]].instantiate()
	match index - ITEMS.size():
		Prop.SPEAKER:
			return SPEAKER.instantiate()
		Prop.HEADPHONES:
			return HEADPHONES.instantiate()
		Prop.WHITE_NOISE, Prop.CONTAMINATED:
			return CASSETTE.instantiate()
		Prop.METER:
			return METER.instantiate()
		Prop.OVERLOAD:
			var room := ROOM_MODEL.instantiate()
			var beacon: Node3D = room.get_node("Beacon")
			room.remove_child(beacon)
			room.free()
			beacon.position = Vector3.ZERO
			return beacon
	return null


static func set_markings(model: Node3D, index: int) -> void:
	if model is Cassette:
		var white := index == ITEMS.size() + Prop.WHITE_NOISE
		model.show_marking(Cassette.Marking.WHITE_NOISE if white else Cassette.Marking.CONTAMINATED)
	elif model is SanityMeter:
		model.show_sanity(4, false)
		model.show_turn(true)
	elif index == ITEMS.size() + Prop.OVERLOAD:
		var bulb: MeshInstance3D = model.get_node("BeaconPivot/BeaconBulb")
		var red := StandardMaterial3D.new()
		red.albedo_color = Color("#e94722")
		red.emission_enabled = true
		red.emission = Color("#b91a08")
		bulb.material_override = red


static func illustration_path(index: int) -> String:
	return "res://props/manual/illustrations/%s.png" % ItemLook.NAMES[ITEMS[index]].trim_prefix("ITEM_").to_lower()
