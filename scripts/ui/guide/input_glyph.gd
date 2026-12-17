class_name InputGlyph
extends Control
## Draws the key, mouse button or controller button bound to an input action, read live
## from the Input Map. One glyph per binding; the Guide lays them out in rows.
##
## Kinds: key (slanted paper keycap), mouse (little mouse with the button lit), face
## (round A/B/X/Y in their usual colours), bumper, trigger, stick, system (View/Menu).

enum Device { KEYBOARD, PAD }

const INK := PauseMenu.INK
const PINK := PauseMenu.PINK
const PAPER := PauseMenu.PAPER
const FACE_COLORS: Dictionary[String, Color] = {
	"A": Color(0.42, 0.78, 0.33), "B": Color(0.93, 0.31, 0.27),
	"X": Color(0.27, 0.56, 0.95), "Y": Color(0.97, 0.78, 0.25),
}
const KEY_NAMES: Dictionary[String, String] = {
	"Escape": "Esc", "Space": "Space", "Shift": "Shift", "Ctrl": "Ctrl", "Tab": "Tab",
}

var kind: String = "key"
var text: String = ""
## Mouse glyphs: 1 left, 2 right, 3 middle.
var mouse_button: int = 0
var glyph_height: float = 32.0


static func create(kind_: String, text_: String, height: float = 32.0, mouse_button_: int = 0) -> InputGlyph:
	var g := InputGlyph.new()
	g.kind = kind_
	g.text = text_
	g.mouse_button = mouse_button_
	g.glyph_height = height
	g.mouse_filter = Control.MOUSE_FILTER_IGNORE
	g.custom_minimum_size = g._measure()
	return g


## Glyphs for `actions` on `device`, one per distinct binding, in Input Map order.
## `first_only` keeps just the first binding of each action (used inside sentences).
static func for_actions(actions: PackedStringArray, device: Device, height: float = 32.0, first_only: bool = false) -> Array[InputGlyph]:
	var out: Array[InputGlyph] = []
	var seen: Dictionary[String, bool] = {}
	for action: String in actions:
		if not InputMap.has_action(action):
			push_warning("Guide: no input action '%s'" % action)
			continue
		for ev: InputEvent in InputMap.action_get_events(action):
			var spec: Dictionary = describe(ev)
			if spec.is_empty() or (spec.device as Device) != device:
				continue
			var key: String = "%s:%s:%d" % [spec.kind, spec.text, spec.get("mouse", 0)]
			if not seen.has(key):
				seen[key] = true
				out.append(create(spec.kind, spec.text, height, spec.get("mouse", 0)))
			if first_only:
				break
	return out


## {"device", "kind", "text"[, "mouse"]} for one input event; empty when it can't be shown.
static func describe(ev: InputEvent) -> Dictionary:
	if ev is InputEventKey:
		var k := ev as InputEventKey
		var code: Key = k.physical_keycode if k.physical_keycode != KEY_NONE else k.keycode
		# Physical keys show the label of the player's own layout (W on QWERTY, Z on AZERTY).
		var shown: Key = code
		if k.physical_keycode != KEY_NONE and DisplayServer.get_name() != "headless":
			shown = DisplayServer.keyboard_get_keycode_from_physical(code)
		var name: String = OS.get_keycode_string(shown)
		if name.is_empty():
			name = OS.get_keycode_string(code)
		return {"device": Device.KEYBOARD, "kind": "key", "text": KEY_NAMES.get(name, name)}
	if ev is InputEventMouseButton:
		var b: int = (ev as InputEventMouseButton).button_index
		var names: Dictionary[int, String] = {MOUSE_BUTTON_LEFT: "Left click", MOUSE_BUTTON_RIGHT: "Right click", MOUSE_BUTTON_MIDDLE: "Middle click"}
		return {"device": Device.KEYBOARD, "kind": "mouse", "text": names.get(b, "Mouse %d" % b), "mouse": b}
	if ev is InputEventJoypadButton:
		match (ev as InputEventJoypadButton).button_index:
			JOY_BUTTON_A: return {"device": Device.PAD, "kind": "face", "text": "A"}
			JOY_BUTTON_B: return {"device": Device.PAD, "kind": "face", "text": "B"}
			JOY_BUTTON_X: return {"device": Device.PAD, "kind": "face", "text": "X"}
			JOY_BUTTON_Y: return {"device": Device.PAD, "kind": "face", "text": "Y"}
			JOY_BUTTON_LEFT_SHOULDER: return {"device": Device.PAD, "kind": "bumper", "text": "LB"}
			JOY_BUTTON_RIGHT_SHOULDER: return {"device": Device.PAD, "kind": "bumper", "text": "RB"}
			JOY_BUTTON_LEFT_STICK: return {"device": Device.PAD, "kind": "stick", "text": "L3"}
			JOY_BUTTON_RIGHT_STICK: return {"device": Device.PAD, "kind": "stick", "text": "R3"}
			JOY_BUTTON_BACK: return {"device": Device.PAD, "kind": "system", "text": "View"}
			JOY_BUTTON_START: return {"device": Device.PAD, "kind": "system", "text": "Menu"}
			JOY_BUTTON_MISC1: return {"device": Device.PAD, "kind": "system", "text": "Share"}
			JOY_BUTTON_DPAD_UP: return {"device": Device.PAD, "kind": "system", "text": "D-pad ↑"}
			JOY_BUTTON_DPAD_DOWN: return {"device": Device.PAD, "kind": "system", "text": "D-pad ↓"}
			JOY_BUTTON_DPAD_LEFT: return {"device": Device.PAD, "kind": "system", "text": "D-pad ←"}
			JOY_BUTTON_DPAD_RIGHT: return {"device": Device.PAD, "kind": "system", "text": "D-pad →"}
		return {}
	if ev is InputEventJoypadMotion:
		match (ev as InputEventJoypadMotion).axis:
			JOY_AXIS_LEFT_X, JOY_AXIS_LEFT_Y: return {"device": Device.PAD, "kind": "stick", "text": "L"}
			JOY_AXIS_RIGHT_X, JOY_AXIS_RIGHT_Y: return {"device": Device.PAD, "kind": "stick", "text": "R"}
			JOY_AXIS_TRIGGER_LEFT: return {"device": Device.PAD, "kind": "trigger", "text": "LT"}
			JOY_AXIS_TRIGGER_RIGHT: return {"device": Device.PAD, "kind": "trigger", "text": "RT"}
	return {}


func _font_size() -> int:
	return int(glyph_height * 0.5)


func _measure() -> Vector2:
	var h: float = glyph_height
	var font: Font = ThemeDB.fallback_font
	match kind:
		"key":
			var tw: float = font.get_string_size(text, HORIZONTAL_ALIGNMENT_LEFT, -1, _font_size()).x
			return Vector2(maxf(h * 1.05, tw + h * 0.75), h)
		"mouse":
			return Vector2(h * 0.78, h)
		"face", "stick":
			return Vector2(h, h)
		"bumper", "trigger":
			return Vector2(h * 1.4, h)
		_:
			var tw2: float = font.get_string_size(text, HORIZONTAL_ALIGNMENT_LEFT, -1, int(_font_size() * 0.85)).x
			return Vector2(tw2 + h * 0.7, h)


func _draw() -> void:
	var font: Font = get_theme_default_font()
	var w: float = size.x
	var h: float = size.y
	var fs: int = _font_size()
	match kind:
		"key":
			var lean: float = h * 0.16
			var cap := PackedVector2Array([Vector2(lean, 0), Vector2(w, 0), Vector2(w - lean, h - 3), Vector2(0, h - 3)])
			var base := PackedVector2Array()
			for p: Vector2 in cap:
				base.append(p + Vector2(0, 3))
			draw_colored_polygon(base, Color(PAPER, 0.35))
			draw_colored_polygon(cap, PAPER)
			_text_centered(font, Rect2(0, 0, w, h - 3), text, fs, INK)
		"mouse":
			_draw_mouse(w, h)
		"face":
			var c := Vector2(w, h) * 0.5
			var r: float = h * 0.5 - 1.0
			draw_circle(c, r, Color(INK, 0.9))
			draw_circle(c, r, FACE_COLORS.get(text, PAPER), false, 2.5, true)
			_text_centered(font, Rect2(0, 0, w, h), text, fs + 1, FACE_COLORS.get(text, PAPER))
		"stick":
			var c2 := Vector2(w, h) * 0.5
			draw_circle(c2, h * 0.5 - 1.0, Color(PAPER, 0.16))
			draw_circle(c2, h * 0.5 - 1.0, PAPER, false, 2.0, true)
			draw_circle(c2, h * 0.32, Color(PAPER, 0.3), false, 1.5, true)
			_text_centered(font, Rect2(0, 0, w, h), text, int(fs * 0.9), PAPER)
		"bumper":
			var r2 := Rect2(1, h * 0.18, w - 2, h * 0.64)
			_rounded(r2, h * 0.14, PAPER, Color(INK, 0.9))
			_text_centered(font, Rect2(0, 0, w, h), text, int(fs * 0.85), PAPER)
		"trigger":
			var tr := Rect2(w * 0.12, 1, w * 0.76, h - 2)
			_rounded(tr, h * 0.2, PAPER, Color(INK, 0.9), true)
			_text_centered(font, Rect2(0, 2, w, h), text, int(fs * 0.85), PAPER)
		_:
			_rounded(Rect2(1, h * 0.14, w - 2, h * 0.72), h * 0.36, Color(PAPER, 0.7), Color(INK, 0.9))
			_text_centered(font, Rect2(0, 0, w, h), text, int(fs * 0.85), PAPER)


func _text_centered(font: Font, r: Rect2, s: String, fs: int, col: Color) -> void:
	var asc: float = font.get_ascent(fs)
	var desc: float = font.get_descent(fs)
	var y: float = r.position.y + (r.size.y - (asc + desc)) * 0.5 + asc
	draw_string(font, Vector2(r.position.x, y), s, HORIZONTAL_ALIGNMENT_CENTER, r.size.x, fs, col)


## Outlined rounded box; `tall_top` rounds the top corners more (trigger shape).
func _rounded(r: Rect2, radius: float, line: Color, fill: Color, tall_top: bool = false) -> void:
	var sb := StyleBoxFlat.new()
	sb.bg_color = fill
	sb.border_color = line
	sb.set_border_width_all(2)
	sb.set_corner_radius_all(int(radius))
	if tall_top:
		sb.corner_radius_top_left = int(radius * 2.2)
		sb.corner_radius_top_right = int(radius * 2.2)
	sb.anti_aliasing = true
	draw_style_box(sb, r)


func _draw_mouse(w: float, h: float) -> void:
	var body := Rect2(1, 1, w - 2, h - 2)
	var sb := StyleBoxFlat.new()
	sb.bg_color = Color(INK, 0.9)
	sb.border_color = PAPER
	sb.set_border_width_all(2)
	sb.set_corner_radius_all(int(w * 0.48))
	sb.anti_aliasing = true
	draw_style_box(sb, body)
	var split: float = h * 0.44
	var mid: float = w * 0.5
	# Lit button: the left or right half of the top, or the wheel for the middle button.
	match mouse_button:
		MOUSE_BUTTON_LEFT, MOUSE_BUTTON_RIGHT:
			var left: bool = mouse_button == MOUSE_BUTTON_LEFT
			var lit := StyleBoxFlat.new()
			lit.bg_color = PINK
			lit.anti_aliasing = true
			var rr: int = int(w * 0.48) - 2
			if left:
				lit.corner_radius_top_left = rr
			else:
				lit.corner_radius_top_right = rr
			draw_style_box(lit, Rect2(3.0 if left else mid, 3, mid - 3, split - 3))
		MOUSE_BUTTON_MIDDLE:
			draw_rect(Rect2(mid - 2.5, h * 0.14, 5, h * 0.24), PINK)
	draw_line(Vector2(1, split), Vector2(w - 1, split), PAPER, 1.5)
	draw_line(Vector2(mid, 2), Vector2(mid, split), PAPER, 1.5)
