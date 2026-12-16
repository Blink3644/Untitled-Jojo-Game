extends SceneTree
## Cleans colour speckle out of a converted character .vox: recolours small dark surface
## patches (painted ink lines, texture shading blotches) and tiny specks to the colour
## around them.
## The face is left alone (rows above the converter's head line), so eyes stay.
## Run tools/vox_parts.gd afterwards to re-make the animation parts.
##
##   godot --headless --path <project> --script res://tools/vox_clean.gd -- <model.vox> [max_patch=24] [passes=2]

const Voxelizer := preload("res://scripts/art/glb_voxelizer.gd")


func _init() -> void:
	var args: PackedStringArray = OS.get_cmdline_user_args()
	if args.is_empty():
		print("Usage: godot --headless --path <project> --script res://tools/vox_clean.gd -- <model.vox> [max_patch] [passes]")
		quit(2)
		return
	var path: String = args[0].replace("\\", "/")
	var max_patch: int = int(args[1]) if args.size() > 1 else 24
	var passes: int = int(args[2]) if args.size() > 2 else 2
	var model: Dictionary = VoxLoader.read_vox(path)
	if model.is_empty():
		printerr("Could not read %s" % path)
		quit(1)
		return
	var size: Vector3i = model["size"]
	var src: PackedByteArray = model["voxels"]
	var grid := PackedByteArray()
	grid.resize(size.x * size.y * size.z)
	for i: int in src.size() / 4:
		grid[src[i * 4] + size.x * (src[i * 4 + 1] + size.y * src[i * 4 + 2])] = src[i * 4 + 3]
	var surface := PackedInt32Array()
	for cell: int in grid.size():
		if grid[cell] != 0 and _on_surface(grid, size, cell):
			surface.append(cell)
	var before: PackedByteArray = grid.duplicate()
	var luma := PackedFloat32Array()
	for c: Color in (model["palette"] as PackedColorArray):
		luma.append(c.get_luminance())
	var head_z: int = int(size.z * Voxelizer.HEAD_START)
	for _p: int in passes:
		_clean_pass(grid, surface, size, max_patch, luma, head_z)
	var changed: int = 0
	var out := PackedByteArray()
	for i: int in src.size() / 4:
		var cell: int = src[i * 4] + size.x * (src[i * 4 + 1] + size.y * src[i * 4 + 2])
		if grid[cell] != before[cell]:
			changed += 1
		out.append_array([src[i * 4], src[i * 4 + 1], src[i * 4 + 2], grid[cell]])
	model["voxels"] = out
	var err: Error = VoxWriter.write_vox(path, model)
	print("vox_clean: %s recoloured %d of %d surface voxels (err %d)" % [path.get_file(), changed, surface.size(), err])
	quit(0 if err == OK else 1)


## One pass over the surface patches (same-colour, 26-connected). A patch takes the colour
## that borders it most when it is near-black ink, darker than that colour and at most
## max_patch voxels (painted ink lines, shadow blotches), or when it is tiny (SPECK
## voxels). Other patches bigger than a speck are kept: trims, buttons, real details.
const SPECK: int = 4
## Colours darker than this count as painted ink or deep shadow (near black).
const INK_LUMA: float = 0.1

static func _clean_pass(grid: PackedByteArray, surface: PackedInt32Array, size: Vector3i, max_patch: int, luma: PackedFloat32Array, head_z: int) -> void:
	var sx: int = size.x
	var sxy: int = size.x * size.y
	var seen: Dictionary = {}
	for start: int in surface:
		if seen.has(start) or grid[start] == 0 or start / sxy >= head_z:
			continue
		var colour: int = grid[start]
		var patch: Array[int] = [start]
		seen[start] = true
		var touching: Dictionary = {}
		var i: int = 0
		while i < patch.size() and patch.size() <= max_patch:
			var cell: int = patch[i]
			i += 1
			var x: int = cell % sx
			var y: int = (cell / sx) % size.y
			var z: int = cell / sxy
			for dz: int in range(maxi(z - 1, 0), mini(z + 2, size.z)):
				for dy: int in range(maxi(y - 1, 0), mini(y + 2, size.y)):
					for dx: int in range(maxi(x - 1, 0), mini(x + 2, sx)):
						var nb: int = dx + sx * dy + sxy * dz
						var c: int = grid[nb]
						if c == 0 or nb == cell:
							continue
						if c == colour:
							if not seen.has(nb):
								seen[nb] = true
								patch.append(nb)
						else:
							touching[c] = int(touching.get(c, 0)) + 1
		if patch.size() > max_patch or touching.is_empty():
			continue
		var top: int = 0
		var top_n: int = 0
		for c: int in touching:
			if int(touching[c]) > top_n:
				top = c
				top_n = touching[c]
		var ink: bool = luma[colour - 1] < INK_LUMA and luma[colour - 1] < luma[top - 1]
		if not ink and patch.size() > SPECK:
			continue
		for cell: int in patch:
			grid[cell] = top


static func _on_surface(grid: PackedByteArray, size: Vector3i, cell: int) -> bool:
	var x: int = cell % size.x
	var y: int = (cell / size.x) % size.y
	var z: int = cell / (size.x * size.y)
	for d: Vector3i in [Vector3i(1, 0, 0), Vector3i(-1, 0, 0), Vector3i(0, 1, 0), Vector3i(0, -1, 0), Vector3i(0, 0, 1), Vector3i(0, 0, -1)]:
		var q: Vector3i = Vector3i(x, y, z) + d
		if q.x < 0 or q.y < 0 or q.z < 0 or q.x >= size.x or q.y >= size.y or q.z >= size.z:
			return true
		if grid[q.x + size.x * (q.y + size.y * q.z)] == 0:
			return true
	return false
