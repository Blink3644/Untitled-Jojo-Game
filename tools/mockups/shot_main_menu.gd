extends SceneTree
func _initialize() -> void:
	var s: Node = load("res://scenes/main_menu.tscn").instantiate()
	root.add_child(s)
	for i in 20:
		await process_frame
	root.get_viewport().get_texture().get_image().save_png(OS.get_environment("OUT"))
	quit()
