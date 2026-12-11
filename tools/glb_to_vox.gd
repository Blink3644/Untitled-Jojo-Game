extends SceneTree
## Converts a .glb / .gltf model into an Inked Voxel .vox character model.
##
##   godot --headless --path <project> --script res://tools/glb_to_vox.gd -- <model.glb> [options]
##
## Options:
##   --id <name>          save as user://characters/<name>.vox, so CharacterModel picks it up
##                        (duelist_a = host, duelist_b = client). Default: the file's own name.
##   --out <path>         save somewhere else instead
##   --height <voxels>    feet-to-crown height, default 64. More = finer detail; the in-game
##                        height stays about 1.9 m (a <name>.json beside the .vox holds the scale)
##   --palette gaslight   snap colours to the art-direction palette (default)
##   --palette source     keep the model's own colours, reduced to --colors flat tones
##   --colors <n>         flat tones the model's colours are grouped into, default 16
##                        (fewer = flatter and cleaner, more = more detail)
##   --arms-down <deg>    swing T-pose arms down by this much. Default: auto (arms hang
##                        just off the body); 0 keeps the pose as it is
##   --flatten <passes>   melt baked texture shading into flat colour, default 4 (0 = off)
##   --smooth <passes>    stray-voxel cleanup passes, default 1 (0 = off)
##   --yaw <degrees>      turn the model if it ends up facing the wrong way
##   --hollow             keep only the shell instead of a solid model
##   --verbose            list each flat tone found and the palette colour it became
##   --allow-glow         let colours use the reserved glowing materials (Hamon gold etc.)
##
## Nothing in the game imports this script; it only runs when you call it.

const Voxelizer := preload("res://scripts/art/glb_voxelizer.gd")
const Writer := preload("res://scripts/art/vox_writer.gd")


func _init() -> void:
	var args: PackedStringArray = OS.get_cmdline_user_args()
	var input: String = ""
	var out_path: String = ""
	var id: String = ""
	var opts: Dictionary = {}
	var verbose: bool = false
	var i: int = 0
	while i < args.size():
		var a: String = args[i]
		var has_value: bool = i + 1 < args.size()
		match a:
			"--id":
				if has_value: id = args[i + 1]; i += 1
			"--out":
				if has_value: out_path = args[i + 1]; i += 1
			"--height":
				if has_value: opts["height"] = int(args[i + 1]); i += 1
			"--palette":
				if has_value: opts["palette"] = args[i + 1]; i += 1
			"--colors", "--colours":
				if has_value: opts["colors"] = int(args[i + 1]); i += 1
			"--arms-down":
				if has_value: opts["arms_down"] = float(args[i + 1]); i += 1
			"--flatten":
				if has_value: opts["flatten"] = int(args[i + 1]); i += 1
			"--smooth":
				if has_value: opts["smooth"] = int(args[i + 1]); i += 1
			"--yaw":
				if has_value: opts["yaw"] = float(args[i + 1]); i += 1
			"--verbose":
				verbose = true
			"--hollow":
				opts["fill"] = false
			"--allow-glow":
				opts["allow_glow"] = true
			"-h", "--help":
				_usage()
				quit(0)
				return
			_:
				if a.begins_with("--"):
					printerr("Unknown option %s" % a)
					_usage()
					quit(2)
					return
				input = a
		i += 1
	if input == "":
		_usage()
		quit(2)
		return
	input = input.replace("\\", "/")
	if out_path == "":
		if id == "":
			id = input.get_file().get_basename().to_snake_case()
		out_path = "user://characters/%s.vox" % id
	else:
		out_path = out_path.replace("\\", "/")

	print("Converting %s ..." % input)
	var started: int = Time.get_ticks_msec()
	var model: Dictionary = Voxelizer.convert_file(input, opts)
	if model.has("error"):
		printerr("Failed: %s" % model["error"])
		quit(1)
		return
	var err: Error = Writer.write_vox(out_path, model)
	if err != OK:
		printerr("Failed to write %s (error %d)" % [out_path, err])
		quit(1)
		return
	var stats: Dictionary = model["stats"]
	var size: Vector3i = model["size"]
	# Keep the in-game height the same whatever the voxel count: 64 voxels at 0.03 m.
	var vsize: float = snappedf(0.03 * 64.0 / size.z, 0.0001)
	var side: String = out_path.get_basename() + ".json"
	if size.z == 64:
		if FileAccess.file_exists(side):
			DirAccess.remove_absolute(side)
	else:
		var f: FileAccess = FileAccess.open(side, FileAccess.WRITE)
		if f != null:
			f.store_string(JSON.stringify({"voxel_size": vsize}) + "\n")
			f.close()
	print("Saved %s" % ProjectSettings.globalize_path(out_path))
	print("  %d x %d x %d voxels (%d solid, %d on the surface) from %d triangles, %.1f s" % [
		size.x, size.y, size.z, stats["voxels"], stats["surface_voxels"], stats["triangles"],
		(Time.get_ticks_msec() - started) / 1000.0])
	print("  about %.2f m tall in game at %.4f m per voxel%s" % [size.z * vsize, vsize, "" if size.z == 64 else " (saved in %s)" % side.get_file()])
	if String(opts.get("palette", "gaslight")) == "gaslight":
		var used: Dictionary = stats["colours_used"]
		var names := PackedStringArray()
		for idx: int in used:
			names.append("%s %d" % [preload("res://scripts/art/art_palette.gd").MATERIALS[idx - 1][0], used[idx]])
		print("  colours: %s" % ", ".join(names))
	if verbose:
		for t: Dictionary in stats["tones"]:
			print("  tone %s -> colour %d (%d voxels)" % [t["colour"], t["index"], t["voxels"]])
	for note: String in stats.get("notes", PackedStringArray()):
		print("  note: %s" % note)
	for w: String in stats["warnings"]:
		print("  warning: %s" % w)
	quit(0)


func _usage() -> void:
	print("Usage: godot --headless --path <project> --script res://tools/glb_to_vox.gd -- <model.glb> [--id name] [--out path] [--height 64] [--palette gaslight|source] [--colors 16] [--arms-down deg] [--flatten 4] [--smooth 1] [--yaw degrees] [--hollow] [--allow-glow] [--verbose]")
