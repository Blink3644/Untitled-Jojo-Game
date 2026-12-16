class_name WhatsNewPanel
extends Control
## "What's new" card: the player-facing changelog, newest update first.
## Entries come from Changelog.load_entries() (newest first). Open it with WhatsNewPanel.Overlay.

signal closed

const INK := PauseMenu.INK
const PINK := PauseMenu.PINK
const PAPER := PauseMenu.PAPER
const MUTED := Color(0.96, 0.93, 0.88, 0.62)
const LEAN: float = 46.0
const CHIP_WIDTH: float = 104.0

var _list: VBoxContainer
var _subtitle: Label
var _ok: PauseMenu.SlantButton
var _scroll: ScrollContainer


func _init(card_size: Vector2 = Vector2(780, 600)) -> void:
	custom_minimum_size = card_size
	size = card_size
	mouse_filter = Control.MOUSE_FILTER_STOP
	_build()


func _build() -> void:
	var title := Label.new()
	title.text = "WHAT'S NEW"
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

	_scroll = ScrollContainer.new()
	_scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	_scroll.position = Vector2(LEAN + 34, 108)
	_scroll.size = Vector2(size.x - LEAN * 2 - 70, size.y - 108 - 104)
	add_child(_scroll)
	_list = VBoxContainer.new()
	_list.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_list.add_theme_constant_override(&"separation", 10)
	_scroll.add_child(_list)
	_style_scrollbar(_scroll.get_v_scroll_bar())

	_ok = PauseMenu.SlantButton.new("GOT IT")
	_ok.centered = true
	_ok.custom_minimum_size = Vector2(240, 54)
	_ok.size = _ok.custom_minimum_size
	_ok.position = Vector2(size.x - LEAN - 300, size.y - 82)
	_ok.pressed.connect(func() -> void: closed.emit())
	add_child(_ok)


## `subtitle` sits under the title, e.g. "You're on Update 8. Here's everything since Update 6."
func show_entries(entries: Array, subtitle: String) -> void:
	_subtitle.text = subtitle
	for c: Node in _list.get_children():
		c.queue_free()
	for i: int in entries.size():
		var e: Dictionary = entries[i]
		if i > 0:
			var gap := Control.new()
			gap.custom_minimum_size = Vector2(0, 10)
			_list.add_child(gap)
		_list.add_child(_header(str(e.get("title", "")), Changelog.short_date(str(e.get("date", ""))), str(e.get("version", ""))))
		for item: Dictionary in e.get("items", []):
			_list.add_child(_row(str(item.get("kind", "changed")), str(item.get("text", ""))))


func _style_scrollbar(bar: VScrollBar) -> void:
	var track := StyleBoxFlat.new()
	track.bg_color = Color(PAPER, 0.08)
	track.content_margin_left = 3.0
	track.content_margin_right = 3.0
	bar.add_theme_stylebox_override(&"scroll", track)
	for state: StringName in [&"grabber", &"grabber_highlight", &"grabber_pressed"]:
		var g := StyleBoxFlat.new()
		g.bg_color = PINK if state != &"grabber" else Color(PINK, 0.75)
		bar.add_theme_stylebox_override(state, g)


func focus_ok() -> void:
	_ok.grab_focus()


func _header(title: String, date: String, version: String) -> Control:
	var box := HBoxContainer.new()
	box.add_theme_constant_override(&"separation", 14)
	box.tooltip_text = version
	box.mouse_filter = Control.MOUSE_FILTER_PASS
	var t := Label.new()
	t.text = title.to_upper()
	t.add_theme_font_size_override(&"font_size", 26)
	t.add_theme_color_override(&"font_color", PAPER)
	box.add_child(t)
	var rule := Rule.new()
	rule.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	rule.custom_minimum_size = Vector2(0, 36)
	box.add_child(rule)
	var d := Label.new()
	d.text = date
	d.add_theme_font_size_override(&"font_size", 17)
	d.add_theme_color_override(&"font_color", MUTED)
	box.add_child(d)
	return box


func _row(kind: String, text: String) -> Control:
	var row := HBoxContainer.new()
	row.add_theme_constant_override(&"separation", 16)
	var chip := Chip.new(kind)
	chip.custom_minimum_size = Vector2(CHIP_WIDTH, 30)
	chip.size_flags_vertical = Control.SIZE_SHRINK_BEGIN
	row.add_child(chip)
	var l := Label.new()
	l.text = text
	l.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	l.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	l.add_theme_font_size_override(&"font_size", 20)
	l.add_theme_color_override(&"font_color", PAPER)
	l.add_theme_constant_override(&"line_spacing", -2)
	row.add_child(l)
	return row


func _draw() -> void:
	draw_card(self, size)


## Slanted ink card with a pink edge and screentone dots; shared with VersionPanel.
static func draw_card(c: CanvasItem, card_size: Vector2) -> void:
	var w: float = card_size.x
	var h: float = card_size.y
	var slab := PackedVector2Array([Vector2(LEAN, 0), Vector2(w, 0), Vector2(w - LEAN, h), Vector2(0, h)])
	var shadow := PackedVector2Array()
	for p: Vector2 in slab:
		shadow.append(p + Vector2(12, 12))
	c.draw_colored_polygon(shadow, Color(0, 0, 0, 0.5))
	c.draw_colored_polygon(slab, INK)
	# Pink edge on the left, a thin echo beside it, like the in-match menu.
	c.draw_colored_polygon(PackedVector2Array([Vector2(LEAN, 0), Vector2(LEAN + 10, 0), Vector2(10, h), Vector2(0, h)]), PINK)
	c.draw_colored_polygon(PackedVector2Array([Vector2(LEAN + 22, 0), Vector2(LEAN + 25, 0), Vector2(25, h), Vector2(22, h)]), Color(PINK, 0.6))
	var outline := slab.duplicate()
	outline.append(slab[0])
	c.draw_polyline(outline, Color(PAPER, 0.18), 2.0)
	# Screentone dots in the bottom-right corner.
	var step: float = 14.0
	var y: float = h * 0.62
	while y < h - 6.0:
		var x: float = w * 0.55
		var odd: bool = int(y / step) % 2 == 1
		var right: float = w - LEAN * (y / h) - 10.0
		while x < right:
			var t: float = clampf((y - h * 0.62) / (h * 0.38), 0.0, 1.0) * clampf((x - w * 0.55) / (w * 0.4), 0.0, 1.0)
			c.draw_circle(Vector2(x + (step * 0.5 if odd else 0.0), y), lerpf(0.3, 2.6, t), Color(PINK, 0.16))
			x += step
		y += step


func _unhandled_input(event: InputEvent) -> void:
	if visible and event.is_action_pressed(&"ui_cancel"):
		get_viewport().set_input_as_handled()
		closed.emit()


## Slanted tag in front of each line: NEW (pink), CHANGED (paper), FIXED (outlined).
class Chip extends Control:
	var kind: String

	func _init(kind_: String) -> void:
		kind = kind_
		mouse_filter = Control.MOUSE_FILTER_IGNORE

	func _draw() -> void:
		var w: float = size.x
		var h: float = 28.0
		var lean: float = 8.0
		var shape := PackedVector2Array([Vector2(lean, 2), Vector2(w, 2), Vector2(w - lean, h), Vector2(0, h)])
		var label: String = {"new": "NEW", "fixed": "FIXED"}.get(kind, "CHANGED")
		var fg: Color = INK
		match kind:
			"new":
				draw_colored_polygon(shape, PINK)
			"fixed":
				var o := shape.duplicate()
				o.append(shape[0])
				draw_polyline(o, Color(PAPER, 0.8), 2.0)
				fg = PAPER
			_:
				draw_colored_polygon(shape, PAPER)
		draw_string(get_theme_default_font(), Vector2(0, h - 7), label, HORIZONTAL_ALIGNMENT_CENTER, w, 15, fg)


## Thin pink line that runs from a version title to its date.
class Rule extends Control:
	func _draw() -> void:
		var y: float = size.y * 0.55
		draw_line(Vector2(0, y), Vector2(size.x, y), Color(PINK, 0.5), 2.0)


## Small "Update 7 · What's new" text link for menu corners. Pink when hovered or focused.
class Link extends Button:
	func _init(update_title: String) -> void:
		text = "%s  ·  What's new" % update_title if not update_title.is_empty() else "What's new"
		flat = true
		focus_mode = Control.FOCUS_ALL
		add_theme_font_size_override(&"font_size", 18)
		add_theme_color_override(&"font_color", MUTED)
		for s: StringName in [&"font_hover_color", &"font_focus_color", &"font_pressed_color", &"font_hover_pressed_color"]:
			add_theme_color_override(s, PINK)
		for s: StringName in [&"normal", &"hover", &"pressed", &"focus", &"hover_pressed"]:
			add_theme_stylebox_override(s, StyleBoxEmpty.new())
		mouse_entered.connect(grab_focus)


## Title of the update this build is ("Update 8", or "This build" for local builds).
static func current_title(entries: Array[Dictionary]) -> String:
	var named: String = Changelog.build_title()
	if not named.is_empty():
		return named
	var version: String = Changelog.build_version()
	for e: Dictionary in entries:
		if str(e.get("version", "")) == version:
			return str(e.get("title", ""))
	return str(entries[0].get("title", "")) if not entries.is_empty() else ""


## Dimmed full-screen layer with the card in the middle. Frees itself when closed and hands
## focus back to `return_focus`.
class Overlay extends CanvasLayer:
	signal dismissed

	var card: WhatsNewPanel
	var _return_focus: Control

	func _init(entries: Array[Dictionary], subtitle: String, return_focus: Control = null) -> void:
		layer = 30
		process_mode = Node.PROCESS_MODE_ALWAYS
		_return_focus = return_focus
		var dim := ColorRect.new()
		dim.color = Color(INK, 0.7)
		dim.set_anchors_preset(Control.PRESET_FULL_RECT)
		dim.mouse_filter = Control.MOUSE_FILTER_STOP
		add_child(dim)
		card = WhatsNewPanel.new(Vector2(800, 610))
		card.set_anchors_preset(Control.PRESET_CENTER)
		card.offset_left = -400.0
		card.offset_right = 400.0
		card.offset_top = -280.0
		card.offset_bottom = 330.0
		add_child(card)
		card.show_entries(entries, subtitle)
		card.closed.connect(_close)

	func _ready() -> void:
		card.focus_ok()

	func _close() -> void:
		if _return_focus != null and is_instance_valid(_return_focus) and _return_focus.is_visible_in_tree():
			_return_focus.grab_focus()
		dismissed.emit()
		queue_free()
