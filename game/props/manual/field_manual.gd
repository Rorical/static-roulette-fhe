extends ClickableProp
## Place under any desk. Opens its own page layer at window resolution.

const ManualPages := preload("res://props/manual/manual_pages.gd")
var _pages: ManualPages


func _ready() -> void:
	super()
	is_enabled = true
	clicked.connect(_read)
	if get_parent() is Desk:
		hover_changed.connect(_update_hover_tag)


func _exit_tree() -> void:
	super()
	if is_instance_valid(_pages):
		_pages.queue_free()


func _read() -> void:
	if not is_instance_valid(_pages):
		_pages = ManualPages.new()
		# The desk renders into a SubViewport. The page belongs in the room's
		# window, above the room filter and with full-resolution text.
		get_window().add_child(_pages)
	_pages.open_page()


func _update_hover_tag(hovered: bool) -> void:
	var desk := get_parent() as Desk
	if hovered:
		desk.hovered_prop = self
	elif desk.hovered_prop == self:
		desk.hovered_prop = null
