extends SceneTree
## Converts a .glb / .gltf model into an Inked Voxel .vox character model.
##
##   godot --headless --path <project> --script res://tools/glb_to_vox.gd -- <model.glb> [options]
##
## Options:
##   --id <name>          save as user://characters/<name>.vox, so CharacterModel picks it up
##                        (duelist_a = host, duelist_b = client). Default: the file's own name.
##   --out <path>         save somewhere else instead
##   --height <voxels>    feet-to-crown height, default 128 (64 = chunkier, cheaper). The in-game
##                        height stays about 1.9 m (a <name>.json beside the .vox holds the scale)
##   --palette source     keep the model's own colours, reduced to --colors flat tones (default)
##   --palette gaslight   snap colours to the art-direction palette
##   --colors <n>         flat tones the model's colours are grouped into, default 16
##                        (fewer = flatter and cleaner, more = more detail)
##   --arms-down <deg>    swing T-pose arms down by this much. Default: auto (arms hang
##                        just off the body); 0 keeps the pose as it is
##   --flatten <passes>   melt baked texture shading into flat colour, default 4 (0 = off)
##   --detail <0..2>      how hard small contrasting details (straps, emblems) are kept, default 1
##   --no-fine-head       don't make the separate twice-as-fine head file (<id>_head.vox)
##   --keep-shading       keep lit and shaded versions of a colour apart (default folds them into one)
##   --despeckle <n>      recolour stray patches of n voxels or fewer, default 2 (0 = off)
##   --no-project         colour by averaging instead of by what's visible from outside (old way)
##   --trim               shave edge voxels the surface only grazes (slimmer, but can eat faces)
##   --smooth <passes>    stray-voxel cleanup passes, default 1 (0 = off)
##   --only <parts>       keep only these mesh parts (numbers or names, comma separated),
##                        for files with two characters in them. The parts are listed in a note.
##   --yaw <degrees>      turn the model if it ends up facing the wrong way
##   --hollow             keep only the shell instead of a solid model
##   --prop               an object, not a character (weapon, furniture, scenery): keeps its
##                        real size at the same voxel size as a 128-tall character, skips arm
##                        posing, the fine head and face marks, and saves to user://props/
##   --no-parts           don't split the body into limb parts for animation (<name>_parts/)
##   --metres <m>         props: the real length of the longest side, when the file's units
##                        are off (some files are in centimetres or have no real scale)
##   --verbose            list each flat tone found and the palette colour it became,
##                        and each mesh part (for --only)
##   --allow-glow         let colours use the reserved glowing materials (Hamon gold etc.)
##
## Nothing in the game imports this script; it only runs when you call it.

const Voxelizer := preload("res://scripts/art/glb_voxelizer.gd")
const Writer := preload("res://scripts/art/vox_writer.gd")
const Args := preload("res://tools/vox_args.gd")
const PartsScript := preload("res://scripts/art/voxel_parts.gd")


func _init() -> void:
	var parsed: Dictionary = Args.parse(OS.get_cmdline_user_args())
	if parsed["help"]:
		_usage()
		quit(0)
		return
	if parsed["error"] != "" or parsed["input"] == "":
		if parsed["error"] != "":
			printerr(parsed["error"])
		_usage()
		quit(2)
		return
	var input: String = parsed["input"]
	var out_path: String = parsed["out"]
	var id: String = parsed["id"]
	var opts: Dictionary = parsed["opts"]
	var verbose: bool = parsed["verbose"]
	if out_path == "":
		if id == "":
			id = input.get_file().get_basename().to_snake_case()
		out_path = ("user://props/%s.vox" if bool(parsed["opts"].get("prop", false)) else "user://characters/%s.vox") % id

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
	# Sidecar <name>.json: the voxel size when the model isn't 64 voxels tall (keeps the
	# in-game height), and the original model's credits when the file carries them.
	var vsize: float = snappedf(float(model.get("voxel_size", 0.03 * 64.0 / size.z)), 0.0001)
	var side: String = out_path.get_basename() + ".json"
	var meta: Dictionary = {}
	if not is_equal_approx(vsize, 0.03):
		meta["voxel_size"] = vsize
	var head_path: String = out_path.get_basename() + "_head.vox"
	if model.has("head"):
		var head: Dictionary = model["head"]
		var herr: Error = Writer.write_vox(head_path, head)
		if herr != OK:
			printerr("Failed to write %s (error %d)" % [head_path, herr])
			quit(1)
			return
		var off: Vector3 = (head["offset"] as Vector3) * vsize
		meta["head"] = {"file": head_path.get_file(), "voxel_size": snappedf(vsize * 0.5, 0.00001), "offset": [snappedf(off.x, 0.0001), snappedf(off.y, 0.0001), snappedf(off.z, 0.0001)]}
	elif FileAccess.file_exists(head_path):
		DirAccess.remove_absolute(head_path)
	# Animation parts: <name>_parts/<part>.vox plus each part's pivot in the sidecar.
	var pmeta: Dictionary = PartsScript.write_parts(out_path, model, vsize)
	if pmeta.has("error"):
		printerr(pmeta["error"])
		quit(1)
		return
	if not pmeta.is_empty():
		meta["parts"] = pmeta
	var parts_dir: String = out_path.get_basename() + "_parts"
	var credits: Dictionary = Voxelizer.read_credits(input)
	if not credits.is_empty():
		meta["credits"] = credits
	if meta.is_empty():
		if FileAccess.file_exists(side):
			DirAccess.remove_absolute(side)
	else:
		var f: FileAccess = FileAccess.open(side, FileAccess.WRITE)
		if f != null:
			f.store_string(JSON.stringify(meta, "  ") + "\n")
			f.close()
	print("Saved %s" % ProjectSettings.globalize_path(out_path))
	print("  %d x %d x %d voxels (%d solid, %d on the surface) from %d triangles, %.1f s" % [
		size.x, size.y, size.z, stats["voxels"], stats["surface_voxels"], stats["triangles"],
		(Time.get_ticks_msec() - started) / 1000.0])
	print("  about %.2f m tall in game at %.4f m per voxel" % [size.z * vsize, vsize])
	if model.has("head"):
		var hs: Vector3i = model["head"]["size"]
		print("  fine head: %s (%d x %d x %d voxels at %.4f m)" % [head_path.get_file(), hs.x, hs.y, hs.z, vsize * 0.5])
	if model.has("parts"):
		print("  animation parts: %s in %s/" % [", ".join(PackedStringArray((model["parts"] as Dictionary).keys())), parts_dir.get_file()])
	if not credits.is_empty():
		print("  credits (kept in %s): \"%s\" by %s, %s, %s" % [side.get_file(), credits.get("title", "?"), credits.get("author", "?"), credits.get("license", "?"), credits.get("source", "?")])
	else:
		print("  no credits found in the file: note the author and license yourself")
	if String(opts.get("palette", "source")) == "gaslight":
		var used: Dictionary = stats["colours_used"]
		var names := PackedStringArray()
		for idx: int in used:
			names.append("%s %d" % [preload("res://scripts/art/art_palette.gd").MATERIALS[idx - 1][0], used[idx]])
		print("  colours: %s" % ", ".join(names))
	if verbose:
		for t: Dictionary in stats["tones"]:
			print("  tone %s -> colour %d (%d voxels)" % [t["colour"], t["index"], t["voxels"]])
		for part: String in stats.get("parts", PackedStringArray()):
			print("  part %s" % part)
	for note: String in stats.get("notes", PackedStringArray()):
		print("  note: %s" % note)
	for w: String in stats["warnings"]:
		print("  warning: %s" % w)
	quit(0)


func _usage() -> void:
	print("Usage: godot --headless --path <project> --script res://tools/glb_to_vox.gd -- <model.glb> [--id name] [--out path] [--height 64] [--palette gaslight|source] [--colors 16] [--arms-down deg] [--flatten 4] [--smooth 1] [--yaw degrees] [--hollow] [--allow-glow] [--verbose]")
