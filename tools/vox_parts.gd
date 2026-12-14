extends SceneTree
## Re-makes a character's animation parts from its .vox, for after you touch a model up
## in MagicaVoxel (the converter makes them, but they go stale once the body changes).
##
##   godot --headless --path <project> --script res://tools/vox_parts.gd -- <model.vox>
##
## Reads <model>.vox and its <model>.json (voxel size, fine head), writes
## <model>_parts/<part>.vox and the "parts" entry of <model>.json. Everything else in
## the .json is kept. The model must stand on z = 0 facing +X, like converter output.

const Voxelizer := preload("res://scripts/art/glb_voxelizer.gd")
const Parts := preload("res://scripts/art/voxel_parts.gd")


func _init() -> void:
	var args: PackedStringArray = OS.get_cmdline_user_args()
	if args.size() != 1 or args[0].begins_with("-"):
		print("Usage: godot --headless --path <project> --script res://tools/vox_parts.gd -- <model.vox>")
		quit(2)
		return
	var path: String = args[0].replace("\\", "/")
	var model: Dictionary = VoxLoader.read_vox(path)
	if model.is_empty():
		printerr("Could not read %s as a .vox model" % path)
		quit(1)
		return
	var side: String = path.get_basename() + ".json"
	var meta: Dictionary = {}
	if FileAccess.file_exists(side):
		var data: Variant = JSON.parse_string(FileAccess.get_file_as_string(side))
		if data is Dictionary:
			meta = data
	var size: Vector3i = model["size"]
	var vsize: float = CharacterModel.model_voxel_size(path, 0.03)
	if not CharacterModel.model_head_info(path).is_empty():
		model["head"] = true  # the fine head is the head part; the body stops at the cut
	model["stats"] = {"notes": PackedStringArray()}
	Voxelizer.add_parts(model)
	var pmeta: Dictionary = Parts.write_parts(path, model, vsize)
	if pmeta.has("error"):
		printerr(pmeta["error"])
		quit(1)
		return
	meta["parts"] = pmeta
	var f: FileAccess = FileAccess.open(side, FileAccess.WRITE)
	if f == null:
		printerr("Could not write %s" % side)
		quit(1)
		return
	f.store_string(JSON.stringify(meta, "  ") + "\n")
	f.close()
	print("Parts for %s (%d x %d x %d): %s" % [path.get_file(), size.x, size.y, size.z, ", ".join(PackedStringArray(pmeta.keys()))])
	for note: String in model["stats"]["notes"]:
		print("  note: %s" % note)
	quit(0)
