extends SceneTree
## Screenshot of the main menu. Env: OUT=png path, PLAY=1 opens the Play screen,
## CHAR=<model id> picks a character, FOCUS=<button node name> focuses it,
## FRAMES=n renders n frames into OUT_%03d.png instead of one shot (for a clip).
## Run under xvfb-run with --resolution WxH for other window sizes.
func _initialize() -> void:
	var s: Node = load("res://scenes/main_menu.tscn").instantiate()
	root.add_child(s)
	await process_frame
	var pick: OptionButton = s.get_node("%CharacterPick")
	var want: String = OS.get_environment("CHAR")
	for i: int in pick.item_count:
		if str(pick.get_item_metadata(i)) == want:
			pick.select(i)
			pick.item_selected.emit(i)
	if OS.get_environment("PLAY") == "1":
		s.get_node("%PlayButton").pressed.emit()
	var focus: String = OS.get_environment("FOCUS")
	if not focus.is_empty():
		(s.get_node("%" + focus) as Control).grab_focus()
	var frames: int = int(OS.get_environment("FRAMES"))
	var out: String = OS.get_environment("OUT")
	for i in 20:
		await process_frame
	if frames <= 0:
		root.get_viewport().get_texture().get_image().save_png(out)
	else:
		for f: int in frames:
			await process_frame
			root.get_viewport().get_texture().get_image().save_png(out % f)
	quit()
