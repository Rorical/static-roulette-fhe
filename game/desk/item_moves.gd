class_name ItemMoves
extends RefCounted
## How each item is seen to work when it is used. A move animates the item's
## prop, already taken off its tray, and frees it at the end. Moves only show
## what everyone at the desk could see; what an item tells its user alone is
## shown on the desk afterwards, and only to the player.

const SCOPE_SCREEN := preload("res://desk/scope_screen.gdshader")
const PULSE_COLOR := Color(1.0, 0.6, 0.2)

## Holds the detached props and effects of the active move.
var _stage := Node3D.new()
var _rack: TapeRack
var _speaker: SpeakerProp
var _trays: Array[ItemTray]
var _seats: Array[Marker3D]


func _init(stage: Node3D, rack: TapeRack, speaker: SpeakerProp, trays: Array[ItemTray], seats: Array[Marker3D]) -> void:
	stage.add_child(_stage)
	_rack = rack
	_speaker = speaker
	_trays = trays
	_seats = seats


## `tape` is the tape that was in the deck when the item was used; `target`
## is the opponent's prop a grapple hook took, if any.
func play(prop: ItemProp, side: int, tape: Tape, target: ItemProp) -> void:
	prop.reparent(_stage)
	if target:
		target.reparent(_stage)
	match prop.item:
		Item.Type.OSCILLOSCOPE:
			await _oscilloscope(prop, side, tape)
		Item.Type.MONITOR_LOG:
			await _monitor_log(prop)
		Item.Type.DEGAUSSER:
			await _degausser(prop, tape)
		Item.Type.OVERWRITE_HEAD:
			await _overwrite_head(prop)
		Item.Type.JAMMER:
			await _jammer(prop, side)
		Item.Type.GRAPPLE_HOOK:
			await _grapple_hook(prop, side, target)
		Item.Type.AMP_KNOB:
			await _amp_knob(prop)
		Item.Type.EARPLUGS:
			await _earplugs(prop, side)
	await prop.vanish()


func cancel() -> void:
	for effect: Node3D in _stage.get_children():
		effect.hide()
		effect.process_mode = Node.PROCESS_MODE_DISABLED
		effect.queue_free()


## Clipped on beside the deck, it draws the tape's waveform on its screen.
## The screen faces its user, so only the user can read it.
func _oscilloscope(prop: ItemProp, side: int, tape: Tape) -> void:
	await prop.fly_to(_rack.probe_point(side), 0.4)
	var screen := ShaderMaterial.new()
	screen.shader = SCOPE_SCREEN
	var is_contaminated := tape.kind == Tape.Kind.CONTAMINATED
	screen.set_shader_parameter(&"chaos", 1.0 if is_contaminated and side == Desk.PLAYER_SIDE else 0.0)
	(prop.model.get_node("Screen") as MeshInstance3D).material_override = screen
	await _wait(prop, 1.6)


## Opened, read, shut.
func _monitor_log(prop: ItemProp) -> void:
	var cover: Node3D = prop.model.get_node("CoverHinge")
	var tween := prop.create_tween()
	tween.tween_property(prop, "position:y", 0.05, 0.2)
	tween.tween_property(cover, "rotation:z", deg_to_rad(150.0), 0.35).set_trans(Tween.TRANS_CUBIC)
	tween.tween_interval(1.0)
	tween.tween_property(cover, "rotation:z", 0.0, 0.25).set_trans(Tween.TRANS_CUBIC)
	await tween.finished


## Held over the deck, it hums until the tape is thrown out of it.
func _degausser(prop: ItemProp, tape: Tape) -> void:
	await prop.fly_to(_rack.deck_point() + Vector3.UP * 0.1, 0.4)
	await prop.tremble(0.9)
	_rack.eject(tape)
	await _wait(prop, 0.4)


## Set down on the deck; its record lamp lights as it writes.
func _overwrite_head(prop: ItemProp) -> void:
	await prop.fly_to(_rack.deck_point() + Vector3.UP * 0.03, 0.4)
	var lamp: MeshInstance3D = prop.model.get_node("RecordLamp")
	var lit := StandardMaterial3D.new()
	lit.albedo_color = Color(0.5, 0.03, 0.02)
	lit.emission_enabled = true
	lit.emission = Color(1.0, 0.05, 0.02)
	lit.emission_energy_multiplier = 5.0
	lamp.material_override = lit
	var key: Node3D = prop.model.get_node("RecordKey")
	var tween := prop.create_tween()
	tween.tween_property(key, "position:y", key.position.y - 0.006, 0.08)
	tween.tween_interval(0.9)
	await tween.finished


## Rings of interference roll across the desk into the opponent's items.
func _jammer(prop: ItemProp, side: int) -> void:
	var tween := prop.create_tween()
	tween.tween_property(prop, "position:y", 0.04, 0.15)
	await tween.finished
	var opponent_tray := _trays[1 - side]
	for pulse in 3:
		_send_pulse(prop, opponent_tray.global_position)
		await _wait(prop, 0.22)
	await prop.tremble(0.5)


## Thrown across the desk, it snags one of the opponent's items and drags
## it back over the edge.
func _grapple_hook(prop: ItemProp, side: int, target: ItemProp) -> void:
	await prop.fly_to(target.global_position + Vector3.UP * 0.05, 0.45, 0.25)
	await _wait(prop, 0.15)
	var over_the_edge := _trays[side].global_position + _trays[side].global_basis.z * 0.45 + Vector3.UP * 0.15
	prop.fly_to(over_the_edge, 0.4, 0.15)
	await target.fly_to(over_the_edge, 0.4, 0.15)
	target.vanish()


## Wound from the bottom of the scale to the top.
func _amp_knob(prop: ItemProp) -> void:
	var knob: Node3D = prop.model.get_node("KnobPivot")
	var tween := prop.create_tween()
	tween.tween_property(prop, "position:y", 0.03, 0.15)
	tween.tween_property(knob, "rotation:y", deg_to_rad(-270.0), 0.7).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_IN)
	tween.tween_interval(0.3)
	await tween.finished
	_speaker.play_pulse()


## The plugs go to their user's ears.
func _earplugs(prop: ItemProp, side: int) -> void:
	var ears := _seats[side].global_position + Vector3.DOWN * 0.05
	var tween := prop.create_tween().set_parallel()
	for plug_name in [&"Plug0", &"Plug1"]:
		var plug: Node3D = prop.model.get_node(NodePath(plug_name))
		var start := plug.global_position
		tween.tween_method(
			func(progress: float) -> void:
				plug.global_position = start.lerp(ears, progress) + Vector3.UP * sin(progress * PI) * 0.1,
			0.0, 1.0, 0.6
		).set_trans(Tween.TRANS_SINE)
		tween.tween_property(plug, "scale", Vector3.ONE * 0.4, 0.6)
	await tween.finished


func _send_pulse(origin: Node3D, destination: Vector3) -> void:
	var ring := MeshInstance3D.new()
	var shape := TorusMesh.new()
	shape.inner_radius = 0.9
	shape.outer_radius = 1.0
	ring.mesh = shape
	var glow := StandardMaterial3D.new()
	glow.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	glow.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	glow.blend_mode = BaseMaterial3D.BLEND_MODE_ADD
	glow.albedo_color = PULSE_COLOR
	ring.material_override = glow
	_stage.add_child(ring)
	var start := origin.global_position + Vector3.UP * 0.12
	var end := destination + Vector3.UP * 0.06
	ring.global_position = start
	ring.scale = Vector3.ONE * 0.05
	var tween := ring.create_tween().set_parallel()
	tween.tween_property(ring, "global_position", end, 0.55)
	tween.tween_property(ring, "scale", Vector3.ONE * 0.35, 0.55)
	tween.tween_property(glow, "albedo_color:a", 0.0, 0.55).set_ease(Tween.EASE_IN)
	tween.chain().tween_callback(ring.queue_free)


func _wait(node: Node, seconds: float) -> void:
	var delay := node.create_tween()
	delay.tween_interval(seconds)
	await delay.finished
