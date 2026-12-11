class_name ItemProp
extends ClickableProp
## One item lying on the desk. A prop is made for one item and freed when
## the item leaves the desk.

const SLIDE_SECONDS := 0.3
const DROP_SECONDS := 0.35
const VANISH_SECONDS := 0.35

var item: Item.Type
var is_dimmed := false
## The imported model, for moves that animate its parts.
var model: Node3D


## Call once, after the prop has entered the tree.
func setup(for_item: Item.Type) -> void:
	item = for_item
	tag_text = ItemLook.NAMES[item]
	model = ItemLook.MODELS[item].instantiate()
	_look.add_child(model)


func set_state(dimmed: bool, clickable: bool) -> void:
	is_dimmed = dimmed
	is_enabled = clickable


## Stops reacting to the pointer, for a prop that is being acted out.
func detach() -> void:
	input_ray_pickable = false
	is_dimmed = false
	is_enabled = false


func slide_to(x: float) -> void:
	if is_equal_approx(position.x, x):
		return
	create_tween().tween_property(self, "position:x", x, SLIDE_SECONDS).set_trans(Tween.TRANS_CUBIC)


## Falls onto the desk from above, for an item just drawn.
func drop_in() -> void:
	_look.position.y = 0.25
	_look.scale = Vector3.ONE * 0.3
	var tween := create_tween().set_parallel()
	tween.tween_property(_look, "position:y", 0.0, DROP_SECONDS).set_trans(Tween.TRANS_BOUNCE).set_ease(Tween.EASE_OUT)
	tween.tween_property(_look, "scale", Vector3.ONE, DROP_SECONDS * 0.6)


## Flies to `target` in world space along an arc `arc_height` high.
func fly_to(target: Vector3, seconds: float, arc_height := 0.08) -> void:
	var start := global_position
	var tween := create_tween()
	tween.tween_method(
		func(progress: float) -> void:
			global_position = start.lerp(target, progress) + Vector3.UP * sin(progress * PI) * arc_height,
		0.0, 1.0, seconds
	).set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_IN_OUT)
	await tween.finished


## Trembles in place, as something drawing a lot of current does.
func tremble(seconds: float) -> void:
	var rest := _look.position
	var tween := create_tween()
	tween.tween_method(
		func(_progress: float) -> void:
			_look.position = rest + Vector3(randf_range(-1, 1), randf_range(-1, 1), randf_range(-1, 1)) * 0.004,
		0.0, 1.0, seconds
	)
	await tween.finished
	_look.position = rest


## Shrinks away and frees the prop: the item is spent.
func vanish() -> void:
	var tween := create_tween().set_parallel()
	tween.tween_property(_look, "scale", Vector3.ONE * 0.02, VANISH_SECONDS).set_ease(Tween.EASE_IN).set_trans(Tween.TRANS_BACK)
	tween.tween_property(_look, "position:y", _look.position.y + 0.05, VANISH_SECONDS)
	await tween.finished
	queue_free()


func _refresh_look() -> void:
	super()
	if is_dimmed and not (is_hovered and is_enabled):
		ModelTint.apply(_look, ModelTint.DIMMED)
