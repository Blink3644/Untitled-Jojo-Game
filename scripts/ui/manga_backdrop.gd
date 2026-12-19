class_name MangaBackdrop
extends Control
## The menu's manga page: black paper with three white-framed panels (menu on the left,
## character stage top right, info strip bottom right). The stage gets speed lines,
## halftone dots and inked ゴ marks. Draws only when the size changes.

## Where the panels' slanted edge crosses the top and bottom, as a fraction of the width.
const SLANT_TOP: float = 0.512
const SLANT_BOTTOM: float = 0.453
## Height of the stage panel, as a fraction of the height.
const STAGE_BOTTOM: float = 0.72
## Centre of the speed lines in the stage, as a fraction of the stage's box.
const FOCUS: Vector2 = Vector2(0.62, 0.55)
## ゴ marks: position in the stage box (fractions), font size at 720 p, rotation (degrees).
const GO_MARKS: Array[Vector4] = [
	Vector4(0.18, 0.22, 84, -10), Vector4(0.25, 0.47, 64, 6), Vector4(0.15, 0.68, 48, -4),
]

@export var style: MenuStyle


func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	resized.connect(queue_redraw)


## The three panels' corners for a page of `size` with `gutter` pixels between panels.
static func panel_polygons(size: Vector2, gutter: float) -> Dictionary:
	var w: float = size.x
	var h: float = size.y
	var edge := func(y: float) -> float: return w * lerpf(SLANT_TOP, SLANT_BOTTOM, y / h)
	var g: float = gutter
	var stage_bottom: float = h * STAGE_BOTTOM
	var gap: float = g * 1.5
	return {
		"menu": PackedVector2Array([Vector2(g, g), Vector2(edge.call(g), g), Vector2(edge.call(h - g), h - g), Vector2(g, h - g)]),
		"stage": PackedVector2Array([Vector2(edge.call(g) + gap, g), Vector2(w - g, g), Vector2(w - g, stage_bottom), Vector2(edge.call(stage_bottom) + gap, stage_bottom)]),
		"info": PackedVector2Array([Vector2(edge.call(stage_bottom + g) + gap, stage_bottom + g), Vector2(w - g, stage_bottom + g), Vector2(w - g, h - g), Vector2(edge.call(h - g) + gap, h - g)]),
	}


func _draw() -> void:
	if style == null:
		return
	draw_rect(Rect2(Vector2.ZERO, size), style.ink)
	var panels: Dictionary = panel_polygons(size, style.gutter)
	var stage: PackedVector2Array = panels["stage"]
	draw_colored_polygon(panels["menu"], style.panel)
	draw_colored_polygon(stage, style.stage)
	draw_colored_polygon(panels["info"], style.paper)
	_draw_speed_lines(stage)
	_draw_dots(stage)
	_draw_go_marks(stage)
	for key: String in ["menu", "stage", "info"]:
		var poly: PackedVector2Array = panels[key]
		var closed: PackedVector2Array = poly.duplicate()
		closed.append(poly[0])
		draw_polyline(closed, style.paper, style.panel_border, true)


func _box_of(poly: PackedVector2Array) -> Rect2:
	var box := Rect2(poly[0], Vector2.ZERO)
	for p: Vector2 in poly:
		box = box.expand(p)
	return box


func _draw_speed_lines(stage: PackedVector2Array) -> void:
	var box: Rect2 = _box_of(stage)
	var centre: Vector2 = box.position + box.size * FOCUS
	var reach: float = box.size.length()
	var line_color := Color(style.pink, 0.55)
	var count: int = maxi(style.speed_line_count, 1)
	for i: int in count:
		# Uneven widths read as hand-inked rather than a pattern.
		var a: float = TAU * float(i) / float(count)
		var half: float = 0.012 + 0.01 * absf(sin(float(i) * 2.3))
		var ray := PackedVector2Array([
			centre + Vector2.from_angle(a) * reach * 0.12,
			centre + Vector2.from_angle(a - half) * reach,
			centre + Vector2.from_angle(a + half) * reach,
		])
		for piece: PackedVector2Array in Geometry2D.intersect_polygons(ray, stage):
			draw_colored_polygon(piece, line_color)


func _draw_dots(stage: PackedVector2Array) -> void:
	var box: Rect2 = _box_of(stage)
	var step: float = maxf(style.dot_spacing, 4.0)
	var dot := Color(style.ink, 0.5)
	var y: float = box.position.y + step * 0.5
	while y < box.end.y:
		var x: float = box.position.x + step * 0.5
		while x < box.position.x + box.size.x * 0.6:
			var p := Vector2(x, y)
			if Geometry2D.is_point_in_polygon(p, stage):
				# Dots fade out towards the character.
				var t: float = (x - box.position.x) / (box.size.x * 0.6)
				draw_circle(p, style.dot_radius * (1.0 - t * 0.7), Color(dot, dot.a * (1.0 - t)))
			x += step
		y += step


func _draw_go_marks(stage: PackedVector2Array) -> void:
	var font: Font = style.display_font
	if font == null:
		return
	var box: Rect2 = _box_of(stage)
	var scale_by: float = size.y / 720.0
	for mark: Vector4 in GO_MARKS:
		var at: Vector2 = box.position + box.size * Vector2(mark.x, mark.y)
		var font_size: int = int(mark.z * scale_by)
		draw_set_transform(at, deg_to_rad(mark.w))
		draw_string_outline(font, Vector2.ZERO, "ゴ", HORIZONTAL_ALIGNMENT_LEFT, -1, font_size, 6, style.ink)
		draw_string(font, Vector2.ZERO, "ゴ", HORIZONTAL_ALIGNMENT_LEFT, -1, font_size, style.lilac)
	draw_set_transform(Vector2.ZERO)
