extends SceneTree
## Run with a display so Godot can render the imported desk models:
## godot --path game --rendering-method gl_compatibility --script res://tools/render_manual_illustrations.gd

const Catalog := preload("res://ui/training/training_catalog.gd")
const Turntable := preload("res://ui/training/turntable.gd")


func _initialize() -> void:
	_render.call_deferred()


func _render() -> void:
	var turntable := Turntable.new()
	turntable.illustration = true
	turntable.size = Vector2(1024, 608)
	root.add_child(turntable)
	var error := DirAccess.make_dir_recursive_absolute("res://props/manual/illustrations")
	if error != OK:
		quit(1)
		return
	for index in Catalog.ITEMS.size():
		turntable.show_model(index)
		await process_frame
		await RenderingServer.frame_post_draw
		var picture := _frame_illustration(turntable.stage.get_texture().get_image())
		var path := Catalog.illustration_path(index)
		error = picture.save_png(path)
		if error != OK:
			push_error("Could not render %s: %s" % [path, error_string(error)])
			quit(1)
			return
	quit()


## Normalize the printed figures by visible silhouette, including thin items
## whose transparent margins are much larger than those of a tall model.
func _frame_illustration(render: Image) -> Image:
	var bounds := render.get_used_rect()
	var figure := render.get_region(bounds)
	var paper := Image.create_empty(512, 304, false, Image.FORMAT_RGBA8)
	var fit := minf(370.0 / bounds.size.x, 246.0 / bounds.size.y)
	var size := Vector2i(Vector2(bounds.size) * fit)
	figure.resize(size.x, size.y, Image.INTERPOLATE_LANCZOS)
	paper.blit_rect(figure, Rect2i(Vector2i.ZERO, size), (paper.get_size() - size) / 2)
	return paper
