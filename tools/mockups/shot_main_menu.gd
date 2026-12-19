extends SceneTree
## Screenshot of the main menu. Env: OUT=png path, PLAY=1 opens the Play screen,
## CHAR=<model id> picks a character, FOCUS=<button node name> focuses it,
## FRAMES=n renders n frames into OUT_%03d.png instead of one shot (for a clip).
## SEQ="40:JoinButton,80:PLAY,200:BACK" during FRAMES: at frame 40 focus JoinButton,
## PLAY presses Play, BACK presses Back. Pass --fixed-fps 60 so the clip runs at real speed.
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
		var seq: Dictionary = {}
		for step: String in OS.get_environment("SEQ").split(",", false):
			seq[int(step.get_slice(":", 0))] = step.get_slice(":", 1)
		for f: int in frames:
			if seq.has(f):
				match str(seq[f]):
					"PLAY": s.get_node("%PlayButton").pressed.emit()
					"BACK": s.get_node("%BackButton").pressed.emit()
					var target: (s.get_node("%" + str(target)) as Control).grab_focus()
			await process_frame
			root.get_viewport().get_texture().get_image().save_png(out % f)
	quit()
