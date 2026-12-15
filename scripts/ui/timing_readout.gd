class_name TimingReadout
extends Control
## Training feedback under the crosshair when you defend against the dummy: the result
## word (PERFECT BLOCK, BLOCK, HIT...) and, when you missed the perfect window, how many
## frames early or late you were. Only shown while a training dummy is in the arena.

const GOLD := Color(1.0, 0.76, 0.2)
const PINK := PauseMenu.PINK
const PAPER := PauseMenu.PAPER
const INK := PauseMenu.INK
const HOLD_S: float = 1.1
const FADE_S: float = 0.35

var _word: String = ""
var _detail: String = ""
var _perfect: bool = false
var _age: float = 99.0
## Last few results as small chips under the main line: true = perfect.
var _history: Array[bool] = []


func _init() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	set_anchors_preset(Control.PRESET_FULL_RECT)


## `frames` < 0 = early, > 0 = late, 0 with perfect = inside the window.
## `replace`: corrects the last result (a late press found after the hit).
func show_result(word: String, perfect: bool, frames: int = 0, window: int = 0, replace: bool = false) -> void:
	_word = word
	_perfect = perfect
	if perfect:
		_detail = "frame %d of %d" % [frames, window] if window > 0 else ""
	elif frames < -30:
		_detail = "guard was already up"
	elif frames < 0:
		_detail = "%d frame%s early" % [-frames, "" if frames == -1 else "s"]
	elif frames > 0:
		_detail = "%d frame%s late" % [frames, "" if frames == 1 else "s"]
	else:
		_detail = ""
	_age = 0.0
	if replace and not _history.is_empty():
		_history.pop_back()
	_history.append(perfect)
	if _history.size() > 8:
		_history.pop_front()
	queue_redraw()


func _process(delta: float) -> void:
	if _age < HOLD_S + FADE_S:
		_age += delta
		queue_redraw()


func _draw() -> void:
	if _word.is_empty() or _age >= HOLD_S + FADE_S:
		return
	var alpha: float = 1.0 - clampf((_age - HOLD_S) / FADE_S, 0.0, 1.0)
	# Pop in: a quick overshoot on the first 0.12 s.
	var pop: float = 1.0 + 0.25 * maxf(0.0, 1.0 - _age / 0.12)
	var font: Font = get_theme_default_font()
	var centre := Vector2(size.x * 0.5, size.y * 0.17)
	var main_size: int = int(40 * pop)
	var col: Color = GOLD if _perfect else PAPER
	var w: float = font.get_string_size(_word, HORIZONTAL_ALIGNMENT_LEFT, -1, main_size).x
	# Ink slash behind the word, slanted like the menu slabs.
	var sw: float = w + 70.0
	var sh: float = 52.0
	var lean: float = 14.0
	var c := centre + Vector2(0, -14)
	var slab := PackedVector2Array([c + Vector2(-sw * 0.5 + lean, -sh * 0.5), c + Vector2(sw * 0.5 + lean, -sh * 0.5),
		c + Vector2(sw * 0.5 - lean, sh * 0.5), c + Vector2(-sw * 0.5 - lean, sh * 0.5)])
	draw_colored_polygon(slab, Color(INK, 0.82 * alpha))
	var edge: Color = GOLD if _perfect else PINK
	draw_colored_polygon(PackedVector2Array([slab[3], slab[2], slab[2] + Vector2(0, 4), slab[3] + Vector2(0, 4)]), Color(edge, alpha))
	var pos := Vector2(centre.x - w * 0.5, centre.y)
	draw_string_outline(font, pos, _word, HORIZONTAL_ALIGNMENT_LEFT, -1, main_size, 8, Color(INK, alpha))
	draw_string(font, pos, _word, HORIZONTAL_ALIGNMENT_LEFT, -1, main_size, Color(col, alpha))
	if not _detail.is_empty():
		var dcol: Color = PAPER
		var dw: float = font.get_string_size(_detail, HORIZONTAL_ALIGNMENT_LEFT, -1, 22).x
		var dpos := Vector2(centre.x - dw * 0.5, centre.y + 38)
		draw_string_outline(font, dpos, _detail, HORIZONTAL_ALIGNMENT_LEFT, -1, 22, 8, Color(INK, alpha))
		draw_string(font, dpos, _detail, HORIZONTAL_ALIGNMENT_LEFT, -1, 22, Color(dcol, alpha))
	# History chips: thin slanted ticks, gold = perfect.
	var n: int = _history.size()
	var x0: float = centre.x - (n * 20.0) * 0.5
	for i: int in n:
		var x: float = x0 + i * 20.0
		var y: float = centre.y + 48
		var tick := PackedVector2Array([Vector2(x + 6, y), Vector2(x + 16, y), Vector2(x + 10, y + 18), Vector2(x, y + 18)])
		var outline := tick.duplicate()
		outline.append(tick[0])
		draw_colored_polygon(tick, Color(GOLD if _history[i] else PINK, alpha))
		draw_polyline(outline, Color(INK, alpha), 2.0)
