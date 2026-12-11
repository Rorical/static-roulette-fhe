class_name ItemLook
extends RefCounted
## How each item is shown on the desk.

const NAMES: Dictionary[Item.Type, String] = {
	Item.Type.OSCILLOSCOPE: "ITEM_OSCILLOSCOPE",
	Item.Type.MONITOR_LOG: "ITEM_MONITOR_LOG",
	Item.Type.DEGAUSSER: "ITEM_DEGAUSSER",
	Item.Type.OVERWRITE_HEAD: "ITEM_OVERWRITE_HEAD",
	Item.Type.JAMMER: "ITEM_JAMMER",
	Item.Type.GRAPPLE_HOOK: "ITEM_GRAPPLE_HOOK",
	Item.Type.AMP_KNOB: "ITEM_AMP_KNOB",
	Item.Type.EARPLUGS: "ITEM_EARPLUGS",
}

const MODELS: Dictionary[Item.Type, PackedScene] = {
	Item.Type.OSCILLOSCOPE: preload("res://models/oscilloscope.glb"),
	Item.Type.MONITOR_LOG: preload("res://models/monitor_log.glb"),
	Item.Type.DEGAUSSER: preload("res://models/degausser.glb"),
	Item.Type.OVERWRITE_HEAD: preload("res://models/overwrite_head.glb"),
	Item.Type.JAMMER: preload("res://models/jammer.glb"),
	Item.Type.GRAPPLE_HOOK: preload("res://models/grapple_hook.glb"),
	Item.Type.AMP_KNOB: preload("res://models/amp_knob.glb"),
	Item.Type.EARPLUGS: preload("res://models/earplugs.glb"),
}
