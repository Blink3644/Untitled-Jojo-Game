extends SceneTree
## Renders the version switcher UI (real classes) over the real main menu with made-up data.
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
		var p := VersionPanel.MismatchPrompt.new("Elijah", "Combat animations test", "Update 8", 39, true)
		menu.add_child(p)
		p.set_busy("Downloading 14 / 39 MB..."))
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
	var corner := VersionPanel.CornerLinks.new("Combat animations test" if on_test else "Update 8", on_test, true, true)
	corner.set_anchors_and_offsets_preset(Control.PRESET_BOTTOM_RIGHT, Control.PRESET_MODE_MINSIZE, 18)
	corner.grow_horizontal = Control.GROW_DIRECTION_BEGIN
	corner.grow_vertical = Control.GROW_DIRECTION_BEGIN
	menu.add_child(corner)
	if on_test:
		var banner := VersionPanel.TestBanner.new("Combat animations test")
		banner.set_anchors_and_offsets_preset(Control.PRESET_TOP_RIGHT, Control.PRESET_MODE_MINSIZE, 18)
		banner.grow_horizontal = Control.GROW_DIRECTION_BEGIN
		menu.add_child(banner)
	setup.call(menu)
	for i: int in 12:
		await process_frame
	root.get_viewport().get_texture().get_image().save_png(out.path_join(file))
	menu.queue_free()
	await process_frame


