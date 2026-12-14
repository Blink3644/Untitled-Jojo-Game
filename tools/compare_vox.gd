extends SceneTree
## Renders a model and its voxel conversion side by side from four sides and scores
## how close they are, so detail loss can be seen and measured.
##
##   godot --path <project> --script res://tools/compare_vox.gd -- <model.glb> --out compare.png [converter options]
##
## Needs a window (not --headless): it renders. Takes the same options as glb_to_vox.gd,
## converts in memory (nothing is saved but the picture) and prints a score per view:
##   colour error  average colour difference where either picture has the model (lower is better)
##   wrong         share of those pixels that are clearly the wrong colour
##   shape         silhouette overlap, 1.0 = identical outline
## Picture rows: original, voxel model, difference (bright = wrong).

const Voxelizer := preload("res://scripts/art/glb_voxelizer.gd")
const Loader := preload("res://scripts/art/vox_loader.gd")
const Args := preload("res://tools/vox_args.gd")

const VIEW_SIZE := Vector2i(320, 640)
const WRONG: float = 0.08
## Front, back, left, right: camera direction seen from the model (which faces -Z).
const VIEWS: Array = [["front", Vector3(0, 0, -1)], ["back", Vector3(0, 0, 1)], ["left", Vector3(-1, 0, 0)], ["right", Vector3(1, 0, 0)]]


func _initialize() -> void:
	_run()


func _run() -> void:
	var parsed: Dictionary = Args.parse(OS.get_cmdline_user_args())
	if parsed["error"] != "" or parsed["input"] == "" or parsed["help"]:
		print("Usage: godot --path <project> --script res://tools/compare_vox.gd -- <model.glb> [--out compare.png] [converter options]")
		quit(2)
		return
	var opts: Dictionary = Voxelizer.with_defaults(parsed["opts"])
	var out_png: String = parsed["out"] if parsed["out"] != "" else "user://compare.png"
	var tris: Dictionary = Voxelizer.load_triangles(parsed["input"], opts)
	if tris.has("error"):
		printerr(tris["error"])
		quit(1)
		return
	var model: Dictionary = Voxelizer.voxelize(tris, opts)
	if model.has("error"):
		printerr(model["error"])
		quit(1)
		return
	Voxelizer.add_fine_head(model, tris, opts)
	var vsize: float = 0.03 * 64.0 / (model["size"] as Vector3i).z
	var vox_mesh: ArrayMesh = Loader.build_mesh(model, vsize)
	var ref_mesh: ArrayMesh = Voxelizer.reference_mesh(tris, opts, vsize)

	var vp := SubViewport.new()
	vp.size = VIEW_SIZE
	vp.transparent_bg = true
	vp.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	root.add_child(vp)
	var cam := Camera3D.new()
	cam.projection = Camera3D.PROJECTION_ORTHOGONAL
	cam.size = 2.1
	vp.add_child(cam)
	var ref := MeshInstance3D.new()
	ref.mesh = ref_mesh
	vp.add_child(ref)
	var vox := MeshInstance3D.new()
	vox.mesh = vox_mesh
	var flat := StandardMaterial3D.new()
	flat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	flat.vertex_color_use_as_albedo = true
	flat.vertex_color_is_srgb = true
	vox.material_override = flat
	vp.add_child(vox)
	if model.has("head"):
		var head := MeshInstance3D.new()
		head.mesh = Loader.build_mesh(model["head"], vsize * 0.5)
		head.position = (model["head"]["offset"] as Vector3) * vsize
		head.material_override = flat
		vox.add_child(head)

	for _f: int in 3:
		await process_frame
	var rows: Array = [[], [], []]
	var totals: Vector3 = Vector3.ZERO
	for view: Array in VIEWS:
		var dir: Vector3 = view[1]
		cam.look_at_from_position(Vector3(0, 1.0, 0) + dir * 5.0, Vector3(0, 1.0, 0), Vector3.UP)
		var shots: Array[Image] = []
		for show_ref: bool in [true, false]:
			ref.visible = show_ref
			vox.visible = not show_ref
			for _f: int in 3:
				await RenderingServer.frame_post_draw
			var img: Image = vp.get_texture().get_image()
			img.convert(Image.FORMAT_RGBA8)
			shots.append(img)
		var result: Array = _diff(shots[0], shots[1])
		var score: Vector3 = result[1]
		totals += score
		print("%-6s colour error %.3f   wrong %4.1f%%   shape %.3f" % [view[0], score.x, score.y * 100.0, score.z])
		rows[0].append(shots[0])
		rows[1].append(shots[1])
		rows[2].append(result[0])
	totals /= VIEWS.size()
	print("ALL    colour error %.3f   wrong %4.1f%%   shape %.3f" % [totals.x, totals.y * 100.0, totals.z])

	var sheet := Image.create(VIEW_SIZE.x * VIEWS.size(), VIEW_SIZE.y * 3, false, Image.FORMAT_RGBA8)
	sheet.fill(Color("#2a2338"))
	for r: int in 3:
		for c: int in VIEWS.size():
			var img: Image = rows[r][c]
			sheet.blend_rect(img, Rect2i(Vector2i.ZERO, VIEW_SIZE), Vector2i(c * VIEW_SIZE.x, r * VIEW_SIZE.y))
	var err: Error = sheet.save_png(out_png)
	print("Saved %s" % ProjectSettings.globalize_path(out_png) if err == OK else "Could not save %s" % out_png)
	quit(0)


## Returns [difference picture, Vector3(colour error, wrong share, silhouette overlap)].
func _diff(a: Image, b: Image) -> Array:
	var out := Image.create(VIEW_SIZE.x, VIEW_SIZE.y, false, Image.FORMAT_RGBA8)
	var union: int = 0
	var inter: int = 0
	var err_sum: float = 0.0
	var wrong: int = 0
	for y: int in VIEW_SIZE.y:
		for x: int in VIEW_SIZE.x:
			var ca: Color = a.get_pixel(x, y)
			var cb: Color = b.get_pixel(x, y)
			var ina: bool = ca.a > 0.5
			var inb: bool = cb.a > 0.5
			if not ina and not inb:
				continue
			union += 1
			var e: float = 0.3
			if ina and inb:
				inter += 1
				e = Voxelizer._oklab(ca).distance_to(Voxelizer._oklab(cb))
			err_sum += e
			if e > WRONG:
				wrong += 1
			var heat: float = clampf(e / 0.25, 0.0, 1.0)
			out.set_pixel(x, y, Color(heat, heat * 0.35, 0.15 + 0.2 * (1.0 - heat)))
	if union == 0:
		return [out, Vector3(0, 0, 1)]
	return [out, Vector3(err_sum / union, float(wrong) / union, float(inter) / union)]
