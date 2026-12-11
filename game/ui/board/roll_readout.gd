extends PanelContainer
## apply_roll(message) sets the last public seed. transaction_requested(tx_hash)
## emits only a validated Etherscan transaction hash, with the URL set by terminal.gd.

signal transaction_requested(tx_hash: String)

const Face := preload("res://ui/board/terminal_face.gd")
const INK := Face.GREEN
const PURPOSE_KEYS := {
	"start": "BOARD_ROLL_START",
	"item": "BOARD_ROLL_ITEM",
	"play": "BOARD_ROLL_PLAY",
	"entity": "BOARD_ROLL_ENTITY",
}

var _tx_hash := ""
var _title: Label
var _seed: Label
var _link: Button


func _ready() -> void:
	var style := Face.plate(Color("#142a20"), Color("#5e916d"), 16)
	style.content_margin_top = 9
	style.content_margin_bottom = 9
	add_theme_stylebox_override("panel", style)
	var content := VBoxContainer.new()
	content.alignment = BoxContainer.ALIGNMENT_CENTER
	content.add_theme_constant_override("separation", 7)
	add_child(content)
	_title = Face.label("", INK.darkened(0.12), 18)
	_seed = Face.label("", INK, 23)
	content.add_child(_title)
	content.add_child(_seed)
	_link = Face.button("BOARD_VERIFY", INK, 50)
	_link.pressed.connect(func() -> void: transaction_requested.emit(_tx_hash))
	content.add_child(_link)
	clear()


func apply_roll(message: Dictionary) -> void:
	var transaction: String = message.txHash
	_tx_hash = transaction if transaction.length() == 66 and transaction.begins_with("0x") and transaction.is_valid_hex_number(true) else ""
	_seed.text = message.seed
	_seed.tooltip_text = message.seed
	_title.text = PURPOSE_KEYS.get(message.purpose, "BOARD_SEED")
	_link.disabled = _tx_hash.is_empty()


func clear() -> void:
	hide()
	_seed.text = ""
	_seed.tooltip_text = ""
	_title.text = ""
	_tx_hash = ""
	_link.disabled = true


func has_roll() -> bool:
	return not _seed.text.is_empty()


func toggle() -> void:
	visible = not visible and has_roll()
