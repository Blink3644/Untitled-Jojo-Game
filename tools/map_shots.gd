extends SceneTree
## Renders a map's named camera shots to PNGs plus one labelled contact sheet, so a map
## can be changed and looked at again in one command. The map script lists its shots in
## shots(): {name: {pos, look, fov | ortho, [state], [hide], [fighters]}}. Fighters are
## posed character models from user://characters/ (skipped when the model is missing).
##
##   VK_ICD_FILENAMES=/opt/lavapipe/lvp_icd.json xvfb-run -a -s "-screen 0 1600x900x24" \
##     godot --rendering-method forward_plus --resolution 1600x900 --script res://tools/map_shots.gd \
##     -- --map=res://scripts/map/mansion_hall.gd --out=/tmp/shots [--shots=wide,fight]
##
## On Windows, run the same with the Godot exe (no xvfb, no VK_ICD_FILENAMES).

const SETTLE_FRAMES: int = 45   # volumetric fog and the rigs need a few frames to settle

var _args: Dictionary = {}
var _map: Node3D
var _cam: Camera3D
var _fighters: Array[Node3D] = []
var _base_exposure: float = 0.0


func _initialize() -> void:
	for a: String in OS.get_cmdline_user_args():
		if a.begins_with("--") and a.contains("="):
			var kv := a.substr(2).split("=", true, 1)
			_args[kv[0]] = kv[1]
	var map_path: String = _args.get("map", "res://scripts/map/mansion_hall.gd")
	var res: Resource = load(map_path)
	if res is PackedScene:
		_map = (res as PackedScene).instantiate()
	else:
		_map = (res as GDScript).new()
	root.add_child(_map)
	_cam = Camera3D.new()
	_cam.near = 0.05
	_cam.far = 200.0
	root.add_child(_cam)
	_cam.current = true
	_run.call_deferred()


func _run() -> void:
	var out: String = _args.get("out", "user://map_shots")
	DirAccess.make_dir_recursive_absolute(out)
	var all: Dictionary = _map.call("shots")
	var wanted: PackedStringArray = PackedStringArray(all.keys())
	if _args.has("shots"):
		wanted = String(_args["shots"]).split(",")
	var images: Array[Image] = []
	var names: PackedStringArray = []
	for name: String in wanted:
		if not all.has(name):
			push_error("no shot named %s" % name)
			continue
		var s: Dictionary = all[name]
		_setup_shot(s)
		for i: int in SETTLE_FRAMES:
			await process_frame
		await RenderingServer.frame_post_draw
		var img := root.get_viewport().get_texture().get_image()
		var path := out.path_join("%s.png" % name)
		img.save_png(path)
		print("saved ", path)
		images.append(img)
		names.append(name)
		_reset_shot(s)
	if images.size() > 1:
		_contact_sheet(images, names, out.path_join("contact_sheet.png"))
	quit()


func _setup_shot(s: Dictionary) -> void:
	if _map.has_method("preview_state"):
		_map.call("preview_state", s.get("state", "intact"))
	for n: String in s.get("hide", []):
		var node := _map.get_node_or_null(n)
		if node:
			(node as Node3D).visible = false
	var env := _find_env()
	if env:
		env.volumetric_fog_enabled = not s.get("no_fog", false)
		if _base_exposure == 0.0:
			_base_exposure = env.tonemap_exposure
		env.tonemap_exposure = s.get("exposure", _base_exposure)
	if s.has("ortho"):
		_cam.projection = Camera3D.PROJECTION_ORTHOGONAL
		_cam.size = s["ortho"]
	else:
		_cam.projection = Camera3D.PROJECTION_PERSPECTIVE
		_cam.fov = s.get("fov", 60.0)
	var pos: Vector3 = s["pos"]
	var look: Vector3 = s["look"]
	var up := Vector3.UP if absf((look - pos).normalized().y) < 0.99 else Vector3.FORWARD
	_cam.look_at_from_position(pos, look, up)
	for f: Array in s.get("fighters", []):
		_add_fighter(f[0], f[1], f[2])


func _find_env() -> Environment:
	for n: Node in _map.find_children("*", "WorldEnvironment", true, false):
		return (n as WorldEnvironment).environment
	return null


func _reset_shot(s: Dictionary) -> void:
	for n: String in s.get("hide", []):
		var node := _map.get_node_or_null(n)
		if node:
			(node as Node3D).visible = true
	for f: Node3D in _fighters:
		f.queue_free()
	_fighters.clear()


func _add_fighter(model_id: String, at: Vector3, face: Vector3) -> void:
	if not FileAccess.file_exists("user://characters/%s.vox" % model_id):
		print("skipping fighter %s: no user://characters/%s.vox" % [model_id, model_id])
		return
	var pivot := Node3D.new()
	root.add_child(pivot)
	pivot.global_position = at
	var dir := face - at
	pivot.rotation.y = atan2(-dir.x, -dir.z)  # models face -Z
	var model := CharacterModel.new()
	model.model_id = model_id
	pivot.add_child(model)
	var anim := RigAnimator.new()
	model.add_child(anim)
	if anim.has_method("set_guard"):
		anim.call_deferred("set_guard", true)
	_fighters.append(pivot)


func _contact_sheet(images: Array[Image], names: PackedStringArray, path: String) -> void:
	var cols: int = 2
	var rows: int = int(ceil(images.size() / float(cols)))
	var w: int = 800
	var h: int = int(w * images[0].get_height() / float(images[0].get_width()))
	var sheet := Image.create(w * cols, h * rows, false, Image.FORMAT_RGB8)
	sheet.fill(Color(0.05, 0.05, 0.05))
	for i: int in images.size():
		var img := images[i].duplicate() as Image
		img.convert(Image.FORMAT_RGB8)
		img.resize(w, h, Image.INTERPOLATE_LANCZOS)
		sheet.blit_rect(img, Rect2i(0, 0, w, h), Vector2i((i % cols) * w, (i / cols) * h))
	sheet.save_png(path)
	print("saved ", path, " (", ", ".join(names), ")")
