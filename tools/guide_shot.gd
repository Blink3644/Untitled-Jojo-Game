extends SceneTree
## Renders the Guide over a background picture for mockups and reviews.
## xvfb-run godot --rendering-method gl_compatibility --resolution 1280x720 -s tools/guide_shot.gd -- \
##   --bg=PATH --out=PATH [--tab=controls|mechanics] [--device=keyboard|pad] [--entry=id] [--tip=N]

func _init() -> void:
	var args: Dictionary = {}
	for a: String in OS.get_cmdline_user_args():
		var kv: PackedStringArray = a.trim_prefix("--").split("=", true, 1)
		args[kv[0]] = kv[1] if kv.size() > 1 else "1"
	root.size = Vector2i(1280, 720)
	if args.has("bg"):
		var tr := TextureRect.new()
		tr.texture = ImageTexture.create_from_image(Image.load_from_file(str(args.bg)))
		tr.set_anchors_preset(Control.PRESET_FULL_RECT)
		tr.stretch_mode = TextureRect.STRETCH_SCALE
		root.add_child(tr)
	var overlay := GuidePanel.Overlay.new()
	root.add_child(overlay)
	var card: GuidePanel = overlay.card
	card.set_device(InputGlyph.Device.PAD if str(args.get("device", "keyboard")) == "pad" else InputGlyph.Device.KEYBOARD)
	if str(args.get("tab", "controls")) == "mechanics":
		card.show_tab(GuidePanel.Tab.MECHANICS)
		var want: String = str(args.get("entry", ""))
		for i: int in card._entries.size():
			if String(card._entries[i].id) == want:
				card.select_entry(i)
	else:
		card.show_tab(GuidePanel.Tab.CONTROLS)
	await process_frame
	await process_frame
	if args.has("tip"):
		# Fake a hover on control row N: its highlight plus the tip box beside it.
		var rows: Array[Node] = card.find_children("*", "HBoxContainer", true, false).filter(func(n: Node) -> bool: return n is GuidePanel.TipRow)
		var row: GuidePanel.TipRow = rows[int(args.tip)]
		row._hot = true
		row.queue_redraw()
		var tip: Control = GuidePanel.tip_panel(row.tip)
		overlay.add_child(tip)
		await process_frame
		tip.position = row.global_position + Vector2(60, row.size.y + 6)
	for i: int in 4:
		await process_frame
	await RenderingServer.frame_post_draw
	root.get_texture().get_image().save_png(str(args.get("out", "user://guide.png")))
	quit()
