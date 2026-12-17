class_name GuidePanel
extends Control
## The in-game Guide: a Controls tab (every input, drawn for keyboard or controller) and a
## Mechanics tab (how each system works, with live numbers from CombatTuning). All content
## comes from data/guide/ through GuideBook, so new moves add pages without code changes.
## Open it with GuidePanel.Overlay.

signal closed

const INK := PauseMenu.INK
const PINK := PauseMenu.PINK
const PAPER := PauseMenu.PAPER
const MUTED := Color(0.96, 0.93, 0.88, 0.62)
const GOLD := Color(1.0, 0.78, 0.3)
const LEAN: float = 46.0
const PAD_X: float = 40.0
const TOP: float = 142.0
const BOTTOM: float = 96.0
const LIST_WIDTH: float = 270.0

enum Tab { CONTROLS, MECHANICS }

## Remembered between openings, so the Guide reopens where the player left it.
static var _last_tab: Tab = Tab.CONTROLS
static var _last_entry: StringName = &""

var device: InputGlyph.Device = InputGlyph.Device.KEYBOARD
var tab: Tab = Tab.CONTROLS
var unlocked: Array[StringName] = []

var _tabs: Array[TabButton] = []
var _device_buttons: Array[DeviceButton] = []
var _controls_page: HBoxContainer
var _mechanics_page: HBoxContainer
var _list: VBoxContainer
var _detail: VBoxContainer
var _items: Array[ListItem] = []
var _entries: Array[GuideEntry] = []
var _selected: int = 0
var _back: PauseMenu.SlantButton
var _motion: float = 0.0


func _init(card_size: Vector2 = Vector2(1100, 640), unlocked_: Array[StringName] = []) -> void:
	custom_minimum_size = card_size
	size = card_size
	unlocked = unlocked_
	mouse_filter = Control.MOUSE_FILTER_STOP
	device = InputGlyph.Device.PAD if not Input.get_connected_joypads().is_empty() else InputGlyph.Device.KEYBOARD
	_entries = GuideBook.load_entries(unlocked)
	_build()
	var start: int = 0
	for i: int in _entries.size():
		if _entries[i].id == _last_entry:
			start = i
	_selected = start
	show_tab(_last_tab)


func _ready() -> void:
	for i: int in _items.size():
		_items[i].focus_neighbor_left = _items[i].get_path()
		_items[i].focus_neighbor_right = _back.get_path()
		_items[i].focus_neighbor_top = _items[i - 1].get_path() if i > 0 else _tabs[1].get_path()
		if i < _items.size() - 1:
			_items[i].focus_neighbor_bottom = _items[i + 1].get_path()
		else:
			_items[i].focus_neighbor_bottom = _back.get_path()


func _build() -> void:
	var title := Label.new()
	title.text = "GUIDE"
	title.add_theme_font_size_override(&"font_size", 64)
	title.add_theme_color_override(&"font_color", PINK)
	title.add_theme_color_override(&"font_outline_color", INK)
	title.add_theme_constant_override(&"outline_size", 16)
	title.position = Vector2(LEAN + 30, -30)
	title.rotation = deg_to_rad(-5.0)
	add_child(title)

	var tabs := HBoxContainer.new()
	tabs.position = Vector2(LEAN + PAD_X + 6, 72)
	tabs.add_theme_constant_override(&"separation", 18)
	add_child(tabs)
	for t: Array in [[Tab.CONTROLS, "CONTROLS"], [Tab.MECHANICS, "MECHANICS"]]:
		var b := TabButton.new(t[1])
		var which: Tab = t[0]
		b.pressed.connect(func() -> void: show_tab(which))
		tabs.add_child(b)
		_tabs.append(b)
	_tabs[0].tooltip_text = "Every button, for keyboard or controller."
	_tabs[1].tooltip_text = "How each move and system works."

	var devices := HBoxContainer.new()
	devices.add_theme_constant_override(&"separation", 6)
	add_child(devices)
	for d: Array in [[InputGlyph.Device.KEYBOARD, "Keyboard"], [InputGlyph.Device.PAD, "Controller"]]:
		var db := DeviceButton.new(d[1])
		var which_d: InputGlyph.Device = d[0]
		db.tooltip_text = "Shows %s buttons. Switches on its own to whatever you press." % ("keyboard and mouse" if which_d == InputGlyph.Device.KEYBOARD else "controller")
		db.pressed.connect(func() -> void: set_device(which_d))
		devices.add_child(db)
		_device_buttons.append(db)
	devices.reset_size()
	devices.position = Vector2(size.x - LEAN - PAD_X - devices.size.x - 10, 80)

	var body := Rect2(LEAN + PAD_X, TOP, size.x - LEAN * 2 - PAD_X * 2, size.y - TOP - BOTTOM)

	_controls_page = HBoxContainer.new()
	_controls_page.position = body.position
	_controls_page.size = body.size
	_controls_page.add_theme_constant_override(&"separation", 44)
	add_child(_controls_page)

	_mechanics_page = HBoxContainer.new()
	_mechanics_page.position = body.position
	_mechanics_page.size = body.size
	_mechanics_page.add_theme_constant_override(&"separation", 34)
	add_child(_mechanics_page)
	var list_scroll := _scroll(Vector2(LIST_WIDTH, body.size.y))
	_mechanics_page.add_child(list_scroll)
	_list = VBoxContainer.new()
	_list.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_list.add_theme_constant_override(&"separation", 2)
	list_scroll.add_child(_list)
	var detail_scroll := _scroll(Vector2(0, body.size.y))
	detail_scroll.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_mechanics_page.add_child(detail_scroll)
	_detail = VBoxContainer.new()
	_detail.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_detail.add_theme_constant_override(&"separation", 14)
	detail_scroll.add_child(_detail)
	_build_list()

	_back = PauseMenu.SlantButton.new("BACK")
	_back.centered = true
	_back.custom_minimum_size = Vector2(200, 52)
	_back.size = _back.custom_minimum_size
	_back.position = Vector2(size.x - LEAN - 250, size.y - 80)
	_back.pressed.connect(func() -> void: closed.emit())
	add_child(_back)


func _scroll(min_size: Vector2) -> ScrollContainer:
	var s := ScrollContainer.new()
	s.custom_minimum_size = min_size
	s.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	var bar: VScrollBar = s.get_v_scroll_bar()
	var track := StyleBoxFlat.new()
	track.bg_color = Color(PAPER, 0.08)
	track.content_margin_left = 3.0
	track.content_margin_right = 3.0
	bar.add_theme_stylebox_override(&"scroll", track)
	for state: StringName in [&"grabber", &"grabber_highlight", &"grabber_pressed"]:
		var g := StyleBoxFlat.new()
		g.bg_color = PINK if state != &"grabber" else Color(PINK, 0.75)
		bar.add_theme_stylebox_override(state, g)
	return s


func show_tab(t: Tab) -> void:
	tab = t
	_last_tab = t
	for i: int in _tabs.size():
		_tabs[i].active = i == int(t)
		_tabs[i].queue_redraw()
	_controls_page.visible = t == Tab.CONTROLS
	_mechanics_page.visible = t == Tab.MECHANICS
	_refresh()


func set_device(d: InputGlyph.Device) -> void:
	if d == device:
		return
	device = d
	_refresh()


func select_entry(i: int) -> void:
	if _entries.is_empty():
		return
	_selected = clampi(i, 0, _entries.size() - 1)
	_last_entry = _entries[_selected].id
	for j: int in _items.size():
		_items[j].selected = j == _selected
		_items[j].queue_redraw()
	_build_detail()


func focus_first() -> void:
	if tab == Tab.MECHANICS and not _items.is_empty():
		_items[_selected].grab_focus()
	else:
		_tabs[int(tab)].grab_focus()


func _refresh() -> void:
	for i: int in _device_buttons.size():
		_device_buttons[i].active = i == int(device)
		_device_buttons[i].queue_redraw()
	if tab == Tab.CONTROLS:
		_build_controls()
	else:
		select_entry(_selected)


# --- Controls tab -------------------------------------------------------------------------

func _build_controls() -> void:
	for c: Node in _controls_page.get_children():
		c.queue_free()
	for column: Dictionary in GuideBook.load_controls(unlocked):
		var col := VBoxContainer.new()
		col.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		col.add_theme_constant_override(&"separation", 4)
		_controls_page.add_child(col)
		col.add_child(_group_header(str(column.group)))
		for row: GuideControl in column.rows:
			col.add_child(_control_row(row))


func _group_header(text: String) -> Control:
	var box := HBoxContainer.new()
	box.add_theme_constant_override(&"separation", 12)
	box.custom_minimum_size = Vector2(0, 44)
	var t := Label.new()
	t.text = text.to_upper()
	t.add_theme_font_size_override(&"font_size", 22)
	t.add_theme_color_override(&"font_color", PINK)
	box.add_child(t)
	var rule := WhatsNewPanel.Rule.new()
	rule.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	rule.custom_minimum_size = Vector2(0, 34)
	box.add_child(rule)
	return box


func _control_row(row: GuideControl) -> Control:
	var r := TipRow.new()
	r.tip = GuideBook.fill(row.hint)
	r.custom_minimum_size = Vector2(0, 46)
	var l := Label.new()
	l.text = row.label
	l.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	l.add_theme_font_size_override(&"font_size", 21)
	l.add_theme_color_override(&"font_color", PAPER)
	l.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	r.add_child(l)
	if not row.verb.is_empty():
		r.add_child(_muted(row.verb.capitalize(), 16))
	var glyphs: Array[InputGlyph] = InputGlyph.for_actions(row.actions, device, 32.0)
	if glyphs.is_empty() and device == InputGlyph.Device.KEYBOARD and not row.keyboard_fallback.is_empty():
		var fb := InputGlyph.create("key", row.keyboard_fallback, 32.0)
		glyphs.append(fb)
	var move_keys: bool = row.actions.size() > 1 and glyphs.size() == row.actions.size() and glyphs.all(func(g: InputGlyph) -> bool: return g.kind == "key")
	for i: int in glyphs.size():
		if i > 0 and not move_keys:
			r.add_child(_muted("/", 18))
		glyphs[i].size_flags_vertical = Control.SIZE_SHRINK_CENTER
		r.add_child(glyphs[i])
	r.add_theme_constant_override(&"separation", 3 if move_keys else 8)
	return r


func _muted(text: String, font_size: int) -> Label:
	var l := Label.new()
	l.text = text
	l.add_theme_font_size_override(&"font_size", font_size)
	l.add_theme_color_override(&"font_color", MUTED)
	l.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	l.size_flags_vertical = Control.SIZE_FILL
	return l


# --- Mechanics tab ------------------------------------------------------------------------

func _build_list() -> void:
	var section: String = ""
	for i: int in _entries.size():
		var e: GuideEntry = _entries[i]
		if e.section != section:
			section = e.section
			var h := Label.new()
			h.text = section.to_upper()
			h.add_theme_font_size_override(&"font_size", 16)
			h.add_theme_color_override(&"font_color", PINK)
			if i > 0:
				h.custom_minimum_size = Vector2(0, 34)
				h.vertical_alignment = VERTICAL_ALIGNMENT_BOTTOM
			_list.add_child(h)
		var item := ListItem.new(e.title)
		var idx: int = i
		item.focus_entered.connect(func() -> void: select_entry(idx))
		item.pressed.connect(func() -> void: select_entry(idx))
		_list.add_child(item)
		_items.append(item)


func _build_detail() -> void:
	for c: Node in _detail.get_children():
		_detail.remove_child(c)
		c.queue_free()
	if _entries.is_empty():
		_detail.add_child(_muted("Nothing here yet.", 20))
		return
	var e: GuideEntry = _entries[_selected]
	var t := Label.new()
	t.text = e.title.to_upper()
	t.add_theme_font_size_override(&"font_size", 34)
	t.add_theme_color_override(&"font_color", PAPER)
	_detail.add_child(t)
	if not e.summary.is_empty():
		var s := Label.new()
		s.text = GuideBook.fill(e.summary)
		s.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		s.add_theme_font_size_override(&"font_size", 20)
		s.add_theme_color_override(&"font_color", Color(PAPER, 0.9))
		s.add_theme_constant_override(&"line_spacing", -1)
		_detail.add_child(s)
	if not e.steps.is_empty():
		var steps := VBoxContainer.new()
		steps.add_theme_constant_override(&"separation", 8)
		for i: int in e.steps.size():
			steps.add_child(_step_row(i + 1, GuideBook.fill(e.steps[i]), e.steps.size() > 1))
		_detail.add_child(_spaced(steps, 4))
	var spans: Array[Dictionary] = GuideBook.timeline_spans(e)
	if not spans.is_empty():
		var strip := TimingStrip.new(spans, e.timeline_in_frames)
		_detail.add_child(_spaced(strip, 6))
		if not e.timeline_caption.is_empty():
			_detail.add_child(_muted(GuideBook.fill(e.timeline_caption), 16))
	for tip: String in e.tips:
		var row := HBoxContainer.new()
		row.add_theme_constant_override(&"separation", 10)
		var slash := Label.new()
		slash.text = "/"
		slash.add_theme_font_size_override(&"font_size", 18)
		slash.add_theme_color_override(&"font_color", PINK)
		slash.size_flags_vertical = Control.SIZE_SHRINK_BEGIN
		row.add_child(slash)
		var l := Label.new()
		l.text = GuideBook.fill(tip)
		l.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		l.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		l.add_theme_font_size_override(&"font_size", 18)
		l.add_theme_color_override(&"font_color", MUTED)
		row.add_child(l)
		_detail.add_child(row)


func _spaced(c: Control, top: int) -> Control:
	var m := MarginContainer.new()
	m.add_theme_constant_override(&"margin_top", top)
	m.add_child(c)
	return m


## One "how to" line: a number (when there are several steps) and text with [action] glyphs.
func _step_row(n: int, text: String, numbered: bool) -> Control:
	var row := HBoxContainer.new()
	row.add_theme_constant_override(&"separation", 12)
	if numbered:
		var num := StepNumber.new(n)
		num.size_flags_vertical = Control.SIZE_SHRINK_BEGIN
		row.add_child(num)
	var flow := HFlowContainer.new()
	flow.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	flow.add_theme_constant_override(&"h_separation", 6)
	flow.add_theme_constant_override(&"v_separation", 4)
	row.add_child(flow)
	var re := RegEx.create_from_string("\\[([a-z_0-9]+)\\]")
	var at: int = 0
	for m: RegExMatch in re.search_all(text):
		_add_words(flow, text.substr(at, m.get_start() - at))
		var glyphs: Array[InputGlyph] = InputGlyph.for_actions(PackedStringArray([m.get_string(1)]), device, 30.0, true)
		if glyphs.is_empty():
			_add_words(flow, m.get_string(1).capitalize())
		for g: InputGlyph in glyphs:
			flow.add_child(g)
		at = m.get_end()
	_add_words(flow, text.substr(at))
	return row


func _add_words(flow: HFlowContainer, text: String) -> void:
	var glued: bool = not text.begins_with(" ")
	for w: String in text.split(" ", false):
		var l := Label.new()
		l.text = w
		l.add_theme_font_size_override(&"font_size", 20)
		l.add_theme_color_override(&"font_color", PAPER)
		l.custom_minimum_size = Vector2(0, 30)
		l.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
		# Punctuation straight after a glyph ("[dash], then") sticks to it instead of floating.
		var last: Control = flow.get_child(flow.get_child_count() - 1) as Control if flow.get_child_count() > 0 else null
		if glued and last is InputGlyph:
			flow.remove_child(last)
			var pair := HBoxContainer.new()
			pair.add_theme_constant_override(&"separation", 2)
			last.size_flags_vertical = Control.SIZE_SHRINK_CENTER
			pair.add_child(last)
			pair.add_child(l)
			flow.add_child(pair)
		else:
			flow.add_child(l)
		glued = false


# --- Input --------------------------------------------------------------------------------

func _input(event: InputEvent) -> void:
	if not is_visible_in_tree():
		return
	# Follow whatever the player is holding.
	if event is InputEventJoypadButton or (event is InputEventJoypadMotion and absf((event as InputEventJoypadMotion).axis_value) > 0.5):
		set_device(InputGlyph.Device.PAD)
	elif event is InputEventKey or event is InputEventMouseButton:
		set_device(InputGlyph.Device.KEYBOARD)
	elif event is InputEventMouseMotion:
		_motion += (event as InputEventMouseMotion).relative.length()
		if _motion > 24.0:
			_motion = 0.0
			set_device(InputGlyph.Device.KEYBOARD)
	# Bumpers flip tabs, like most games' menus.
	if event is InputEventJoypadButton and event.is_pressed():
		var b: JoyButton = (event as InputEventJoypadButton).button_index
		if b == JOY_BUTTON_LEFT_SHOULDER or b == JOY_BUTTON_RIGHT_SHOULDER:
			show_tab(Tab.MECHANICS if tab == Tab.CONTROLS else Tab.CONTROLS)
			focus_first()
			get_viewport().set_input_as_handled()


func _unhandled_input(event: InputEvent) -> void:
	# Esc / B back out; the menu button (Start) also closes the Guide first, not the menu under it.
	if visible and (event.is_action_pressed(&"ui_cancel") or event.is_action_pressed(&"release_mouse")):
		get_viewport().set_input_as_handled()
		closed.emit()


func _draw() -> void:
	WhatsNewPanel.draw_card(self, size)
	# Faint divider under the tabs.
	draw_line(Vector2(LEAN + PAD_X, TOP - 18), Vector2(size.x - LEAN - PAD_X, TOP - 18), Color(PAPER, 0.12), 2.0)


# --- Pieces -------------------------------------------------------------------------------

## Slanted tab: pink when it's the open tab, outlined otherwise.
class TabButton extends Button:
	var label_text: String
	var active: bool = false

	func _init(text_: String) -> void:
		label_text = text_
		flat = true
		focus_mode = Control.FOCUS_ALL
		var w: float = ThemeDB.fallback_font.get_string_size(text_, HORIZONTAL_ALIGNMENT_LEFT, -1, 22).x + 56
		custom_minimum_size = Vector2(w, 42)
		for s: StringName in [&"normal", &"hover", &"pressed", &"focus", &"hover_pressed"]:
			add_theme_stylebox_override(s, StyleBoxEmpty.new())
		mouse_entered.connect(queue_redraw)
		mouse_exited.connect(queue_redraw)
		focus_entered.connect(queue_redraw)
		focus_exited.connect(queue_redraw)

	func _draw() -> void:
		var w: float = size.x
		var h: float = size.y
		var lean: float = 11.0
		var shape := PackedVector2Array([Vector2(lean, 0), Vector2(w, 0), Vector2(w - lean, h), Vector2(0, h)])
		var hot: bool = has_focus() or is_hovered()
		var fg: Color = PAPER
		if active:
			draw_colored_polygon(shape, PINK)
			fg = INK
		else:
			var o := shape.duplicate()
			o.append(shape[0])
			draw_polyline(o, Color(PAPER, 0.85 if hot else 0.35), 2.0)
			fg = PAPER if hot else MUTED
		if has_focus():
			var u := PackedVector2Array([Vector2(lean - 2, h + 5), Vector2(w - lean - 2, h + 5)])
			draw_polyline(u, PAPER, 2.0)
		var font: Font = get_theme_default_font()
		draw_string(font, Vector2(0, h * 0.5 + 8), label_text, HORIZONTAL_ALIGNMENT_CENTER, w, 22, fg)


## "Keyboard" / "Controller" switch in the top-right corner.
class DeviceButton extends Button:
	var label_text: String
	var active: bool = false

	func _init(text_: String) -> void:
		label_text = text_
		flat = true
		focus_mode = Control.FOCUS_ALL
		custom_minimum_size = Vector2(ThemeDB.fallback_font.get_string_size(text_, HORIZONTAL_ALIGNMENT_LEFT, -1, 17).x + 22, 34)
		for s: StringName in [&"normal", &"hover", &"pressed", &"focus", &"hover_pressed"]:
			add_theme_stylebox_override(s, StyleBoxEmpty.new())
		mouse_entered.connect(queue_redraw)
		mouse_exited.connect(queue_redraw)
		focus_entered.connect(queue_redraw)
		focus_exited.connect(queue_redraw)

	func _draw() -> void:
		var hot: bool = has_focus() or is_hovered()
		var fg: Color = PAPER if active else (Color(PAPER, 0.85) if hot else Color(PAPER, 0.45))
		draw_string(get_theme_default_font(), Vector2(0, 22), label_text, HORIZONTAL_ALIGNMENT_CENTER, size.x, 17, fg)
		if active:
			draw_line(Vector2(11, size.y - 3), Vector2(size.x - 11, size.y - 3), PINK, 3.0)


## A mechanic in the left-hand list.
class ListItem extends Button:
	var label_text: String
	var selected: bool = false

	func _init(text_: String) -> void:
		label_text = text_
		flat = true
		focus_mode = Control.FOCUS_ALL
		custom_minimum_size = Vector2(0, 38)
		for s: StringName in [&"normal", &"hover", &"pressed", &"focus", &"hover_pressed"]:
			add_theme_stylebox_override(s, StyleBoxEmpty.new())
		mouse_entered.connect(grab_focus)
		focus_entered.connect(queue_redraw)
		focus_exited.connect(queue_redraw)

	func _draw() -> void:
		var w: float = size.x - 14.0
		var h: float = size.y
		var fg: Color = MUTED
		if selected:
			var lean: float = 9.0
			draw_colored_polygon(PackedVector2Array([Vector2(lean, 2), Vector2(w, 2), Vector2(w - lean, h - 2), Vector2(0, h - 2)]), PINK)
			fg = INK
		elif has_focus():
			fg = PAPER
		draw_string(get_theme_default_font(), Vector2(20, h * 0.5 + 7), label_text, HORIZONTAL_ALIGNMENT_LEFT, w - 24, 20, fg)


## Step number for multi-step "how to" lines.
class StepNumber extends Control:
	var n: int

	func _init(n_: int) -> void:
		n = n_
		custom_minimum_size = Vector2(26, 30)
		mouse_filter = Control.MOUSE_FILTER_IGNORE

	func _draw() -> void:
		draw_string(get_theme_default_font(), Vector2(0, 23), str(n), HORIZONTAL_ALIGNMENT_CENTER, 22, 20, PINK)
		draw_line(Vector2(22, 6), Vector2(16, 26), Color(PINK, 0.6), 2.0)


## A control row that shows a styled hover tip.
class TipRow extends HBoxContainer:
	var tip: String = ""
	var _hot: bool = false

	func _init() -> void:
		mouse_filter = Control.MOUSE_FILTER_STOP
		mouse_entered.connect(func() -> void:
			_hot = true
			queue_redraw())
		mouse_exited.connect(func() -> void:
			_hot = false
			queue_redraw())

	func _get_tooltip(_at: Vector2) -> String:
		return tip

	func _make_custom_tooltip(for_text: String) -> Object:
		return GuidePanel.tip_panel(for_text)

	func _draw() -> void:
		if _hot and not tip.is_empty():
			draw_rect(Rect2(-8, 2, size.x + 16, size.y - 4), Color(PINK, 0.12))
			draw_rect(Rect2(-8, 2, 3, size.y - 4), PINK)


## Ink tip box with a pink edge, used for every hover tip in the Guide.
static func tip_panel(text: String) -> Control:
	var p := PanelContainer.new()
	var sb := StyleBoxFlat.new()
	sb.bg_color = INK
	sb.border_color = Color(PAPER, 0.25)
	sb.set_border_width_all(1)
	sb.border_width_left = 4
	sb.border_color = PINK
	sb.set_content_margin_all(12)
	sb.content_margin_left = 16
	p.add_theme_stylebox_override(&"panel", sb)
	var l := Label.new()
	l.text = text
	l.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	l.custom_minimum_size = Vector2(320, 0)
	l.add_theme_font_size_override(&"font_size", 17)
	l.add_theme_color_override(&"font_color", PAPER)
	p.add_child(l)
	return p


## Horizontal timing bar: one block per span, sized by length. Gold marks the window that
## matters; frame spans also show their length in seconds underneath.
class TimingStrip extends Control:
	var spans: Array[Dictionary]
	var in_frames: bool

	func _init(spans_: Array[Dictionary], in_frames_: bool) -> void:
		spans = spans_
		in_frames = in_frames_
		custom_minimum_size = Vector2(0, 66 if in_frames else 46)
		mouse_filter = Control.MOUSE_FILTER_IGNORE

	func _draw() -> void:
		var font: Font = get_theme_default_font()
		var total: float = 0.0
		for s: Dictionary in spans:
			total += float(s.length)
		var bar_h: float = 36.0
		var min_w: float = 64.0
		# Widths in proportion, but never too thin to read.
		var widths: Array[float] = []
		var free_w: float = size.x - min_w * spans.size()
		for s: Dictionary in spans:
			widths.append(min_w + maxf(free_w, 0.0) * float(s.length) / maxf(total, 1.0))
		var x: float = 0.0
		var lean: float = 8.0
		for i: int in spans.size():
			var s: Dictionary = spans[i]
			var w: float = widths[i]
			var shape := PackedVector2Array([Vector2(x + lean, 0), Vector2(x + w - 2, 0), Vector2(x + w - 2 - lean, bar_h), Vector2(x, bar_h)])
			var fill: Color
			var fg: Color = PAPER
			match str(s.style):
				"gold":
					fill = GOLD
					fg = INK
				"window":
					fill = Color(PINK, 0.85)
					fg = INK
				"risk":
					fill = Color(0.55, 0.12, 0.2, 0.9)
				"hit":
					fill = PAPER
					fg = INK
				_:
					fill = Color(PAPER, 0.12)
			draw_colored_polygon(shape, fill)
			draw_string(font, Vector2(x + 4, bar_h * 0.5 + 6), str(s.label), HORIZONTAL_ALIGNMENT_CENTER, w - 8, 16, fg)
			if in_frames and (str(s.style) == "gold" or str(s.style) == "window"):
				draw_string(font, Vector2(x, bar_h + 22), GuideBook.seconds(float(s.length)), HORIZONTAL_ALIGNMENT_CENTER, w, 14,
					GOLD if str(s.style) == "gold" else MUTED)
			x += w


## Dimmed full-screen layer with the Guide in the middle. Frees itself when closed and hands
## focus back to `return_focus`.
class Overlay extends CanvasLayer:
	signal dismissed

	var card: GuidePanel
	var _return_focus: Control

	func _init(return_focus: Control = null, unlocked_: Array[StringName] = []) -> void:
		layer = 30
		process_mode = Node.PROCESS_MODE_ALWAYS
		_return_focus = return_focus
		var dim := ColorRect.new()
		dim.color = Color(INK, 0.7)
		dim.set_anchors_preset(Control.PRESET_FULL_RECT)
		dim.mouse_filter = Control.MOUSE_FILTER_STOP
		add_child(dim)
		card = GuidePanel.new(Vector2(1100, 640), unlocked_)
		card.set_anchors_preset(Control.PRESET_CENTER)
		card.offset_left = -550.0
		card.offset_right = 550.0
		card.offset_top = -300.0
		card.offset_bottom = 340.0
		add_child(card)
		card.closed.connect(_close)

	func _ready() -> void:
		card.focus_first()

	func _close() -> void:
		if _return_focus != null and is_instance_valid(_return_focus) and _return_focus.is_visible_in_tree():
			_return_focus.grab_focus()
		dismissed.emit()
		queue_free()
