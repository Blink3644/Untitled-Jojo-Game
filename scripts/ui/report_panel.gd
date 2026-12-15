class_name ReportPanel
extends Control
## A small ink card with a note box and Send / Cancel, in the pause menu's style.
## Used for manual feedback (pause menu, main menu) and for the crash popup.

signal send_pressed(note: String, include_log: bool)
signal cancel_pressed

const INK := PauseMenu.INK
const PINK := PauseMenu.PINK
const PAPER := PauseMenu.PAPER
const CARD_SIZE := Vector2(560, 380)

var _title: Label
var _body: Label
var _note: TextEdit
var _include_log: CheckBox
var _status: Label
var _send: PauseMenu.SlantButton
var _cancel: PauseMenu.SlantButton


func _init(title: String, body: String, placeholder: String, send_text: String, cancel_text: String) -> void:
	set_anchors_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_STOP
	var card := Card.new()
	card.custom_minimum_size = CARD_SIZE
	card.set_anchors_preset(Control.PRESET_CENTER)
	card.position = -CARD_SIZE * 0.5
	card.size = CARD_SIZE
	add_child(card)
	_title = _label(title, 40, 6, PINK)
	_title.position = Vector2(34, 18)
	_title.rotation = deg_to_rad(-4.0)
	card.add_child(_title)
	_body = _label(body, 17, 0, Color(PAPER, 0.85))
	_body.position = Vector2(38, 78)
	_body.size = Vector2(CARD_SIZE.x - 76, 44)
	_body.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	card.add_child(_body)
	_note = TextEdit.new()
	_note.placeholder_text = placeholder
	_note.wrap_mode = TextEdit.LINE_WRAPPING_BOUNDARY
	_note.position = Vector2(38, 112)
	_note.size = Vector2(CARD_SIZE.x - 76, 128)
	_note.add_theme_font_size_override(&"font_size", 17)
	var box := StyleBoxFlat.new()
	box.bg_color = Color(0, 0, 0, 0.45)
	box.border_color = Color(PAPER, 0.6)
	box.set_border_width_all(2)
	box.set_content_margin_all(10)
	_note.add_theme_stylebox_override(&"normal", box)
	var focused := box.duplicate() as StyleBoxFlat
	focused.border_color = PINK
	_note.add_theme_stylebox_override(&"focus", focused)
	card.add_child(_note)
	_include_log = CheckBox.new()
	_include_log.text = "Include game log"
	_include_log.button_pressed = true
	_include_log.tooltip_text = "The log helps find bugs. It can show folder names from this PC."
	_include_log.position = Vector2(34, 254)
	_include_log.add_theme_font_size_override(&"font_size", 16)
	card.add_child(_include_log)
	_send = PauseMenu.SlantButton.new(send_text)
	_send.custom_minimum_size = Vector2(200, 50)
	_send.font_size = 22
	_send.centered = true
	_send.position = Vector2(52, 300)
	_send.size = _send.custom_minimum_size
	_send.pressed.connect(func() -> void: send_pressed.emit(_note.text.strip_edges(), _include_log.button_pressed))
	card.add_child(_send)
	_cancel = PauseMenu.SlantButton.new(cancel_text)
	_cancel.custom_minimum_size = Vector2(200, 50)
	_cancel.font_size = 22
	_cancel.centered = true
	_cancel.position = Vector2(300, 300)
	_cancel.size = _cancel.custom_minimum_size
	_cancel.pressed.connect(func() -> void: cancel_pressed.emit())
	card.add_child(_cancel)
	_status = _label("", 15, 0, Color(PAPER, 0.8))
	_status.position = Vector2(240, 258)
	_status.size = Vector2(290, 24)
	_status.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	card.add_child(_status)


func _label(text: String, font_size: int, outline: int, color: Color) -> Label:
	var label := Label.new()
	label.text = text
	label.add_theme_font_size_override(&"font_size", font_size)
	label.add_theme_color_override(&"font_color", color)
	label.add_theme_color_override(&"font_outline_color", INK)
	label.add_theme_constant_override(&"outline_size", outline * 2)
	label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	return label


func focus_note() -> void:
	_note.grab_focus()


func focus_send() -> void:
	_send.grab_focus()


func set_status(text: String) -> void:
	_status.text = text


func set_busy(busy: bool) -> void:
	_send.disabled = busy
	_cancel.disabled = busy


func clear() -> void:
	_note.text = ""
	_status.text = ""
	set_busy(false)


## The card itself: an ink slab with a pink edge and a corner of screentone.
class Card extends Control:
	func _draw() -> void:
		var w: float = size.x
		var h: float = size.y
		draw_rect(Rect2(Vector2(10, 10), size), Color(0, 0, 0, 0.5))
		draw_rect(Rect2(Vector2.ZERO, size), Color(INK, 0.97))
		draw_rect(Rect2(Vector2(0, 0), Vector2(w, 6)), PINK)
		draw_rect(Rect2(Vector2.ZERO, size), PAPER, false, 2.0)
		var step: float = 12.0
		var y: float = h - 100.0
		while y < h - 4.0:
			var x: float = w - 160.0
			while x < w - 6.0:
				var t: float = clampf(((x - (w - 160.0)) / 160.0 + (y - (h - 100.0)) / 100.0) * 0.5, 0.0, 1.0)
				draw_circle(Vector2(x, y), 0.4 + t * 2.2, Color(PINK, 0.16))
				x += step
			y += step
