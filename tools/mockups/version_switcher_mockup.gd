extends SceneTree
## Renders the version switcher mockups over the real main menu with made-up data.
## OUT=dir xvfb-run -a godot --rendering-method gl_compatibility --resolution 1280x720 --script res://tools/mockups/version_switcher_mockup.gd

const MAIN := {"tag": "playtest-d52c26b", "kind": "main", "title": "Update 8", "date": "2026-12-16",
	"detail": "Main release", "about": "What's new card, no crash prompt after updating.", "size_mb": 39}
const ANIM := {"tag": "test-combat-animations-4f1e2a9", "kind": "test", "title": "Combat animations test", "date": "2026-12-16",
	"detail": "Built on Update 8", "about": "Weightier punches, per-arm barrage, hits land where they hit.", "size_mb": 39}
const LOOSE := {"tag": "test-loose-parts-8c03b17", "kind": "test", "title": "Loose parts test", "date": "2026-12-16",
	"detail": "Built on Update 8", "about": "Coats and hair swing and settle after every move.", "size_mb": 39}

var out: String


func _initialize() -> void:
	out = OS.get_environment("OUT")
	await _shot("1_versions_on_main.png", false, func(menu: Control) -> void:
		var o := VersionPanel.Overlay.new(_entries("playtest-d52c26b"), "You're on Update 8.", "Switching downloads that version and restarts the game.")
		menu.add_child(o))
	await _shot("2_switching.png", false, func(menu: Control) -> void:
		var o := VersionPanel.Overlay.new(_entries("playtest-d52c26b"), "You're on Update 8.", "Switching downloads that version and restarts the game.")
		menu.add_child(o)
		o.card.set_progress(ANIM.tag, 14.0, 39.0))
	await _shot("3_main_menu_on_test.png", true, func(_menu: Control) -> void: pass)
	await _shot("4_versions_on_test.png", true, func(menu: Control) -> void:
		var o := VersionPanel.Overlay.new(_entries(ANIM.tag), "You're on Combat animations test.", "Switching downloads that version and restarts the game.")
		menu.add_child(o))
	await _shot("5_join_mismatch.png", false, func(menu: Control) -> void:
		menu.add_child(MismatchMock.new()))
	quit()


func _entries(current: String) -> Array[Dictionary]:
	var out_e: Array[Dictionary] = []
	for e: Dictionary in [MAIN, ANIM, LOOSE]:
		var d: Dictionary = e.duplicate()
		d["current"] = d.tag == current
		out_e.append(d)
	return out_e


func _shot(file: String, on_test: bool, setup: Callable) -> void:
	var menu: Control = load("res://scenes/main_menu.tscn").instantiate()
	root.add_child(menu)
	await process_frame
	menu.add_child(CornerMock.new(on_test))
	setup.call(menu)
	for i: int in 12:
		await process_frame
	root.get_viewport().get_texture().get_image().save_png(out.path_join(file))
	menu.queue_free()
	await process_frame


## Bottom-right corner: "Update 8 · Versions · What's new", or the amber test tag on a test build.
class CornerMock extends Control:
	var on_test: bool

	func _init(on_test_: bool) -> void:
		on_test = on_test_
		set_anchors_preset(Control.PRESET_FULL_RECT)
		mouse_filter = Control.MOUSE_FILTER_IGNORE

	func _draw() -> void:
		var font: Font = get_theme_default_font()
		var w: float = size.x
		var h: float = size.y
		var muted: Color = WhatsNewPanel.MUTED
		if on_test:
			# Top-right banner so a test build never passes for the main release.
			var bw: float = 330.0
			var tag := PackedVector2Array([Vector2(w - bw, 18), Vector2(w - 18, 18), Vector2(w - 30, 62), Vector2(w - bw - 12, 62)])
			draw_colored_polygon(tag, VersionPanel.AMBER)
			draw_string(font, Vector2(w - bw, 36), "TEST BUILD", HORIZONTAL_ALIGNMENT_CENTER, bw - 24, 13, PauseMenu.INK)
			draw_string(font, Vector2(w - bw, 56), "COMBAT ANIMATIONS TEST", HORIZONTAL_ALIGNMENT_CENTER, bw - 24, 19, PauseMenu.INK)
			_links(font, w, h, "Combat animations test", VersionPanel.AMBER, muted)
		else:
			_links(font, w, h, "Update 8", muted, muted)

	func _links(font: Font, w: float, h: float, name: String, name_col: Color, muted: Color) -> void:
		var parts: Array = [[name, name_col], ["  ·  ", muted], ["Versions", PauseMenu.PINK], ["  ·  ", muted], ["What's new", muted]]
		var total: float = 0.0
		for p: Array in parts:
			total += font.get_string_size(p[0], HORIZONTAL_ALIGNMENT_LEFT, -1, 18).x
		var x: float = w - 24 - total
		for p: Array in parts:
			draw_string(font, Vector2(x, h - 26), p[0], HORIZONTAL_ALIGNMENT_LEFT, -1, 18, p[1])
			x += font.get_string_size(p[0], HORIZONTAL_ALIGNMENT_LEFT, -1, 18).x


## Join refused because the host runs another version: one press switches and rejoins.
class MismatchMock extends CanvasLayer:
	func _init() -> void:
		layer = 30
		var dim := ColorRect.new()
		dim.color = Color(PauseMenu.INK, 0.7)
		dim.set_anchors_preset(Control.PRESET_FULL_RECT)
		add_child(dim)
		var card := Card.new()
		card.position = Vector2(1280 * 0.5 - 330, 720 * 0.5 - 150)
		card.size = Vector2(660, 320)
		add_child(card)
		var go := PauseMenu.SlantButton.new("SWITCH AND JOIN")
		go.centered = true
		go.font_size = 24
		go.custom_minimum_size = Vector2(290, 54)
		go.size = go.custom_minimum_size
		go.position = Vector2(70, 222)
		card.add_child(go)
		var no := PauseMenu.SlantButton.new("CANCEL")
		no.centered = true
		no.font_size = 24
		no.custom_minimum_size = Vector2(170, 54)
		no.size = no.custom_minimum_size
		no.position = Vector2(395, 222)
		card.add_child(no)
		card.ready.connect(go.grab_focus)

	class Card extends Control:
		func _draw() -> void:
			WhatsNewPanel.draw_card(self, size)
			var font: Font = get_theme_default_font()
			draw_string(font, Vector2(70, 72), "DIFFERENT VERSION", HORIZONTAL_ALIGNMENT_LEFT, -1, 40, PauseMenu.PINK)
			draw_string(font, Vector2(70, 120), "Elijah is playing", HORIZONTAL_ALIGNMENT_LEFT, -1, 20, PauseMenu.PAPER)
			draw_string(font, Vector2(70, 152), "COMBAT ANIMATIONS TEST", HORIZONTAL_ALIGNMENT_LEFT, -1, 28, VersionPanel.AMBER)
			draw_string(font, Vector2(70, 186), "You're on Update 8. Switch to join them (39 MB, then rejoins).", HORIZONTAL_ALIGNMENT_LEFT, 540, 17, WhatsNewPanel.MUTED)
