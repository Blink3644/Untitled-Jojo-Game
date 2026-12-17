class_name PauseMenu
extends CanvasLayer
## In-match menu on Esc / Start: resume, swap your character on the spot, or go back to
## the main menu. The fight is online, so nothing actually pauses; while the menu is open
## your fighter just stands still (see Player._gather_input).

signal character_picked(model_id: String)
signal main_menu_pressed
## The player wrote feedback and pressed Send.
signal feedback_sent(note: String, include_log: bool)

const INK := Color(0.102, 0.071, 0.125)
const PINK := Color(1.0, 0.23, 0.42)
const PAPER := Color(0.96, 0.93, 0.88)
const PANEL_WIDTH: float = 560.0
const BUTTON_SIZE := Vector2(380, 58)
const SLIDE_S: float = 0.14

## True while any PauseMenu is open: gameplay input reads this to stay neutral.
static var is_open: bool = false

var _root: Control
var _panel: SidePanel
var _resume: SlantButton
var _character: SlantButton
var _feedback: SlantButton
var _leave: SlantButton
var _dummy: SlantButton
var _guide: SlantButton
var _main_page: Control
## The Dummy page (training dummy settings); swaps in for the main buttons.
var dummy_page: DummyPanel
var _report: ReportPanel
## "Update 8 · What's new" under the note; null when the build has no changelog.
var _whats_new: Button
var _changelog: Array[Dictionary] = []
var _ids: PackedStringArray = PackedStringArray()
var _index: int = 0
var _tween: Tween


func _init() -> void:
	layer = 10
	process_mode = Node.PROCESS_MODE_ALWAYS
	_build()
	_root.visible = false


func _ready() -> void:
	_resume.focus_neighbor_bottom = _character.get_path()
	_character.focus_neighbor_top = _resume.get_path()
	_character.focus_neighbor_bottom = _guide.get_path()
	_guide.focus_neighbor_top = _character.get_path()
	_guide.focus_neighbor_bottom = _dummy.get_path()
	_dummy.focus_neighbor_top = _guide.get_path()
	_dummy.focus_neighbor_bottom = _feedback.get_path()
	_feedback.focus_neighbor_top = _dummy.get_path()
	_feedback.focus_neighbor_bottom = _leave.get_path()
	_leave.focus_neighbor_top = _feedback.get_path()
	if _whats_new != null:
		_leave.focus_neighbor_bottom = _whats_new.get_path()
		_whats_new.focus_neighbor_top = _leave.get_path()


func _exit_tree() -> void:
	is_open = false


func _build() -> void:
	_root = Control.new()
	_root.set_anchors_preset(Control.PRESET_FULL_RECT)
	add_child(_root)
	var dim := ColorRect.new()
	dim.color = Color(INK, 0.45)
	dim.set_anchors_preset(Control.PRESET_FULL_RECT)
	dim.mouse_filter = Control.MOUSE_FILTER_STOP
	_root.add_child(dim)
	_panel = SidePanel.new()
	_panel.anchor_bottom = 1.0
	_panel.offset_right = PANEL_WIDTH
	_root.add_child(_panel)

	_main_page = Control.new()
	_main_page.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_panel.add_child(_main_page)
	dummy_page = DummyPanel.new()
	dummy_page.visible = false
	dummy_page.back_pressed.connect(close_dummy)
	_panel.add_child(dummy_page)

	var title := _label("MENU", 76, 8)
	title.position = Vector2(64, 92)
	title.rotation = deg_to_rad(-6.0)
	title.add_theme_color_override(&"font_color", PINK)
	_main_page.add_child(title)

	var box := VBoxContainer.new()
	box.position = Vector2(70, 186)
	box.add_theme_constant_override(&"separation", 21)
	_main_page.add_child(box)
	_resume = SlantButton.new("RESUME")
	_resume.pressed.connect(close)
	box.add_child(_resume)
	_character = SlantButton.new("")
	_character.cycler = true
	_character.tooltip_text = "Swaps your fighter right away. Health and the round carry on.\nLeft / right to change."
	_character.pressed.connect(func() -> void: _step(1))
	_character.stepped.connect(_step)
	box.add_child(_character)
	_guide = SlantButton.new("GUIDE")
	_guide.tooltip_text = "Controls and how every mechanic works."
	_guide.pressed.connect(open_guide)
	box.add_child(_guide)
	_dummy = SlantButton.new("DUMMY")
	_dummy.tooltip_text = "Spawn a training dummy and choose how it blocks, dodges and attacks."
	_dummy.pressed.connect(open_dummy)
	box.add_child(_dummy)
	_feedback = SlantButton.new("FEEDBACK")
	_feedback.tooltip_text = "Send a note (and the game log) about a bug or how something feels."
	_feedback.pressed.connect(open_feedback)
	box.add_child(_feedback)
	_leave = SlantButton.new("MAIN MENU")
	_leave.pressed.connect(func() -> void: main_menu_pressed.emit())
	box.add_child(_leave)

	var note := _label("The fight keeps going while this is open.", 17, 2)
	note.position = Vector2(74, 650)
	note.modulate = Color(1, 1, 1, 0.7)
	_main_page.add_child(note)

	_changelog = Changelog.load_entries()
	if not _changelog.is_empty():
		var link := WhatsNewPanel.Link.new(WhatsNewPanel.current_title(_changelog))
		link.tooltip_text = Changelog.build_version()
		link.position = Vector2(64, 676)
		link.pressed.connect(open_whats_new)
		_main_page.add_child(link)
		_whats_new = link


	_report = ReportPanel.new("FEEDBACK", "Bug, idea, or something that feels off?",
		"What happened? What were you doing?", "SEND", "CANCEL")
	_report.visible = false
	_report.send_pressed.connect(func(note: String, include_log: bool) -> void:
		if note.is_empty():
			_report.set_status("Write a note first.")
			return
		_report.set_busy(true)
		_report.set_status("Sending...")
		feedback_sent.emit(note, include_log))
	_report.cancel_pressed.connect(close_feedback)
	_root.add_child(_report)


func _label(text: String, font_size: int, outline: int) -> Label:
	var label := Label.new()
	label.text = text
	label.add_theme_font_size_override(&"font_size", font_size)
	label.add_theme_color_override(&"font_outline_color", INK)
	label.add_theme_constant_override(&"outline_size", outline * 2)
	label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	return label


## Fills the character list; `current` is selected. Ends the match for a friend when you're
## the host, so the Main menu hover tip says so.
func setup(ids: PackedStringArray, current: String, is_host: bool) -> void:
	_ids = ids
	_index = maxi(0, _ids.find(current))
	_leave.tooltip_text = "Ends the match for your friend too." if is_host else "Leaves the match. You can join again from the menu."
	_show_character()


func _step(dir: int) -> void:
	if _ids.size() < 2:
		return
	_index = posmod(_index + dir, _ids.size())
	_show_character()
	character_picked.emit(_ids[_index])


func _show_character() -> void:
	var shown: String = CharacterModel.display_name_of(_ids[_index]) if not _ids.is_empty() else "Default"
	_character.text_value = shown.to_upper()
	_character.caption = "CHARACTER"
	_character.queue_redraw()


func open_dummy() -> void:
	_main_page.visible = false
	dummy_page.visible = true
	dummy_page.focus_first()


func close_dummy() -> void:
	dummy_page.visible = false
	_main_page.visible = true
	_dummy.grab_focus()


func open_guide() -> void:
	add_child(GuidePanel.Overlay.new(_guide))


func open_whats_new() -> void:
	if _changelog.is_empty():
		return
	add_child(WhatsNewPanel.Overlay.new(_changelog, "You're on %s." % WhatsNewPanel.current_title(_changelog), _whats_new))


func open_feedback() -> void:
	_report.clear()
	_report.visible = true
	_report.focus_note()


func close_feedback() -> void:
	_report.visible = false
	_feedback.grab_focus()


## Shows how sending went; closes the card after a moment when it worked.
func show_feedback_result(ok: bool, message: String) -> void:
	_report.set_status(message)
	_report.set_busy(false)
	if ok:
		get_tree().create_timer(1.2).timeout.connect(func() -> void:
			if _report.visible:
				close_feedback())


func _unhandled_input(event: InputEvent) -> void:
	if _report.visible and event.is_action_pressed(&"ui_cancel"):
		get_viewport().set_input_as_handled()
		close_feedback()
		return
	if dummy_page.visible and event.is_action_pressed(&"ui_cancel"):
		get_viewport().set_input_as_handled()
		close_dummy()
		return
	if event.is_action_pressed(&"release_mouse") or (_root.visible and event.is_action_pressed(&"ui_cancel")):
		get_viewport().set_input_as_handled()
		if _root.visible:
			close()
		else:
			open()


func open() -> void:
	if _root.visible:
		return
	is_open = true
	_root.visible = true
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	_panel.position.x = -PANEL_WIDTH * 0.35
	_root.modulate.a = 0.0
	if _tween != null:
		_tween.kill()
	_tween = create_tween().set_parallel().set_ease(Tween.EASE_OUT).set_trans(Tween.TRANS_CUBIC)
	_tween.tween_property(_panel, "position:x", 0.0, SLIDE_S)
	_tween.tween_property(_root, "modulate:a", 1.0, SLIDE_S)
	if is_inside_tree():
		_resume.grab_focus()


func close() -> void:
	if not _root.visible:
		return
	is_open = false
	_root.visible = false
	_report.visible = false
	dummy_page.visible = false
	_main_page.visible = true
	for child: Node in get_children():
		if child is WhatsNewPanel.Overlay:
			child.queue_free()
	Input.mouse_mode = Input.MOUSE_MODE_CAPTURED


## The slanted ink slab the buttons sit on, with a pink edge like the HUD bars.
class SidePanel extends Control:
	func _ready() -> void:
		mouse_filter = Control.MOUSE_FILTER_IGNORE

	func _draw() -> void:
		var h: float = size.y
		var w: float = size.x
		var lean: float = 90.0
		draw_colored_polygon(PackedVector2Array([Vector2(0, 0), Vector2(w, 0), Vector2(w - lean, h), Vector2(0, h)]), INK)
		draw_colored_polygon(PackedVector2Array([Vector2(w, 0), Vector2(w + 10, 0), Vector2(w + 10 - lean, h), Vector2(w - lean, h)]), PINK)
		draw_colored_polygon(PackedVector2Array([Vector2(w + 22, 0), Vector2(w + 26, 0), Vector2(w + 26 - lean, h), Vector2(w + 22 - lean, h)]), Color(PINK, 0.6))
		# Screentone dots fading down the slab.
		var step: float = 14.0
		var y: float = h * 0.55
		while y < h:
			var r: float = remap(y, h * 0.55, h, 0.4, 2.6)
			var x: float = 8.0
			var odd: bool = int(y / step) % 2 == 1
			while x < w - lean * (y / h) - 8.0:
				draw_circle(Vector2(x + (step * 0.5 if odd else 0.0), y), r, Color(PINK, 0.14))
				x += step
			y += step


## A parallelogram button: ink with a paper outline, pink and nudged right when focused.
## As a cycler it shows a small caption and ◀ value ▶; clicking the left third steps back.
class SlantButton extends Button:
	signal stepped(dir: int)

	var label_text: String = ""
	var caption: String = ""
	var text_value: String = ""
	var cycler: bool = false
	var font_size: int = 30
	var centered: bool = false

	func _init(text_: String) -> void:
		label_text = text_
		custom_minimum_size = BUTTON_SIZE
		focus_mode = Control.FOCUS_ALL
		flat = true
		for s: StringName in [&"normal", &"hover", &"pressed", &"focus", &"hover_pressed"]:
			add_theme_stylebox_override(s, StyleBoxEmpty.new())
		mouse_entered.connect(grab_focus)
		focus_entered.connect(queue_redraw)
		focus_exited.connect(queue_redraw)

	func _gui_input(event: InputEvent) -> void:
		if not cycler:
			return
		if event.is_action_pressed(&"ui_left"):
			stepped.emit(-1)
			accept_event()
		elif event.is_action_pressed(&"ui_right"):
			stepped.emit(1)
			accept_event()
		elif event is InputEventMouseButton and event.pressed and (event as InputEventMouseButton).button_index == MOUSE_BUTTON_LEFT \
				and (event as InputEventMouseButton).position.x < size.x * 0.33:
			stepped.emit(-1)
			accept_event()

	func _draw() -> void:
		var on: bool = has_focus()
		var w: float = size.x
		var h: float = size.y
		var lean: float = h * 0.27
		var dx: float = 16.0 if on else 0.0
		var shape := PackedVector2Array([Vector2(dx + lean, 0), Vector2(dx + w + lean, 0), Vector2(dx + w - lean, h), Vector2(dx - lean, h)])
		if on:
			var shadow := PackedVector2Array()
			for p: Vector2 in shape:
				shadow.append(p + Vector2(7, 7))
			draw_colored_polygon(shadow, Color(0, 0, 0, 0.55))
		draw_colored_polygon(shape, PINK if on else Color(INK, 0.95))
		var outline := shape.duplicate()
		outline.append(shape[0])
		draw_polyline(outline, PAPER if not on else INK, 3.0)
		var font: Font = get_theme_default_font()
		var fg: Color = INK if on else PAPER
		if cycler:
			draw_string(font, Vector2(dx + 4, -8), caption, HORIZONTAL_ALIGNMENT_LEFT, -1, 15, Color(PAPER, 0.75))
			draw_string(font, Vector2(dx + 14, h * 0.5 + 11), "◀", HORIZONTAL_ALIGNMENT_LEFT, -1, 28, fg)
			draw_string(font, Vector2(dx + w - 40, h * 0.5 + 11), "▶", HORIZONTAL_ALIGNMENT_LEFT, -1, 28, fg)
			draw_string(font, Vector2(dx + 50, h * 0.5 + 11), text_value, HORIZONTAL_ALIGNMENT_CENTER, w - 100, 30, fg)
		else:
			var base: float = h * 0.5 + font_size * 0.36
			if centered:
				draw_string(font, Vector2(dx, base), label_text, HORIZONTAL_ALIGNMENT_CENTER, w, font_size, fg)
			else:
				draw_string(font, Vector2(dx + 26, base), label_text, HORIZONTAL_ALIGNMENT_LEFT, w - 40, font_size, fg)
