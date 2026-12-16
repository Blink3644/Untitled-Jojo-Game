class_name VersionPanel
extends Control
## "Versions" card: the main release plus any named test builds ("Combat animations test").
## Pick one to download it and restart into it. Same slanted card style as WhatsNewPanel.
##
## Each entry: {"tag": "test-combat-animations-ab12cd3", "kind": "main" | "test",
##  "title": "Combat animations test", "date": "2026-12-16", "detail": "From Update 8",
##  "about": "one-line description", "size_mb": 39, "current": bool}

signal closed
## The player picked a version to switch to.
signal switch_requested(tag: String)

const INK := PauseMenu.INK
const PINK := PauseMenu.PINK
const PAPER := PauseMenu.PAPER
const MUTED := WhatsNewPanel.MUTED
## Test builds wear amber so they never look like the main release.
const AMBER := Color(1.0, 0.76, 0.24)
const LEAN: float = 46.0

var _list: VBoxContainer
var _subtitle: Label
var _footer: Label
var _close: PauseMenu.SlantButton
var _rows: Dictionary[String, VersionRow] = {}


func _init(card_size: Vector2 = Vector2(800, 610)) -> void:
	custom_minimum_size = card_size
	size = card_size
	mouse_filter = Control.MOUSE_FILTER_STOP
	_build()


func _build() -> void:
	var title := Label.new()
	title.text = "VERSIONS"
	title.add_theme_font_size_override(&"font_size", 64)
	title.add_theme_color_override(&"font_color", PINK)
	title.add_theme_color_override(&"font_outline_color", INK)
	title.add_theme_constant_override(&"outline_size", 16)
	title.position = Vector2(LEAN + 30, -30)
	title.rotation = deg_to_rad(-5.0)
	add_child(title)

	_subtitle = Label.new()
	_subtitle.add_theme_font_size_override(&"font_size", 17)
	_subtitle.add_theme_color_override(&"font_color", MUTED)
	_subtitle.position = Vector2(LEAN + 40, 66)
	add_child(_subtitle)

	_list = VBoxContainer.new()
	_list.position = Vector2(LEAN + 30, 110)
	_list.size = Vector2(size.x - LEAN * 2 - 60, size.y - 110 - 110)
	_list.add_theme_constant_override(&"separation", 10)
	add_child(_list)

	_footer = Label.new()
	_footer.add_theme_font_size_override(&"font_size", 16)
	_footer.add_theme_color_override(&"font_color", MUTED)
	_footer.position = Vector2(LEAN + 20, size.y - 66)
	_footer.size = Vector2(size.x - LEAN - 340, 40)
	_footer.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	add_child(_footer)

	_close = PauseMenu.SlantButton.new("CLOSE")
	_close.centered = true
	_close.custom_minimum_size = Vector2(200, 54)
	_close.size = _close.custom_minimum_size
	_close.position = Vector2(size.x - LEAN - 250, size.y - 82)
	_close.pressed.connect(func() -> void: closed.emit())
	add_child(_close)


func show_versions(entries: Array[Dictionary], subtitle: String, footer: String) -> void:
	_subtitle.text = subtitle
	_footer.text = footer
	_rows.clear()
	for c: Node in _list.get_children():
		c.queue_free()
	for e: Dictionary in entries:
		var row := VersionRow.new(e)
		row.play_pressed.connect(func() -> void: switch_requested.emit(str(e.get("tag", ""))))
		_list.add_child(row)
		_rows[str(e.get("tag", ""))] = row


## Shows download progress on one row and locks the others.
func set_progress(tag: String, done_mb: float, total_mb: float, status: String = "") -> void:
	for t: String in _rows:
		_rows[t].set_busy(t == tag, done_mb, total_mb, status)


func focus_close() -> void:
	_close.grab_focus()


func _draw() -> void:
	WhatsNewPanel.draw_card(self, size)


func _unhandled_input(event: InputEvent) -> void:
	if visible and event.is_action_pressed(&"ui_cancel"):
		get_viewport().set_input_as_handled()
		closed.emit()


## One version: tag chip, name, date line, one-line description and a Play button.
class VersionRow extends Control:
	signal play_pressed

	var entry: Dictionary
	var _play: PauseMenu.SlantButton
	var _busy: bool = false
	var _locked: bool = false
	var _done_mb: float = 0.0
	var _total_mb: float = 0.0
	var _status: String = ""

	func _init(entry_: Dictionary) -> void:
		entry = entry_
		custom_minimum_size = Vector2(0, 118)
		mouse_filter = Control.MOUSE_FILTER_PASS
		if not entry.get("current", false):
			_play = PauseMenu.SlantButton.new("PLAY")
			_play.centered = true
			_play.font_size = 22
			_play.custom_minimum_size = Vector2(128, 44)
			_play.size = _play.custom_minimum_size
			_play.tooltip_text = "Downloads it (%d MB) and restarts the game" % int(entry.get("size_mb", 0))
			_play.pressed.connect(func() -> void: play_pressed.emit())
			add_child(_play)
		resized.connect(_layout)

	func _layout() -> void:
		if _play != null:
			_play.position = Vector2(size.x - 150, 37)

	func set_busy(busy: bool, done_mb: float, total_mb: float, status: String) -> void:
		_busy = busy
		_locked = not busy
		_done_mb = done_mb
		_total_mb = total_mb
		_status = status
		if _play != null:
			_play.visible = not busy
			_play.disabled = _locked
			_play.modulate.a = 0.35 if _locked else 1.0
		queue_redraw()

	func _draw() -> void:
		var font: Font = get_theme_default_font()
		var test: bool = entry.get("kind", "main") == "test"
		var current: bool = entry.get("current", false)
		var accent: Color = AMBER if test else PINK
		var w: float = size.x
		var h: float = size.y
		# Card behind the row: the version you're on is filled and edged in its colour.
		var lean: float = 10.0
		var slab := PackedVector2Array([Vector2(lean, 0), Vector2(w, 0), Vector2(w - lean, h), Vector2(0, h)])
		draw_colored_polygon(slab, Color(accent, 0.10) if current else Color(PAPER, 0.035))
		if current:
			draw_colored_polygon(PackedVector2Array([Vector2(lean, 0), Vector2(lean + 6, 0), Vector2(6, h), Vector2(0, h)]), accent)
		# Kind chip.
		var chip_w: float = 74.0
		var cx: float = 24.0
		var chip := PackedVector2Array([Vector2(cx + 7, 14), Vector2(cx + chip_w, 14), Vector2(cx + chip_w - 7, 40), Vector2(cx, 40)])
		if test:
			var o := chip.duplicate()
			o.append(chip[0])
			draw_colored_polygon(chip, Color(AMBER, 0.14))
			draw_polyline(o, AMBER, 2.0)
		else:
			draw_colored_polygon(chip, PINK)
		draw_string(font, Vector2(cx, 33), "TEST" if test else "MAIN", HORIZONTAL_ALIGNMENT_CENTER, chip_w, 15, AMBER if test else INK)
		# Name and date line.
		var tx: float = cx + chip_w + 18.0
		var right: float = w - 170.0
		draw_string(font, Vector2(tx, 37), str(entry.get("title", "")).to_upper(), HORIZONTAL_ALIGNMENT_LEFT, right - tx, 26, PAPER)
		var meta: String = Changelog.short_date(str(entry.get("date", "")))
		if not str(entry.get("detail", "")).is_empty():
			meta += "  ·  " + str(entry.get("detail", ""))
		draw_string(font, Vector2(tx, 64), meta, HORIZONTAL_ALIGNMENT_LEFT, right - tx, 16, MUTED)
		draw_multiline_string(font, Vector2(tx, 90), str(entry.get("about", "")), HORIZONTAL_ALIGNMENT_LEFT, right - tx, 18, 2, Color(PAPER, 0.92))
		# Right side: "PLAYING" tag, or download progress.
		if current:
			draw_string(font, Vector2(w - 170, 66), "PLAYING", HORIZONTAL_ALIGNMENT_CENTER, 150, 20, accent)
		elif _busy:
			var bx: float = w - 170.0
			var bw: float = 140.0
			var t: float = clampf(_done_mb / maxf(_total_mb, 0.01), 0.0, 1.0)
			var track := PackedVector2Array([Vector2(bx + 6, 46), Vector2(bx + bw, 46), Vector2(bx + bw - 6, 60), Vector2(bx, 60)])
			draw_colored_polygon(track, Color(PAPER, 0.12))
			var fw: float = maxf(bw * t, 8.0)
			draw_colored_polygon(PackedVector2Array([Vector2(bx + 6, 46), Vector2(bx + fw, 46), Vector2(bx + fw - 6, 60), Vector2(bx, 60)]), accent)
			var label: String = _status if not _status.is_empty() else "%d / %d MB" % [int(_done_mb), int(_total_mb)]
			draw_string(font, Vector2(bx - 10, 36), label, HORIZONTAL_ALIGNMENT_CENTER, bw + 20, 16, PAPER)


## Dimmed full-screen layer with the card in the middle, like WhatsNewPanel.Overlay.
class Overlay extends CanvasLayer:
	signal dismissed

	var card: VersionPanel
	var _return_focus: Control

	func _init(entries: Array[Dictionary], subtitle: String, footer: String, return_focus: Control = null) -> void:
		layer = 30
		process_mode = Node.PROCESS_MODE_ALWAYS
		_return_focus = return_focus
		var dim := ColorRect.new()
		dim.color = Color(INK, 0.7)
		dim.set_anchors_preset(Control.PRESET_FULL_RECT)
		dim.mouse_filter = Control.MOUSE_FILTER_STOP
		add_child(dim)
		card = VersionPanel.new(Vector2(820, 640))
		card.set_anchors_preset(Control.PRESET_CENTER)
		card.offset_left = -410.0
		card.offset_right = 410.0
		card.offset_top = -318.0
		card.offset_bottom = 322.0
		add_child(card)
		card.show_versions(entries, subtitle, footer)
		card.closed.connect(_close)

	func _ready() -> void:
		card.focus_close()

	func _close() -> void:
		if _return_focus != null and is_instance_valid(_return_focus) and _return_focus.is_visible_in_tree():
			_return_focus.grab_focus()
		dismissed.emit()
		queue_free()
