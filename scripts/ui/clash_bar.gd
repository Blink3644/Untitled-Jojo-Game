class_name ClashBar
extends Control
## Barrage clash tug-of-war as a HUD bar (option B): a slanted ink-rimmed bar at the top
## of the screen, your colour from one end and the rival's from the other, meeting at a
## bright seam that slides with the balance. Under it a key prompt that kicks on every
## tap. Shown only while a clash is on.

@export var color_a: Color = Color(1.0, 0.32, 0.22)
@export var color_b: Color = Color(0.68, 0.36, 1.0)
@export var bar_size: Vector2 = Vector2(560, 34)
@export var prompt: String = "E"

const INK: Color = Color(0.102, 0.071, 0.125)
const HOT: Color = Color(1.0, 0.97, 0.88)

## -1..1, + = side A (left) winning.
var balance: float = 0.0
var _shown: float = 0.0
var _kick: float = 0.0
var _time: float = 0.0
var _alpha: float = 0.0
var _on: bool = false
var _flash: float = 0.0
var _winner: int = 0


func _ready() -> void:
	set_anchors_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_IGNORE


func show_clash(on: bool) -> void:
	_on = on
	if on:
		_winner = 0
		balance = 0.0
		_shown = 0.0


## A tap by the local player: the prompt kicks.
func tap() -> void:
	_kick = 1.0


## The ruling: the bar flashes in the winner's colour and fades away.
func finish(winner: int) -> void:
	_winner = winner
	_flash = 1.0
	_on = false


func _process(delta: float) -> void:
	_time += delta
	_shown = lerpf(_shown, balance, 1.0 - exp(-delta * 10.0))
	_kick = move_toward(_kick, 0.0, delta * 6.0)
	_flash = move_toward(_flash, 0.0, delta * 2.2)
	_alpha = move_toward(_alpha, 1.0 if (_on or _flash > 0.0) else 0.0, delta * 8.0)
	queue_redraw()


func _draw() -> void:
	if _alpha <= 0.001:
		return
	var vp: Vector2 = get_viewport_rect().size
	var slant: float = 16.0
	var size: Vector2 = bar_size
	var top_left := Vector2((vp.x - size.x) * 0.5, 54.0)
	var pop: float = 1.0 + 0.04 * _flash
	var c: Vector2 = top_left + size * 0.5
	var pts := func(x0: float, x1: float, grow: float) -> PackedVector2Array:
		# A parallelogram from x0 to x1 (bar-local), grown by `grow` px.
		var y0: float = -size.y * 0.5 - grow
		var y1: float = size.y * 0.5 + grow
		var arr := PackedVector2Array([
			Vector2(x0 + slant * 0.5, y0), Vector2(x1 + slant * 0.5, y0),
			Vector2(x1 - slant * 0.5, y1), Vector2(x0 - slant * 0.5, y1)])
		for i: int in arr.size():
			arr[i] = c + arr[i] * pop
		return arr
	var hx: float = size.x * 0.5
	var a: float = _alpha
	# Ink rim and a drop shadow.
	draw_colored_polygon(pts.call(-hx - 7, hx + 7, 7), Color(0, 0, 0, 0.35 * a))
	draw_colored_polygon(pts.call(-hx - 5, hx + 5, 5), Color(INK, a))
	# The seam: where the two colours meet (balance + pushes it right, toward B).
	var seam: float = clampf(_shown, -1.0, 1.0) * hx
	var ca: Color = color_a
	var cb: Color = color_b
	if _flash > 0.0 and _winner != 0:
		var wc: Color = color_a if _winner > 0 else color_b
		ca = ca.lerp(wc.lightened(0.3), _flash)
		cb = cb.lerp(wc.lightened(0.3), _flash)
	draw_colored_polygon(pts.call(-hx, seam, 0), Color(ca, a))
	draw_colored_polygon(pts.call(seam, hx, 0), Color(cb, a))
	# Flat toon shading: a lighter band on the top third of each side.
	var band_y: float = -size.y * 0.5
	var band_h: float = size.y * 0.3
	for seg: Array in [[-hx, seam, ca], [seam, hx, cb]]:
		var x0: float = float(seg[0])
		var x1: float = float(seg[1])
		if x1 - x0 < 2.0:
			continue
		var band := PackedVector2Array([
			c + Vector2(x0 + slant * 0.5, band_y) * pop, c + Vector2(x1 + slant * 0.5, band_y) * pop,
			c + Vector2(x1 + slant * 0.5 - slant * band_h / size.y, band_y + band_h) * pop,
			c + Vector2(x0 + slant * 0.5 - slant * band_h / size.y, band_y + band_h) * pop])
		draw_colored_polygon(band, Color((seg[2] as Color).lightened(0.35), 0.8 * a))
	# Centre tick: where even is.
	draw_line(c + Vector2(slant * 0.5, -size.y * 0.5) * pop, c + Vector2(-slant * 0.5, size.y * 0.5) * pop, Color(INK, 0.5 * a), 2.0)
	# The seam itself: a white-hot slanted blade with a flickering spark diamond.
	if _on or _flash > 0.0:
		var flick: float = 0.8 + 0.2 * sin(_time * 55.0)
		var sx: Vector2 = c + Vector2(seam, 0) * pop
		var blade := PackedVector2Array([
			sx + Vector2(slant * 0.5 - 3, -size.y * 0.5 - 6), sx + Vector2(slant * 0.5 + 3, -size.y * 0.5 - 6),
			sx + Vector2(-slant * 0.5 + 3, size.y * 0.5 + 6), sx + Vector2(-slant * 0.5 - 3, size.y * 0.5 + 6)])
		draw_colored_polygon(blade, Color(HOT, a))
		var r: float = 15.0 * flick
		var diamond := PackedVector2Array([sx + Vector2(0, -r), sx + Vector2(r * 0.6, 0), sx + Vector2(0, r), sx + Vector2(-r * 0.6, 0)])
		draw_colored_polygon(diamond, Color(HOT, a * 0.9))
		draw_polyline(diamond + PackedVector2Array([diamond[0]]), Color(INK, a), 2.0)
	# Key prompt under the bar: an ink keycap that kicks on each tap.
	if _on:
		var kick: float = _kick
		var cap_c: Vector2 = c + Vector2(0, size.y * 0.5 + 40 - 6 * kick)
		var cap_r: float = 22.0 * (1.0 + 0.22 * kick)
		var cap := Rect2(cap_c - Vector2(cap_r, cap_r), Vector2(cap_r, cap_r) * 2.0)
		draw_rect(cap.grow(4), Color(INK, a))
		draw_rect(cap, Color(HOT.lerp(Color(1.0, 0.84, 0.3), kick), a))
		var font: Font = get_theme_default_font()
		var fs: int = int(26 * (1.0 + 0.2 * kick))
		var tsize: Vector2 = font.get_string_size(prompt, HORIZONTAL_ALIGNMENT_LEFT, -1, fs)
		draw_string(font, cap_c + Vector2(-tsize.x * 0.5, tsize.y * 0.32), prompt, HORIZONTAL_ALIGNMENT_LEFT, -1, fs, Color(INK, a))
		var hint: String = "MASH"
		var hs: Vector2 = font.get_string_size(hint, HORIZONTAL_ALIGNMENT_LEFT, -1, 20)
		draw_string_outline(font, cap_c + Vector2(-hs.x - cap_r - 14, hs.y * 0.32), hint, HORIZONTAL_ALIGNMENT_LEFT, -1, 20, 6, Color(INK, a))
		draw_string(font, cap_c + Vector2(-hs.x - cap_r - 14, hs.y * 0.32), hint, HORIZONTAL_ALIGNMENT_LEFT, -1, 20, Color(HOT, a))
