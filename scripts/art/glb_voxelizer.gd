class_name GlbVoxelizer
extends RefCounted
## Turns a glTF model (.glb or .gltf) into a voxel model in the Inked Voxel style.
##
## Steps: load the file at runtime (no import step), pose skinned meshes in their rest
## pose (lowering T-pose arms), scale the model so it is `height` voxels tall, sample
## colour from textures, vertex colours and material colours across every triangle,
## group the colours into a few flat tones (so baked texture shading doesn't speckle),
## snap those to the palette, give each voxel the tone most of its samples voted for,
## clean up stray single voxels, then fill the inside so the model is solid.
##
## The result is the dictionary VoxLoader.read_vox returns, ready for VoxWriter and
## CharacterModel. glTF models face +Z; the voxel model faces +X in MagicaVoxel, which
## the game shows facing -Z (forward), standing on z = 0.

const ArtPaletteScript := preload("res://scripts/art/art_palette.gd")
const VoxWriterScript := preload("res://scripts/art/vox_writer.gd")
const VoxelPartsScript := preload("res://scripts/art/voxel_parts.gd")

const DEFAULTS: Dictionary = {
	"height": 128,  ## voxels from feet to crown. 128 keeps detail (Elijah's pick); 64 matches the original art direction
	"palette": "source",  ## "source" = the model's own colours as flat tones, "gaslight" = snap to the art-direction palette
	"colors": 16,  ## how many flat tones the model's colours are grouped into first
	"arms_down": -1.0,  ## degrees to swing T-pose arms down; -1 = auto (arms hang 12 deg out), 0 = keep pose
	"flatten": 4,  ## passes that melt baked texture shading into flat colour (0 = off)
	"smooth": 1,  ## cleanup passes that recolour stray voxels close in colour to their neighbours
	"yaw": 0.0,  ## extra turn in degrees, for models that don't face +Z
	"fill": true,  ## fill the inside (solid model) or keep only the shell
	"allow_glow": false,  ## let colours snap to the reserved glowing materials
	"alpha_cutoff": 0.5,  ## texture alpha below this is treated as a hole
	"project": true,  ## colour voxels by what is visible from outside (rays), not by averaging
	"trim": false,  ## drop edge voxels the surface only grazes (thinner limbs, but can eat faces)
	"detail": 1.0,  ## how hard small, contrasting details (straps, emblems) are kept; 0 = off
	"shades": true,  ## fold lit and shaded versions of one colour into one flat colour (the game's toon shader does the shading)
	"despeckle": 2,  ## recolour patches of this many voxels or fewer that match nothing around them (0 = off)
	"fine_head": true,  ## also make the head at twice the detail, as a separate file (see split_head)
	"parts": true,  ## also split the body into rigid limb parts for animation (VoxelParts)
	"prop": false,  ## an object, not a character: real-world size, no arm lowering, no head or face steps
	"metres": 0.0,  ## props only: size of the longest side in metres (0 = trust the file's own units)
}

## Voxel size in metres for props, the same as a 128-tall character (0.03 m x 64 / 128),
## so props and characters converted at the default height match in game.
const PROP_VOXEL_SIZE: float = 0.015

## Where the fine head starts, as a share of the model's height (just under the chin
## on a typical figure; long hair below it stays in the body).
const HEAD_CUT: float = 0.86

## Loose pieces smaller than this many voxels are dropped as specks.
const SPECK_MAX: int = 8

## Samples per voxel along a triangle edge. 2 means one sample every half voxel.
const SAMPLES_PER_VOXEL: float = 2.0
## How much lightness counts next to hue when comparing colours (see _oklab).
const LIGHTNESS_WEIGHT: float = 0.5


## Returns {"size", "voxels", "palette"} plus "stats", or {"error": message}.
## With "fine_head" on it also returns "head": see split_head.
static func convert_file(path: String, options: Dictionary = {}) -> Dictionary:
	var opts: Dictionary = with_defaults(options)
	var tris: Dictionary = load_triangles(path, opts)
	if tris.has("error"):
		return tris
	var result: Dictionary = voxelize(tris, opts)
	if result.has("error"):
		return result
	result["stats"]["notes"] = tris["notes"]
	result["stats"]["parts"] = tris.get("parts", PackedStringArray())
	result["stats"]["specks"] = _drop_specks(result, SPECK_MAX)
	add_fine_head(result, tris, opts)
	if result.has("head"):
		result["stats"]["specks"] += _drop_specks(result["head"], SPECK_MAX)
	if bool(opts["parts"]) and not bool(opts["prop"]):
		add_parts(result)
	return result


## Splits the body into rigid parts for animation (VoxelParts) and stores them in
## model["parts"]: {name: {"voxels", "pivot"}}, pivot in body voxels and game axes,
## from the model's mesh origin (multiply by the voxel size). With a fine head, "head"
## has no voxels of its own: model["head"] is it, and only its pivot is stored.
static func add_parts(model: Dictionary) -> void:
	var size: Vector3i = model["size"]
	var cut: int = int(size.z * HEAD_CUT) if model.has("head") else -1
	var split: Dictionary = VoxelPartsScript.split(model, cut)
	var parts: Dictionary = {}
	var centre := Vector3(size.x * 0.5, size.y * 0.5, 0.0)
	for name: String in VoxelPartsScript.PART_NAMES:
		var pivots: Dictionary = split["pivots"]
		if not pivots.has(name):
			continue
		var p: Vector3 = (pivots[name] as Vector3) - centre
		var entry: Dictionary = {"pivot": Vector3(-p.y, p.z, -p.x)}
		if not (name == "head" and model.has("head")):
			entry["voxels"] = split["parts"][name]
		parts[name] = entry
	model["parts"] = parts
	var notes: PackedStringArray = model["stats"].get("notes", PackedStringArray())
	for n: String in split["notes"]:
		notes.append("parts: " + n)
	model["stats"]["notes"] = notes


## Voxelizes again at twice the height and moves the head into model["head"] (split_head),
## when "fine_head" is on and the doubled height still fits a .vox file.
static func add_fine_head(model: Dictionary, tris: Dictionary, opts: Dictionary) -> void:
	if not bool(opts.get("fine_head", true)) or int(opts["height"]) * 2 > VoxWriterScript.MAX_SIDE:
		return
	var fine_opts: Dictionary = opts.duplicate()
	fine_opts["height"] = int(opts["height"]) * 2
	fine_opts["_tones"] = model["_tones"]
	fine_opts["_draw_as"] = model["_draw_as"]
	var fine: Dictionary = voxelize(tris, fine_opts)
	if not fine.has("error"):
		split_head(model, fine)


## Faces need more voxels than one grid gives a whole figure (a 128-tall head is about
## 12 voxels wide). The same model voxelized at twice the height lines up exactly with
## the normal one (same origin, half the voxel size), so the head can come from it:
## the body loses everything from HEAD_CUT up, and model["head"] gets the fine voxels
## from there up as its own model, plus "offset": where its mesh origin sits relative to
## the body's, in body voxels and game axes (multiply by the body's voxel size).
static func split_head(model: Dictionary, fine: Dictionary) -> void:
	var size: Vector3i = model["size"]
	var fsize: Vector3i = fine["size"]
	var cut: int = int(size.z * HEAD_CUT)
	var head := PackedByteArray()
	var fv: PackedByteArray = fine["voxels"]
	for i: int in fv.size() / 4:
		if fv[i * 4 + 2] >= cut * 2:
			head.append_array([fv[i * 4], fv[i * 4 + 1], fv[i * 4 + 2] - cut * 2, fv[i * 4 + 3]])
	if head.is_empty():
		return
	# The cut can catch the tips of a collar or shoulders, which then float loose in the
	# head file (and would turn with the head when it is animated). They go back to the
	# body: the body keeps its own voxels under them.
	var keep_in_body: Dictionary = {}
	var pieces: Array = _pieces(head)
	for p: int in range(1, pieces.size()):
		var piece: PackedInt32Array = pieces[p]
		for v: int in piece:
			keep_in_body[Vector3i(head[v * 4] / 2, head[v * 4 + 1] / 2, cut + head[v * 4 + 2] / 2)] = true
	if pieces.size() > 1:
		var main := PackedByteArray()
		var piece0: PackedInt32Array = pieces[0]
		for v: int in piece0:
			main.append_array([head[v * 4], head[v * 4 + 1], head[v * 4 + 2], head[v * 4 + 3]])
		head = main
	var body := PackedByteArray()
	var voxels: PackedByteArray = model["voxels"]
	for i: int in voxels.size() / 4:
		var q := Vector3i(voxels[i * 4], voxels[i * 4 + 1], voxels[i * 4 + 2])
		if q.z < cut or keep_in_body.has(q):
			body.append_array([q.x, q.y, q.z, voxels[i * 4 + 3]])
	model["voxels"] = body
	var hsize := Vector3i(fsize.x, fsize.y, fsize.z - cut * 2)
	# Mesh origins are the footprint centre at the model's floor (VoxLoader). A fine voxel
	# q is body voxel q / 2, lifted by the cut.
	var mv_offset := Vector3(hsize.x * 0.25 - size.x * 0.5, hsize.y * 0.25 - size.y * 0.5, cut)
	model["head"] = {
		"size": hsize, "voxels": head, "palette": fine["palette"],
		"offset": Vector3(-mv_offset.y, mv_offset.z, -mv_offset.x),
	}


## Splits a voxel list (x, y, z, colour bytes) into pieces that touch, even only at a
## corner. Returns arrays of voxel numbers, biggest piece first.
static func _pieces(voxels: PackedByteArray) -> Array:
	var at: Dictionary = {}
	var n: int = voxels.size() / 4
	for v: int in n:
		at[Vector3i(voxels[v * 4], voxels[v * 4 + 1], voxels[v * 4 + 2])] = v
	var seen := PackedByteArray()
	seen.resize(n)
	var pieces: Array = []
	for start: int in n:
		if seen[start] != 0:
			continue
		seen[start] = 1
		var piece := PackedInt32Array([start])
		var head: int = 0
		while head < piece.size():
			var v: int = piece[head]
			head += 1
			var q := Vector3i(voxels[v * 4], voxels[v * 4 + 1], voxels[v * 4 + 2])
			for dz: int in range(-1, 2):
				for dy: int in range(-1, 2):
					for dx: int in range(-1, 2):
						var o: int = int(at.get(q + Vector3i(dx, dy, dz), -1))
						if o >= 0 and seen[o] == 0:
							seen[o] = 1
							piece.append(o)
		pieces.append(piece)
	pieces.sort_custom(func(a: PackedInt32Array, b: PackedInt32Array) -> bool: return a.size() > b.size())
	return pieces


## Drops loose specks: pieces of fewer than `max_size` voxels that touch nothing else.
## Real loose parts (earrings, a floating emblem) are bigger than that and stay.
static func _drop_specks(model: Dictionary, max_size: int) -> int:
	var voxels: PackedByteArray = model["voxels"]
	var pieces: Array = _pieces(voxels)
	var dropped: int = 0
	var out := PackedByteArray()
	for p: int in pieces.size():
		var piece: PackedInt32Array = pieces[p]
		if p > 0 and piece.size() < max_size:
			dropped += piece.size()
			continue
		for v: int in piece:
			out.append_array([voxels[v * 4], voxels[v * 4 + 1], voxels[v * 4 + 2], voxels[v * 4 + 3]])
	if dropped > 0:
		model["voxels"] = out
	return dropped


static func with_defaults(options: Dictionary) -> Dictionary:
	var opts: Dictionary = DEFAULTS.duplicate()
	opts.merge(options, true)
	if bool(opts["prop"]):
		# Character-only steps: posing arms, the fine head, face marks, dropping loose
		# pieces from the floor (on a prop they are part of it).
		opts["arms_down"] = 0.0
		opts["fine_head"] = false
		opts["parts"] = false
	opts["_head_start"] = 2.0 if bool(opts["prop"]) else HEAD_START
	return opts


## Loads a glTF file and returns collect_triangles' arrays, or {"error": message}.
static func load_triangles(path: String, opts: Dictionary) -> Dictionary:
	if not FileAccess.file_exists(path):
		return {"error": "file not found: %s" % path}
	var doc := GLTFDocument.new()
	var state := GLTFState.new()
	var err: Error = doc.append_from_file(path, state)
	if err != OK:
		return {"error": "could not read %s as glTF (error %d)" % [path, err]}
	var root: Node = doc.generate_scene(state)
	if root == null:
		return {"error": "%s has no scene" % path}
	var tris: Dictionary = collect_triangles(root, opts)
	root.free()
	if (tris["pos"] as PackedVector3Array).is_empty():
		return {"error": "%s has no triangles" % path}
	if not bool(opts["prop"]):
		_drop_floor_props(tris)
	_lower_static_arms(tris, opts)
	# Still much wider than tall with several parts: probably two characters side by
	# side (a user and their Stand). Say how to pick one.
	var parts: PackedStringArray = tris["parts"]
	if parts.size() > 1 and String(opts.get("only", "")) == "" and not bool(opts["prop"]):
		var lo := Vector3(INF, INF, INF)
		var hi := -lo
		for p: Vector3 in tris["pos"]:
			lo = lo.min(p)
			hi = hi.max(p)
		if maxf(hi.x - lo.x, hi.z - lo.z) > (hi.y - lo.y) * 1.1:
			var notes: PackedStringArray = tris["notes"]
			notes.append("this looks like more than one character side by side. Mesh parts: %s. Pick with --only <numbers or names>" % ", ".join(parts))
			tris["notes"] = notes
	return tris


## Credits stored in the file by its exporter (Sketchfab puts title, author, license
## and source link in the glTF "asset.extras"). Empty if there are none.
static func read_credits(path: String) -> Dictionary:
	var text: String = ""
	if path.get_extension().to_lower() == "glb":
		var f: FileAccess = FileAccess.open(path, FileAccess.READ)
		if f == null or f.get_length() < 20:
			return {}
		f.seek(12)
		var json_len: int = f.get_32()
		if f.get_buffer(4).get_string_from_ascii() != "JSON":
			return {}
		text = f.get_buffer(json_len).get_string_from_utf8()
	else:
		text = FileAccess.get_file_as_string(path)
	var data: Variant = JSON.parse_string(text)
	if not data is Dictionary:
		return {}
	var asset: Variant = (data as Dictionary).get("asset", {})
	var extras: Variant = (asset as Dictionary).get("extras", {}) if asset is Dictionary else {}
	var out: Dictionary = {}
	if extras is Dictionary:
		for key: String in ["title", "author", "license", "source"]:
			if (extras as Dictionary).has(key):
				out[key] = str(extras[key])
	return out


## T-pose arms on a model with no skeleton (common in ripped models): find the arms
## from the shape and swing them down around the shoulders. The torso's half width is
## measured at chest height, below the arms; anything further out and above the chest
## is arm. Vertices near the shoulder turn partly, so the mesh bends instead of tearing.
static func _lower_static_arms(tris: Dictionary, opts: Dictionary) -> void:
	var arms: float = float(opts.get("arms_down", -1.0))
	var notes: PackedStringArray = tris["notes"]
	if arms == 0.0:
		return
	for note: String in notes:
		if note.begins_with("lowered the"):
			return  # the skeleton already did it
	var pos: PackedVector3Array = tris["pos"]
	var lateral: Vector3 = Basis(Vector3.UP, deg_to_rad(float(opts.get("yaw", 0.0)))) * Vector3.RIGHT
	var lo_y: float = INF
	var hi_y: float = -INF
	var lo_x: float = INF
	var hi_x: float = -INF
	for p: Vector3 in pos:
		lo_y = minf(lo_y, p.y)
		hi_y = maxf(hi_y, p.y)
		lo_x = minf(lo_x, p.dot(lateral))
		hi_x = maxf(hi_x, p.dot(lateral))
	var h: float = hi_y - lo_y
	if h <= 0.0 or hi_x - lo_x < 0.75 * h:
		return  # not wide enough to be a T-pose
	var mid: float = (lo_x + hi_x) * 0.5
	var chest := PackedFloat32Array()
	for p: Vector3 in pos:
		var t: float = (p.y - lo_y) / h
		if t > 0.55 and t < 0.68:
			chest.append(absf(p.dot(lateral) - mid))
	if chest.size() < 10:
		return
	chest.sort()
	var w: float = chest[int(chest.size() * 0.95)]
	if (hi_x - mid) < w + 0.25 * h or (mid - lo_x) < w + 0.25 * h:
		return  # no arm sticking well out on both sides
	var forward: Vector3 = lateral.cross(Vector3.UP)
	for side: float in [1.0, -1.0]:
		# Shoulder height: middle of the arm just outside the torso.
		var ys := PackedFloat32Array()
		var tip: Vector3 = Vector3.ZERO
		var tip_d: float = 0.0
		for p: Vector3 in pos:
			var x: float = (p.dot(lateral) - mid) * side
			if x > w * 1.1 and x < w + 0.12 * h and (p.y - lo_y) / h > 0.6:
				ys.append(p.y)
			if x > tip_d and (p.y - lo_y) / h > 0.6:
				tip_d = x
				tip = p
		if ys.size() < 4:
			continue
		ys.sort()
		var shoulder_y: float = ys[ys.size() / 2]
		var pivot: Vector3 = lateral * (mid + side * w) + Vector3(0, shoulder_y, 0) + forward * forward.dot(tip)
		var dir: Vector3 = (tip - pivot).normalized()
		var from_down: float = rad_to_deg(dir.angle_to(Vector3.DOWN))
		var turn: float = arms if arms > 0.0 else from_down - 12.0
		if from_down < 30.0 or turn <= 0.0:
			continue
		var axis: Vector3 = dir.cross(Vector3.DOWN).normalized()
		for i: int in pos.size():
			var p: Vector3 = pos[i]
			var x: float = (p.dot(lateral) - mid) * side
			if (p.y - lo_y) / h < 0.55 or x < w * 0.85:
				continue
			var k: float = clampf((x - w * 0.85) / (w * 0.3), 0.0, 1.0)
			pos[i] = pivot + Basis(axis, deg_to_rad(turn * k)) * (p - pivot)
		notes.append("lowered the %s arm by %d degrees from a T-pose (no skeleton, found from the shape; --arms-down 0 keeps the pose)" % ["left" if side > 0.0 else "right", roundi(turn)])
	tris["pos"] = pos
	tris["notes"] = notes


## Gathers every triangle under root into flat arrays, in root space:
## "pos" (3 per triangle), "uv", "col" (vertex colour x material colour) and "tex"
## (one Image or null per triangle).
static func collect_triangles(root: Node, opts: Dictionary = DEFAULTS) -> Dictionary:
	var out: Dictionary = {
		"pos": PackedVector3Array(), "uv": PackedVector2Array(),
		"col": PackedColorArray(), "tex": [], "notes": PackedStringArray(),
		"poses": {}, "opts": opts,
	}
	var image_cache: Dictionary = {}
	# Mesh parts in file order. --only picks some of them, for files that hold more
	# than one character (e.g. a user and their Stand side by side).
	var parts: Array[MeshInstance3D] = []
	var queue: Array[Node] = [root]
	while not queue.is_empty():
		var n: Node = queue.pop_front()
		queue.append_array(n.get_children())
		var mi := n as MeshInstance3D
		if mi != null and mi.mesh != null and mi.visible:
			parts.append(mi)
	var only := PackedStringArray()
	for item: String in String(opts.get("only", "")).split(",", false):
		only.append(item.strip_edges().to_lower())
	var listing := PackedStringArray()
	for i: int in parts.size():
		var mi: MeshInstance3D = parts[i]
		var before: int = (out["pos"] as PackedVector3Array).size() / 3
		var chosen: bool = only.is_empty() or only.has(str(i + 1)) or only.has(String(mi.name).to_lower())
		if chosen:
			_add_mesh_instance(mi, root, out, image_cache)
		var count: int = (out["pos"] as PackedVector3Array).size() / 3 - before
		listing.append("%d %s%s" % [i + 1, mi.name, " (%d triangles)" % count if chosen else " (skipped)"])
	out["parts"] = listing
	return out


static func _add_mesh_instance(mi: MeshInstance3D, root: Node, out: Dictionary, image_cache: Dictionary) -> void:
	var mesh: Mesh = mi.mesh
	var to_root: Transform3D = _to_root(mi, root)
	var bind_xforms: Array[Transform3D] = []
	var skel: Skeleton3D = null
	if not mi.skeleton.is_empty():
		skel = mi.get_node_or_null(mi.skeleton) as Skeleton3D
	if mi.skin != null and skel != null:
		var skel_to_root: Transform3D = _to_root(skel, root)
		var poses: Dictionary = out["poses"]
		if not poses.has(skel.get_instance_id()):
			poses[skel.get_instance_id()] = _posed_globals(skel, skel_to_root, out["opts"], out["notes"])
		var globals: Array[Transform3D] = poses[skel.get_instance_id()]
		for i: int in mi.skin.get_bind_count():
			var bone: int = mi.skin.get_bind_bone(i)
			if bone < 0:
				bone = skel.find_bone(mi.skin.get_bind_name(i))
			var pose: Transform3D = globals[bone] if bone >= 0 else Transform3D.IDENTITY
			bind_xforms.append(skel_to_root * pose * mi.skin.get_bind_pose(i))

	for s: int in mesh.get_surface_count():
		var arrays: Array = mesh.surface_get_arrays(s)
		var verts: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
		if verts.is_empty():
			continue
		var idx: PackedInt32Array = arrays[Mesh.ARRAY_INDEX] if arrays[Mesh.ARRAY_INDEX] != null else PackedInt32Array()
		if idx.is_empty():
			idx.resize(verts.size())
			for i: int in verts.size():
				idx[i] = i
		var uvs: PackedVector2Array = arrays[Mesh.ARRAY_TEX_UV] if arrays[Mesh.ARRAY_TEX_UV] != null else PackedVector2Array()
		var vcols: PackedColorArray = arrays[Mesh.ARRAY_COLOR] if arrays[Mesh.ARRAY_COLOR] != null else PackedColorArray()

		# Material colour and texture.
		var mat: Material = mi.material_override
		if mat == null:
			mat = mi.get_surface_override_material(s)
		if mat == null:
			mat = mesh.surface_get_material(s)
		var base := Color.WHITE
		var img: Image = null
		var use_vcol: bool = not vcols.is_empty()
		var bm := mat as BaseMaterial3D
		if bm != null:
			base = bm.albedo_color
			use_vcol = use_vcol and bm.vertex_color_use_as_albedo
			if bm.albedo_texture != null:
				var key: int = bm.albedo_texture.get_instance_id()
				if not image_cache.has(key):
					var im: Image = bm.albedo_texture.get_image()
					if im != null:
						if im.is_compressed():
							im.decompress()
						im.convert(Image.FORMAT_RGBA8)
					image_cache[key] = im
				img = image_cache[key]

		# Vertex positions in root space (skinned meshes use their rest pose).
		var world := PackedVector3Array()
		world.resize(verts.size())
		var bones: PackedInt32Array = arrays[Mesh.ARRAY_BONES] if arrays[Mesh.ARRAY_BONES] != null else PackedInt32Array()
		var weights: PackedFloat32Array = arrays[Mesh.ARRAY_WEIGHTS] if arrays[Mesh.ARRAY_WEIGHTS] != null else PackedFloat32Array()
		var skinned: bool = not bind_xforms.is_empty() and not bones.is_empty() and bones.size() == weights.size()
		var per: int = bones.size() / verts.size() if skinned else 0
		for v: int in verts.size():
			if skinned:
				var acc := Vector3.ZERO
				var wsum: float = 0.0
				for k: int in per:
					var w: float = weights[v * per + k]
					var b: int = bones[v * per + k]
					if w <= 0.0 or b < 0 or b >= bind_xforms.size():
						continue
					acc += (bind_xforms[b] * verts[v]) * w
					wsum += w
				world[v] = acc / wsum if wsum > 0.0 else to_root * verts[v]
			else:
				world[v] = to_root * verts[v]

		var pos: PackedVector3Array = out["pos"]
		var uv: PackedVector2Array = out["uv"]
		var col: PackedColorArray = out["col"]
		var tex: Array = out["tex"]
		for t: int in idx.size() / 3:
			for k: int in 3:
				var vi: int = idx[t * 3 + k]
				pos.append(world[vi])
				uv.append(uvs[vi] if not uvs.is_empty() else Vector2.ZERO)
				col.append(base * vcols[vi] if use_vcol else base)
			tex.append(img)
		out["pos"] = pos
		out["uv"] = uv
		out["col"] = col


## Skeleton-space global transform of every bone in its rest pose, with T-pose arms
## swung down. Arms are found from the bones' shape, not their names (names vary by
## tool and are often garbled): on each side, the bone that reaches furthest out is
## the hand, and the shoulder joint is the bone on the path to it that sits about
## 0.11 x body height from the middle.
static func _posed_globals(skel: Skeleton3D, skel_to_root: Transform3D, opts: Dictionary, notes: PackedStringArray) -> Array[Transform3D]:
	var count: int = skel.get_bone_count()
	var globals: Array[Transform3D] = []
	globals.resize(count)
	var done := PackedByteArray()
	done.resize(count)
	for b: int in count:
		_global_rest(skel, b, globals, done)
	var arms: float = float(opts.get("arms_down", -1.0))
	if arms == 0.0 or count == 0:
		return globals

	var lateral: Vector3 = Basis(Vector3.UP, deg_to_rad(float(opts.get("yaw", 0.0)))) * Vector3.RIGHT
	var origin: Array[Vector3] = []
	var lo: float = INF
	var hi: float = -INF
	for b: int in count:
		var p: Vector3 = skel_to_root * globals[b].origin
		origin.append(p)
		lo = minf(lo, p.y)
		hi = maxf(hi, p.y)
	var h: float = hi - lo
	if h <= 0.0:
		return globals
	var mid: float = 0.0
	for p: Vector3 in origin:
		mid += p.dot(lateral)
	mid /= count

	for side: float in [1.0, -1.0]:
		var tip: int = -1
		var tip_d: float = 0.0
		for b: int in count:
			var d: float = (origin[b].dot(lateral) - mid) * side
			if d > tip_d:
				tip_d = d
				tip = b
		if tip < 0 or tip_d < 0.3 * h:
			continue  # no arm sticking out on this side: not a T-pose
		var pivot: int = -1
		var best: float = INF
		var b2: int = tip
		while b2 >= 0:
			var d2: float = (origin[b2].dot(lateral) - mid) * side
			if d2 > 0.0 and absf(d2 - 0.11 * h) < best:
				best = absf(d2 - 0.11 * h)
				pivot = b2
			b2 = skel.get_bone_parent(b2)
		if pivot < 0 or pivot == tip:
			continue
		var dir: Vector3 = (origin[tip] - origin[pivot]).normalized()
		var from_down: float = rad_to_deg(dir.angle_to(Vector3.DOWN))
		var turn: float = arms if arms > 0.0 else from_down - 12.0
		if from_down < 30.0 or turn <= 0.0:
			continue
		var axis: Vector3 = dir.cross(Vector3.DOWN).normalized()
		var r_root := Transform3D(Basis(axis, deg_to_rad(turn)), Vector3.ZERO)
		r_root = Transform3D(Basis.IDENTITY, origin[pivot]) * r_root * Transform3D(Basis.IDENTITY, -origin[pivot])
		var r_skel: Transform3D = skel_to_root.affine_inverse() * r_root * skel_to_root
		for b3: int in count:
			if b3 == pivot or _is_descendant(skel, b3, pivot):
				globals[b3] = r_skel * globals[b3]
		notes.append("lowered the %s arm by %d degrees from a T-pose (bone '%s'; --arms-down 0 keeps the pose)" % [
			"left" if side > 0.0 else "right", roundi(turn), skel.get_bone_name(pivot)])
	return globals


static func _global_rest(skel: Skeleton3D, b: int, globals: Array[Transform3D], done: PackedByteArray) -> Transform3D:
	if done[b] == 1:
		return globals[b]
	var parent: int = skel.get_bone_parent(b)
	var g: Transform3D = skel.get_bone_rest(b)
	if parent >= 0:
		g = _global_rest(skel, parent, globals, done) * g
	globals[b] = g
	done[b] = 1
	return g


static func _is_descendant(skel: Skeleton3D, b: int, ancestor: int) -> bool:
	var p: int = skel.get_bone_parent(b)
	while p >= 0:
		if p == ancestor:
			return true
		p = skel.get_bone_parent(p)
	return false


static func _to_root(n: Node, root: Node) -> Transform3D:
	var t := Transform3D.IDENTITY
	var cur: Node = n
	while cur != null and cur != root:
		var n3 := cur as Node3D
		if n3 != null:
			t = n3.transform * t
		cur = cur.get_parent()
	return t


## Voxelizes triangles from collect_triangles. See DEFAULTS for the options.
static func voxelize(tris: Dictionary, opts: Dictionary) -> Dictionary:
	var pos: PackedVector3Array = tris["pos"]
	var uvs: PackedVector2Array = tris["uv"]
	var cols: PackedColorArray = tris["col"]
	var texs: Array = tris["tex"]
	var height: int = int(opts["height"])
	var cutoff: float = float(opts["alpha_cutoff"])

	var frame: Dictionary = _frame(pos, opts)
	if frame.has("error"):
		return frame
	var mv: PackedVector3Array = frame["mv"]
	var lo: Vector3 = frame["lo"]
	var scale: float = frame["scale"]
	var size: Vector3i = frame["size"]
	var warnings: PackedStringArray = frame["warnings"]
	var cells: int = size.x * size.y * size.z

	# 1. Sample every triangle and average the colour of each voxel (in Oklab, so the
	# average looks right to the eye).
	var sum := PackedVector3Array()
	sum.resize(cells)
	var hits := PackedInt32Array()
	hits.resize(cells)
	var lab_cache: Dictionary = {}
	for t: int in pos.size() / 3:
		var a: Vector3 = (mv[t * 3] - lo) * scale
		var b: Vector3 = (mv[t * 3 + 1] - lo) * scale
		var c: Vector3 = (mv[t * 3 + 2] - lo) * scale
		var longest: float = maxf(a.distance_to(b), maxf(b.distance_to(c), c.distance_to(a)))
		var n: int = maxi(1, ceili(longest * SAMPLES_PER_VOXEL))
		var img: Image = texs[t]
		for i: int in n + 1:
			for j: int in n + 1 - i:
				var u: float = float(i) / n
				var v: float = float(j) / n
				var w: float = 1.0 - u - v
				var cell: int = _cell(size, a * w + b * u + c * v)
				var colr: Color = cols[t * 3] * w + cols[t * 3 + 1] * u + cols[t * 3 + 2] * v
				if img != null:
					colr *= _sample(img, uvs[t * 3] * w + uvs[t * 3 + 1] * u + uvs[t * 3 + 2] * v)
				if colr.a < cutoff:
					continue
				var key: int = _key(colr)
				if not lab_cache.has(key):
					lab_cache[key] = _oklab(_unkey(key))
				sum[cell] += lab_cache[key]
				hits[cell] += 1
	var surface := PackedInt32Array()
	var lab := PackedVector3Array()
	lab.resize(cells)
	for cell: int in cells:
		if hits[cell] > 0:
			surface.append(cell)
			lab[cell] = sum[cell] / hits[cell]
	if surface.is_empty():
		return {"error": "no visible surface found (all transparent?)"}

	# 1b. Colour each surface voxel by what you would see from outside: rays from each
	# open face of the voxel into the original model, first opaque hit wins. Hidden
	# parts (inside of the mouth, the back of hair cards, eyeballs behind lids) no
	# longer leak into the colour, which is what keeps small details readable.
	var vt := PackedVector3Array()  # triangle corners in voxel space
	vt.resize(pos.size())
	for i: int in pos.size():
		vt[i] = (mv[i] - lo) * scale
	if bool(opts["project"]):
		var buckets: Dictionary = _bucket_triangles(vt, size)
		var trimmed: int = _project_colours(lab, hits, surface, size, vt, uvs, cols, texs, buckets, cutoff, bool(opts["trim"]), float(opts["detail"]), float(opts.get("_head_start", HEAD_START)))
		if trimmed > 0:
			var kept := PackedInt32Array()
			for cell: int in surface:
				if hits[cell] > 0:
					kept.append(cell)
			surface = kept

	# 2. Flatten: blend each voxel with neighbours of a similar colour. Baked wrinkles
	# and shading melt away; edges between different colours stay sharp.
	var raw: PackedVector3Array = lab.duplicate()
	for _pass: int in int(opts["flatten"]):
		lab = _flatten(lab, raw, hits, surface, size)

	# 3. Group the voxel colours into a few flat tones, then snap them to the palette.
	var weights := PackedFloat32Array()
	weights.resize(surface.size())
	weights.fill(1.0)
	var pts: Array[Vector3] = []
	for cell: int in surface:
		pts.append(lab[cell])
	# A second pass at another size (the fine head) reuses the first pass's tones and
	# shading groups, so both come out in exactly the same colours.
	var tone_labs: Array[Vector3]
	var draw_as := PackedInt32Array()
	if opts.has("_tones"):
		tone_labs = opts["_tones"]
		draw_as = opts["_draw_as"]
	else:
		tone_labs = _kmeans(pts, weights, int(opts["colors"]))
		tone_labs = _drop_blend_tones(tone_labs, pts)
	# Each voxel's tone, then shading folded away: lit and shaded tones of one material
	# are drawn with that material's main colour.
	var tone_of: Dictionary = {}
	for cell: int in surface:
		tone_of[cell] = _nearest(lab[cell], tone_labs)
	if draw_as.is_empty():
		for t: int in tone_labs.size():
			draw_as.append(t)
		if bool(opts["shades"]):
			draw_as = _fold_shades(tone_labs, tone_of)
	for cell: int in surface:
		tone_of[cell] = draw_as[int(tone_of[cell])]
	var tone_index := PackedInt32Array()  # tone -> palette colour index (1-based)
	var palette: PackedColorArray
	var mode: String = String(opts["palette"])
	if mode == "source":
		palette = PackedColorArray()
		palette.resize(256)
		palette.fill(Color.BLACK)
		for i: int in tone_labs.size():
			palette[i] = _from_oklab(tone_labs[i])
			tone_index.append(i + 1)
	elif mode == "gaslight":
		palette = ArtPaletteScript.vox_palette()
		# Match against all three tones of each material, so a tone that came from lit
		# or shaded cloth still lands on the right flat material.
		var labs: Array[Vector3] = []
		var owner := PackedInt32Array()
		for m: int in ArtPaletteScript.MATERIALS.size():
			if ArtPaletteScript.is_emissive(m + 1) and not bool(opts["allow_glow"]):
				continue
			for tone: int in 3:
				labs.append(_oklab(Color.html(ArtPaletteScript.MATERIALS[m][tone + 1])))
				owner.append(m + 1)
		for tl: Vector3 in tone_labs:
			tone_index.append(owner[_nearest(tl, labs)])
	else:
		return {"error": "unknown palette '%s' (use gaslight or source)" % mode}

	var grid := PackedByteArray()
	grid.resize(cells)
	var tone_count := PackedInt32Array()
	tone_count.resize(tone_labs.size())
	for cell: int in surface:
		var t: int = tone_of[cell]
		tone_count[t] += 1
		grid[cell] = tone_index[t]
	var tones: Array = []
	for t: int in tone_labs.size():
		if tone_count[t] == 0:
			continue
		tones.append({"colour": "#" + _from_oklab(tone_labs[t]).to_html(false), "index": tone_index[t], "voxels": tone_count[t]})
	var surface_count: int = surface.size()
	var pal_labs: Array[Vector3] = []
	for i: int in 256:
		pal_labs.append(_oklab(palette[i]))
	if int(opts["despeckle"]) > 0:
		_despeckle(grid, surface, size, int(opts["despeckle"]), float(opts.get("_head_start", HEAD_START)))
	for _pass: int in int(opts["smooth"]):
		_smooth(grid, size, pal_labs)

	# 4. Fill the inside.
	if bool(opts["fill"]):
		_fill_interior(grid, size)

	var voxels := PackedByteArray()
	var used: Dictionary = {}
	for z: int in size.z:
		for y: int in size.y:
			for x: int in size.x:
				var ci: int = grid[x + size.x * (y + size.y * z)]
				if ci != 0:
					voxels.append_array([x, y, z, ci])
					used[ci] = int(used.get(ci, 0)) + 1
	return {
		"size": size, "voxels": voxels, "palette": palette, "_tones": tone_labs, "_draw_as": draw_as,
		"voxel_size": PROP_VOXEL_SIZE if bool(opts["prop"]) else 0.03 * 64.0 / size.z,
		"stats": {
			"surface_voxels": surface_count, "voxels": voxels.size() / 4,
			"colours_used": used, "triangles": pos.size() / 3, "warnings": warnings,
			"tones": tones,
		},
	}


## Lists the triangles touching each voxel cell (by bounding box, one cell of slack).
static func _bucket_triangles(vt: PackedVector3Array, size: Vector3i) -> Dictionary:
	var buckets: Dictionary = {}
	for t: int in vt.size() / 3:
		var lo := vt[t * 3].min(vt[t * 3 + 1]).min(vt[t * 3 + 2])
		var hi := vt[t * 3].max(vt[t * 3 + 1]).max(vt[t * 3 + 2])
		var a := Vector3i(maxi(int(lo.x), 0), maxi(int(lo.y), 0), maxi(int(lo.z), 0))
		var b := Vector3i(mini(int(hi.x), size.x - 1), mini(int(hi.y), size.y - 1), mini(int(hi.z), size.z - 1))
		for z: int in range(a.z, b.z + 1):
			for y: int in range(a.y, b.y + 1):
				for x: int in range(a.x, b.x + 1):
					var cell: int = x + size.x * (y + size.y * z)
					# Packed arrays are values: append to the stored copy, then store it back.
					var list: PackedInt32Array = buckets.get(cell, PackedInt32Array())
					list.append(t)
					buckets[cell] = list
	return buckets


const RAY_GRID: int = 3  ## rays per open face, per side (3 x 3)
const DETAIL_MIN_SHARE: float = 0.25  ## a colour must cover this much of a voxel to be rescued
## Faces: in manga and anime a face reads through a few bold dark marks (eyes, brows,
## mouth), which on a 128-tall model are a voxel or two. Above HEAD_START (share of
## height) a darker colour needs only FACE_MIN_SHARE of the rays, needs no neighbour of
## its own colour, and tiny patches are not despeckled away.
const HEAD_START: float = 0.87
const FACE_MIN_SHARE: float = 0.12
const FACE_DIRS: Array[Vector3i] = [Vector3i(1, 0, 0), Vector3i(-1, 0, 0), Vector3i(0, 1, 0), Vector3i(0, -1, 0), Vector3i(0, 0, 1), Vector3i(0, 0, -1)]


## Recolours each surface voxel from rays shot inward through its open faces (faces
## next to outside air). Two phases:
## 1. Trim (optional): a voxel whose open faces all see the surface only past its
##    middle, with solid voxels behind those faces, is dropped, so limbs aren't fat.
## 2. Colour: rays start just outside each open face, or further out when trimmed
##    voxels sat in front, so a thin overlay that was trimmed away (a badge, a strap,
##    a heart patch) is painted onto the voxel behind it instead of vanishing. Each
##    voxel takes the most typical ray colour (medoid), then the detail pass below.
## Returns how many voxels were dropped; dropped voxels get hits = 0.
static func _project_colours(lab: PackedVector3Array, hits: PackedInt32Array, surface: PackedInt32Array,
		size: Vector3i, vt: PackedVector3Array, uvs: PackedVector2Array, cols: PackedColorArray,
		texs: Array, buckets: Dictionary, cutoff: float, trim: bool, detail: float, head_start: float = HEAD_START) -> int:
	var sx: int = size.x
	var sxy: int = size.x * size.y
	var occupied := PackedByteArray()
	occupied.resize(hits.size())
	for cell: int in surface:
		occupied[cell] = 1
	var outside: PackedByteArray = _outside(occupied, size)
	var ctx: Dictionary = {"size": size, "vt": vt, "uvs": uvs, "cols": cols, "texs": texs, "buckets": buckets, "cutoff": cutoff}

	# Phase 1: trim.
	var dropped := PackedByteArray()
	dropped.resize(hits.size())
	var drop_count: int = 0
	if trim:
		for cell: int in surface:
			var p := Vector3i(cell % sx, (cell / sx) % size.y, cell / sxy)
			var open_faces: int = 0
			var deep_faces: int = 0
			for d: Vector3i in FACE_DIRS:
				if not _is_open(p + d, size, outside):
					continue
				open_faces += 1
				var behind: Vector3i = p - d
				if not _inside_grid(behind, size) or occupied[behind.x + sx * (behind.y + size.y * behind.z)] == 0:
					break  # nothing behind this face: a thin part, keep it
				var depths: Array = _face_rays(p, d, 0, ctx)
				if depths.is_empty():
					break
				var mean: float = 0.0
				for h: Array in depths:
					mean += float(h[0])
				if mean / depths.size() - 0.6 <= 0.5:
					break
				deep_faces += 1
			if open_faces > 0 and deep_faces == open_faces:
				dropped[cell] = 1
				drop_count += 1
		if drop_count > 0:
			for cell: int in surface:
				if dropped[cell] == 1:
					hits[cell] = 0
					occupied[cell] = 0
			outside = _outside(occupied, size)

	# Phase 2: colour.
	var all_samples: Dictionary = {}
	for cell: int in surface:
		if hits[cell] == 0:
			continue
		var p := Vector3i(cell % sx, (cell / sx) % size.y, cell / sxy)
		var samples: Array[Vector3] = []
		for d: Vector3i in FACE_DIRS:
			if not _is_open(p + d, size, outside):
				continue
			var ahead: int = 0  # trimmed voxels directly in front of this face
			while ahead < 3:
				var q: Vector3i = p + d * (ahead + 1)
				if not _inside_grid(q, size) or dropped[q.x + sx * (q.y + size.y * q.z)] == 0:
					break
				ahead += 1
			for h: Array in _face_rays(p, d, ahead, ctx):
				samples.append(_oklab(h[1]))
		if samples.is_empty():
			continue
		all_samples[cell] = samples
		lab[cell] = _medoid(samples)

	# Detail rescue: a colour that covers only part of a voxel (a thin strap, the edge
	# of a small emblem) loses the plain vote to the colour around it. If it covers at
	# least DETAIL_MIN_SHARE of the voxel's rays and stands out from the neighbourhood,
	# it gets a bonus for standing out, so thin lines and small shapes survive as one
	# voxel wide instead of vanishing.
	if detail > 0.0:
		var picked: Dictionary = {}
		for cell: int in all_samples:
			var p := Vector3i(cell % sx, (cell / sx) % size.y, cell / sxy)
			var around: Array[Vector3] = []
			for dz: int in range(-1, 2):
				for dy: int in range(-1, 2):
					for dx: int in range(-1, 2):
						var q := p + Vector3i(dx, dy, dz)
						if (dx == 0 and dy == 0 and dz == 0) or not _inside_grid(q, size):
							continue
						var qc: int = q.x + sx * (q.y + size.y * q.z)
						if all_samples.has(qc):
							around.append(lab[qc])
			if around.size() < 3:
				continue
			var context: Vector3 = _medoid(around)
			var samples: Array[Vector3] = all_samples[cell]
			var best: Vector3 = lab[cell]
			var best_score: float = -1.0
			var in_head: bool = p.z >= int(size.z * head_start)
			for g: Array in _group_colours(samples):
				var share: float = float(g[1]) / samples.size()
				var face_mark: bool = in_head and (g[0] as Vector3).x < context.x - 0.05
				if share < (FACE_MIN_SHARE if face_mark else DETAIL_MIN_SHARE):
					continue
				var score: float = share + detail * minf(context.distance_to(g[0]) / 0.15, 1.0) * 0.6
				if score > best_score:
					best_score = score
					best = g[0]
			picked[cell] = best
		# A rescued colour must connect to the same colour next door (a line or a
		# shape). On its own it is texture noise, like a wrinkle line, so it reverts.
		var medoids: Dictionary = {}
		for cell: int in picked:
			medoids[cell] = lab[cell]
		for cell: int in picked:
			lab[cell] = picked[cell]
		for cell: int in picked:
			var c: Vector3 = picked[cell]
			if c.is_equal_approx(medoids[cell]):
				continue
			var p := Vector3i(cell % sx, (cell / sx) % size.y, cell / sxy)
			if p.z >= int(size.z * head_start) and c.x < (medoids[cell] as Vector3).x - 0.05:
				continue  # a face mark: one voxel is enough
			var linked: bool = false
			for dz: int in range(-1, 2):
				for dy: int in range(-1, 2):
					for dx: int in range(-1, 2):
						var q := p + Vector3i(dx, dy, dz)
						if linked or (dx == 0 and dy == 0 and dz == 0) or not _inside_grid(q, size):
							continue
						var qc: int = q.x + sx * (q.y + size.y * q.z)
						if all_samples.has(qc) and (picked.get(qc, lab[qc]) as Vector3).distance_to(c) < 0.08:
							linked = true
			if not linked:
				lab[cell] = medoids[cell]
	return drop_count


static func _inside_grid(q: Vector3i, size: Vector3i) -> bool:
	return q.x >= 0 and q.y >= 0 and q.z >= 0 and q.x < size.x and q.y < size.y and q.z < size.z


## A face is open when the cell beyond it is outside air (or off the grid).
static func _is_open(q: Vector3i, size: Vector3i, outside: PackedByteArray) -> bool:
	return not _inside_grid(q, size) or outside[q.x + size.x * (q.y + size.y * q.z)] == 1


## Shoots RAY_GRID x RAY_GRID rays inward through face d of voxel p, starting 0.6
## voxels in front of the face (plus `ahead` voxels). Returns [[depth, colour], ...]
## where depth is measured from the ray start.
static func _face_rays(p: Vector3i, d: Vector3i, ahead: int, ctx: Dictionary) -> Array:
	var size: Vector3i = ctx["size"]
	var buckets: Dictionary = ctx["buckets"]
	var tri_ids := PackedInt32Array()
	for k: int in range(-ahead, 3):
		var r: Vector3i = p - d * k
		if not _inside_grid(r, size):
			continue
		var rc: int = r.x + size.x * (r.y + size.y * r.z)
		if buckets.has(rc):
			tri_ids.append_array(buckets[rc])
	var out: Array = []
	if tri_ids.is_empty():
		return out
	var n := Vector3(d)
	var u_axis := Vector3(0, 1, 0) if d.x != 0 else Vector3(1, 0, 0)
	var v_axis := Vector3(0, 1, 0) if d.z != 0 else Vector3(0, 0, 1)
	var start: Vector3 = Vector3(p) + Vector3(0.5, 0.5, 0.5) + n * (0.5 + 0.6 + ahead)
	for i: int in RAY_GRID:
		for j: int in RAY_GRID:
			var off: Vector3 = u_axis * ((i + 0.5) / RAY_GRID - 0.5) * 0.9 + v_axis * ((j + 0.5) / RAY_GRID - 0.5) * 0.9
			var hit: Array = _first_hit(start + off, -n, tri_ids, ctx["vt"], ctx["uvs"], ctx["cols"], ctx["texs"], ctx["cutoff"], 3.6 + ahead)
			if not hit.is_empty():
				out.append(hit)
	return out


## [distance, colour] of the nearest opaque triangle hit along the ray, or [].
static func _first_hit(from: Vector3, dir: Vector3, tri_ids: PackedInt32Array, vt: PackedVector3Array,
		uvs: PackedVector2Array, cols: PackedColorArray, texs: Array, cutoff: float, max_dist: float) -> Array:
	var best_d: float = max_dist
	var best: Array = []
	var seen: Dictionary = {}
	for t: int in tri_ids:
		if seen.has(t):
			continue
		seen[t] = true
		var a: Vector3 = vt[t * 3]
		var b: Vector3 = vt[t * 3 + 1]
		var c: Vector3 = vt[t * 3 + 2]
		var hit: Variant = Geometry3D.ray_intersects_triangle(from, dir, a, b, c)
		if hit == null:
			continue
		var hp: Vector3 = hit
		var dist: float = from.distance_to(hp)
		if dist >= best_d:
			continue
		var bc: Vector3 = Geometry3D.get_triangle_barycentric_coords(hp, a, b, c)
		var colr: Color = cols[t * 3] * bc.x + cols[t * 3 + 1] * bc.y + cols[t * 3 + 2] * bc.z
		var img: Image = texs[t]
		if img != null:
			colr *= _sample(img, uvs[t * 3] * bc.x + uvs[t * 3 + 1] * bc.y + uvs[t * 3 + 2] * bc.z)
		if colr.a < cutoff:
			continue
		best_d = dist
		best = [dist, colr]
	return best


## Groups similar colours (within 0.1) greedily: [[typical colour, count], ...].
static func _group_colours(samples: Array[Vector3]) -> Array:
	var groups: Array = []
	var members: Array = []
	for c: Vector3 in samples:
		var found: int = -1
		for i: int in groups.size():
			if (groups[i][0] as Vector3).distance_to(c) < 0.1:
				found = i
				break
		if found < 0:
			groups.append([c, 0])
			members.append([] as Array[Vector3])
			found = groups.size() - 1
		groups[found][1] = int(groups[found][1]) + 1
		(members[found] as Array[Vector3]).append(c)
	for i: int in groups.size():
		groups[i][0] = _medoid(members[i])
	return groups


## The sample closest to all the others: a typical colour, never an in-between blend.
static func _medoid(samples: Array[Vector3]) -> Vector3:
	var best: int = 0
	var best_sum: float = INF
	for i: int in samples.size():
		var sum: float = 0.0
		for j: int in samples.size():
			sum += samples[i].distance_to(samples[j])
		if sum < best_sum:
			best_sum = sum
			best = i
	return samples[best]


## Places the model in voxel space: "mv" (each vertex in MagicaVoxel axes), "lo"
## (minimum corner), "scale" (voxels per model unit), "size" and "warnings".
static func _frame(pos: PackedVector3Array, opts: Dictionary) -> Dictionary:
	# Game space faces -Z, glTF faces +Z: turn 180 degrees (plus any extra yaw), then
	# map to MagicaVoxel axes (inverse of VoxLoader._to_godot).
	var rot := Basis(Vector3.UP, deg_to_rad(180.0 + float(opts["yaw"])))
	var mv := PackedVector3Array()
	mv.resize(pos.size())
	var lo := Vector3(INF, INF, INF)
	var hi := Vector3(-INF, -INF, -INF)
	for i: int in pos.size():
		var g: Vector3 = rot * pos[i]
		var p := Vector3(-g.z, -g.x, g.y)
		mv[i] = p
		lo = lo.min(p)
		hi = hi.max(p)
	var extent: Vector3 = hi - lo
	if extent.z <= 0.0:
		return {"error": "model is flat (no height)"}
	var warnings := PackedStringArray()
	if extent.z < maxf(extent.x, extent.y) * 0.5:
		warnings.append("the model is much wider than it is tall: it may be lying down, or be a T-pose with long props")
	var height: int = int(opts["height"])
	var scale: float = float(height) / extent.z
	if bool(opts.get("prop", false)):
		# Props keep their real size: metres from the file (glTF units are metres), or
		# the longest side given by "metres".
		var longest: float = maxf(extent.z, maxf(extent.x, extent.y))
		var metres: float = float(opts.get("metres", 0.0))
		scale = (metres / longest if metres > 0.0 else 1.0) / PROP_VOXEL_SIZE
		height = maxi(int(ceil(extent.z * scale)), 1)
		warnings.clear()
	var size := Vector3i(int(extent.x * scale) + 1, int(extent.y * scale) + 1, height)
	if size.x > VoxWriterScript.MAX_SIDE or size.y > VoxWriterScript.MAX_SIDE or size.z > VoxWriterScript.MAX_SIDE:
		var fix: String = "Give its real size with --metres (its file may be in centimetres)." if bool(opts.get("prop", false)) else "Use a smaller --height."
		return {"error": "model would be %s voxels; .vox allows %d per side. %s" % [size, VoxWriterScript.MAX_SIDE, fix]}
	return {"mv": mv, "lo": lo, "scale": scale, "size": size, "warnings": warnings}


## The original model, posed exactly as it was voxelized and placed where VoxLoader puts
## the voxel model (same scale, feet at y = 0, facing -Z). Unshaded, for comparisons.
static func reference_mesh(tris: Dictionary, opts: Dictionary, voxel_size: float) -> ArrayMesh:
	var pos: PackedVector3Array = tris["pos"]
	var frame: Dictionary = _frame(pos, opts)
	if frame.has("error"):
		return null
	var mv: PackedVector3Array = frame["mv"]
	var lo: Vector3 = frame["lo"]
	var scale: float = frame["scale"]
	var size: Vector3i = frame["size"]
	var centre := Vector3(size.x * 0.5, size.y * 0.5, 0.0)
	var groups: Dictionary = {}  # Image (or null) -> triangle indices
	var texs: Array = tris["tex"]
	for t: int in texs.size():
		var key: Variant = texs[t]
		if not groups.has(key):
			groups[key] = PackedInt32Array()
		var g: PackedInt32Array = groups[key]
		g.append(t)
		groups[key] = g
	var mesh := ArrayMesh.new()
	for key: Variant in groups:
		var verts := PackedVector3Array()
		var uvs := PackedVector2Array()
		var cols := PackedColorArray()
		for t: int in groups[key]:
			for k: int in [0, 2, 1]:  # glTF CCW -> Godot CW front faces
				var p: Vector3 = (mv[t * 3 + k] - lo) * scale - centre
				verts.append(Vector3(-p.y, p.z, -p.x) * voxel_size)
				uvs.append((tris["uv"] as PackedVector2Array)[t * 3 + k])
				cols.append((tris["col"] as PackedColorArray)[t * 3 + k])
		var arrays: Array = []
		arrays.resize(Mesh.ARRAY_MAX)
		arrays[Mesh.ARRAY_VERTEX] = verts
		arrays[Mesh.ARRAY_TEX_UV] = uvs
		arrays[Mesh.ARRAY_COLOR] = cols
		mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
		var mat := StandardMaterial3D.new()
		mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		mat.vertex_color_use_as_albedo = true
		mat.cull_mode = BaseMaterial3D.CULL_DISABLED
		mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA_SCISSOR
		mat.alpha_scissor_threshold = float(opts["alpha_cutoff"])
		if key != null:
			mat.albedo_texture = ImageTexture.create_from_image(key)
		mesh.surface_set_material(mesh.get_surface_count() - 1, mat)
	return mesh


static func _cell(size: Vector3i, p: Vector3) -> int:
	var x: int = clampi(int(p.x), 0, size.x - 1)
	var y: int = clampi(int(p.y), 0, size.y - 1)
	var z: int = clampi(int(p.z), 0, size.z - 1)
	return x + size.x * (y + size.y * z)


static func _sample(img: Image, uv: Vector2) -> Color:
	var w: int = img.get_width()
	var h: int = img.get_height()
	var x: int = clampi(int(fposmod(uv.x, 1.0) * w), 0, w - 1)
	var y: int = clampi(int(fposmod(uv.y, 1.0) * h), 0, h - 1)
	return img.get_pixel(x, y)


## Colour key: 6 bits per channel, so repeated colours share one Oklab conversion.
static func _key(c: Color) -> int:
	return (clampi(int(c.r * 63.0 + 0.5), 0, 63) << 12) | (clampi(int(c.g * 63.0 + 0.5), 0, 63) << 6) | clampi(int(c.b * 63.0 + 0.5), 0, 63)


static func _unkey(k: int) -> Color:
	return Color(((k >> 12) & 63) / 63.0, ((k >> 6) & 63) / 63.0, (k & 63) / 63.0)


## sRGB colour to Oklab, so "nearest colour" matches what the eye sees. Lightness is
## scaled by LIGHTNESS_WEIGHT so that a lit and a shaded patch of the same cloth count
## as one colour (textures often have shading painted in), while hue changes still
## count in full.
static func _oklab(c: Color) -> Vector3:
	var lin: Color = c.srgb_to_linear()
	var l: float = pow(0.4122214708 * lin.r + 0.5363325363 * lin.g + 0.0514459929 * lin.b, 1.0 / 3.0)
	var m: float = pow(0.2119034982 * lin.r + 0.6806995451 * lin.g + 0.1073969566 * lin.b, 1.0 / 3.0)
	var s: float = pow(0.0883024619 * lin.r + 0.2817188376 * lin.g + 0.6299787005 * lin.b, 1.0 / 3.0)
	return Vector3(
		(0.2104542553 * l + 0.7936177850 * m - 0.0040720468 * s) * LIGHTNESS_WEIGHT,
		1.9779984951 * l - 2.4285922050 * m + 0.4505937099 * s,
		0.0259040371 * l + 0.7827717662 * m - 0.8086757660 * s)


static func _nearest(lab: Vector3, labs: Array[Vector3]) -> int:
	var best: int = 0
	var best_d: float = INF
	for i: int in labs.size():
		var d: float = lab.distance_squared_to(labs[i])
		if d < best_d:
			best_d = d
			best = i
	return best


## Weighted k-means in Oklab: the k flat tones that best cover the colours.
static func _kmeans(pts: Array[Vector3], wts: PackedFloat32Array, k: int) -> Array[Vector3]:
	k = clampi(k, 1, mini(255, pts.size()))
	# Farthest-point start from the darkest colour, so every distinct part gets a centre.
	var centers: Array[Vector3] = []
	var first: int = 0
	for i: int in pts.size():
		if pts[i].x < pts[first].x:
			first = i
	centers.append(pts[first])
	var dist := PackedFloat32Array()
	dist.resize(pts.size())
	dist.fill(INF)
	while centers.size() < k:
		var far: int = 0
		var far_d: float = -1.0
		for i: int in pts.size():
			dist[i] = minf(dist[i], pts[i].distance_squared_to(centers[-1]))
			if dist[i] > far_d:
				far_d = dist[i]
				far = i
		if far_d <= 0.0:
			break
		centers.append(pts[far])
	for _iter: int in 15:
		var sums: Array[Vector3] = []
		sums.resize(centers.size())
		sums.fill(Vector3.ZERO)
		var tot := PackedFloat32Array()
		tot.resize(centers.size())
		for i: int in pts.size():
			var c: int = _nearest(pts[i], centers)
			sums[c] += pts[i] * wts[i]
			tot[c] += wts[i]
		for c: int in centers.size():
			if tot[c] > 0.0:
				centers[c] = sums[c] / tot[c]
	return centers


## Voxels on the border between two colours average into an in-between colour (red
## next to black gives a dark red strip). A small tone that sits on the line between
## two bigger tones is such a blend, so it is dropped and its voxels go to whichever
## real tone is nearer. Small tones that are not blends (eyes, buttons) stay.
static func _drop_blend_tones(tones: Array[Vector3], pts: Array[Vector3]) -> Array[Vector3]:
	var counts := PackedInt32Array()
	counts.resize(tones.size())
	for p: Vector3 in pts:
		counts[_nearest(p, tones)] += 1
	var keep: Array[Vector3] = []
	for t: int in tones.size():
		var blend: bool = false
		if counts[t] < pts.size() * 0.03:
			for a: int in tones.size():
				for b: int in range(a + 1, tones.size()):
					if a == t or b == t or counts[a] <= counts[t] or counts[b] <= counts[t]:
						continue
					var ab: Vector3 = tones[b] - tones[a]
					var k: float = (tones[t] - tones[a]).dot(ab) / maxf(ab.length_squared(), 1e-9)
					if k > 0.1 and k < 0.9 and (tones[a] + ab * k).distance_to(tones[t]) < 0.03:
						blend = true
		if not blend and counts[t] > 0:
			keep.append(tones[t])
	return keep


## One flatten pass: every surface voxel becomes the average of itself and its 26
## neighbours whose original colour (raw) is within FLATTEN_RANGE of its own original
## colour. Comparing originals stops colours creeping across an edge pass by pass.
static func _flatten(lab: PackedVector3Array, raw: PackedVector3Array, hits: PackedInt32Array, surface: PackedInt32Array, size: Vector3i) -> PackedVector3Array:
	const FLATTEN_RANGE: float = 0.07
	var out: PackedVector3Array = lab.duplicate()
	var sx: int = size.x
	var sxy: int = size.x * size.y
	for cell: int in surface:
		var x: int = cell % sx
		var y: int = (cell / sx) % size.y
		var z: int = cell / sxy
		var own: Vector3 = raw[cell]
		var acc: Vector3 = lab[cell]
		var n: int = 1
		for dz: int in range(maxi(z - 1, 0), mini(z + 2, size.z)):
			for dy: int in range(maxi(y - 1, 0), mini(y + 2, size.y)):
				for dx: int in range(maxi(x - 1, 0), mini(x + 2, sx)):
					var nb: int = dx + sx * dy + sxy * dz
					if nb == cell or hits[nb] == 0:
						continue
					if raw[nb].distance_to(own) < FLATTEN_RANGE:
						acc += lab[nb]
						n += 1
		out[cell] = acc / n
	return out


static func _from_oklab(lab_w: Vector3) -> Color:
	var lab := Vector3(lab_w.x / LIGHTNESS_WEIGHT, lab_w.y, lab_w.z)
	var l: float = pow(lab.x + 0.3963377774 * lab.y + 0.2158037573 * lab.z, 3.0)
	var m: float = pow(lab.x - 0.1055613458 * lab.y - 0.0638541728 * lab.z, 3.0)
	var s: float = pow(lab.x - 0.0894841775 * lab.y - 1.2914855480 * lab.z, 3.0)
	var lin := Color(
		clampf(4.0767416621 * l - 3.3077115913 * m + 0.2309699292 * s, 0.0, 1.0),
		clampf(-1.2684380046 * l + 2.6097574011 * m - 0.3413193965 * s, 0.0, 1.0),
		clampf(-0.0041960863 * l - 0.7034186147 * m + 1.7076147010 * s, 0.0, 1.0))
	return lin.linear_to_srgb()


## One cleanup pass: a voxel with at most one same-coloured neighbour (of 26) takes
## its neighbours' main colour, but only if the two colours are close. That removes
## shading speckle while keeping small sharp details such as eyes and buttons.
static func _smooth(grid: PackedByteArray, size: Vector3i, labs: Array[Vector3]) -> void:
	const CLOSE: float = 0.16
	var changes: Dictionary = {}
	for z: int in size.z:
		for y: int in size.y:
			for x: int in size.x:
				var i: int = x + size.x * (y + size.y * z)
				var own: int = grid[i]
				if own == 0:
					continue
				var counts: Dictionary = {}
				for dz: int in range(-1, 2):
					for dy: int in range(-1, 2):
						for dx: int in range(-1, 2):
							var nx: int = x + dx
							var ny: int = y + dy
							var nz: int = z + dz
							if (dx == 0 and dy == 0 and dz == 0) or nx < 0 or ny < 0 or nz < 0 or nx >= size.x or ny >= size.y or nz >= size.z:
								continue
							var c: int = grid[nx + size.x * (ny + size.y * nz)]
							if c != 0:
								counts[c] = int(counts.get(c, 0)) + 1
				if int(counts.get(own, 0)) > 1:
					continue
				var top: int = 0
				var top_n: int = 0
				for c: int in counts:
					if int(counts[c]) > top_n:
						top = c
						top_n = counts[c]
				if top != 0 and top_n >= 4 and labs[own - 1].distance_to(labs[top - 1]) < CLOSE:
					changes[i] = top
	for i: int in changes:
		grid[i] = changes[i]


## Marks empty cells that can't be reached from outside as inside, and colours each
## one like the nearest surface voxel (breadth-first from the surface).
static func _fill_interior(grid: PackedByteArray, size: Vector3i) -> void:
	var outside: PackedByteArray = _outside(grid, size, _sheltered(grid, size))
	_fill_bfs(grid, size, outside)
	_fill_pinholes(grid, size)


static func _fill_bfs(grid: PackedByteArray, size: Vector3i, outside: PackedByteArray) -> void:
	var queue := PackedInt32Array()
	for i: int in grid.size():
		if grid[i] != 0:
			queue.append(i)
	var head: int = 0
	while head < queue.size():
		var i: int = queue[head]
		head += 1
		for nb: int in _neighbours(i, size):
			if grid[nb] == 0 and outside[nb] == 0:
				grid[nb] = grid[i]
				queue.append(nb)


## 1 for every empty cell reachable from the edge of the grid (outside the model).
## Cells marked in `walls` (see _sheltered) block the flood like voxels do.
static func _outside(grid: PackedByteArray, size: Vector3i, walls: PackedByteArray = PackedByteArray()) -> PackedByteArray:
	var outside := PackedByteArray()
	outside.resize(grid.size())
	if walls.is_empty():
		walls.resize(grid.size())
	var queue := PackedInt32Array()
	for z: int in size.z:
		for y: int in size.y:
			for x: int in size.x:
				if x == 0 or y == 0 or z == 0 or x == size.x - 1 or y == size.y - 1 or z == size.z - 1:
					var i: int = x + size.x * (y + size.y * z)
					if grid[i] == 0 and walls[i] == 0:
						outside[i] = 1
						queue.append(i)
	var head: int = 0
	while head < queue.size():
		var i: int = queue[head]
		head += 1
		for nb: int in _neighbours(i, size):
			if grid[nb] == 0 and outside[nb] == 0 and walls[nb] == 0:
				outside[nb] = 1
				queue.append(nb)
	return outside


## Empty cells the fill should treat as inside although air can reach them:
## cells boxed in on all four sides and from above, so a coat or skirt open at the
## bottom fills solid instead of staying a hollow shell (a straight line from the cell
## hits the model in each of those five directions; below may be open).
## Gaps that open to the front, back or sides (between the legs, under the chin, the
## armpits) stay open, so silhouettes don't change.
static func _sheltered(grid: PackedByteArray, size: Vector3i) -> PackedByteArray:
	var n: int = grid.size()
	var hits := PackedByteArray()
	hits.resize(n)
	var sx: int = size.x
	var sxy: int = size.x * size.y
	# Sweep each line both ways, counting the directions that have met a voxel.
	for z: int in size.z:
		for y: int in size.y:
			var lo: bool = false
			var hi: bool = false
			for x: int in sx:
				var a: int = x + sx * y + sxy * z
				var b: int = (sx - 1 - x) + sx * y + sxy * z
				if grid[a] != 0: lo = true
				elif lo: hits[a] += 1
				if grid[b] != 0: hi = true
				elif hi: hits[b] += 1
		for x: int in sx:
			var lo: bool = false
			var hi: bool = false
			for y: int in size.y:
				var a: int = x + sx * y + sxy * z
				var b: int = x + sx * (size.y - 1 - y) + sxy * z
				if grid[a] != 0: lo = true
				elif lo: hits[a] += 1
				if grid[b] != 0: hi = true
				elif hi: hits[b] += 1
	for y: int in size.y:
		for x: int in sx:
			var above: bool = false
			for z: int in range(size.z - 1, -1, -1):
				var i: int = x + sx * y + sxy * z
				if grid[i] != 0: above = true
				elif above: hits[i] += 1
	var walls := PackedByteArray()
	walls.resize(n)
	for i: int in n:
		if grid[i] != 0:
			continue
		if hits[i] == 5:
			walls[i] = 1
	return walls


## Fills pinholes: empty cells with model on five or six of their six faces, coloured
## like most of those neighbours. Repeats while anything changes (up to 16 rounds), so
## a one-voxel tunnel into the model closes from the inside out.
static func _fill_pinholes(grid: PackedByteArray, size: Vector3i) -> int:
	var filled: int = 0
	for _round: int in 16:
		var fills: Dictionary = {}
		for i: int in grid.size():
			if grid[i] != 0:
				continue
			var votes: Dictionary = {}
			var full: int = 0
			for nb: int in _neighbours(i, size):
				if grid[nb] != 0:
					full += 1
					votes[grid[nb]] = int(votes.get(grid[nb], 0)) + 1
			if full >= 5:
				var best: int = 0
				for c: int in votes:
					if best == 0 or int(votes[c]) > int(votes[best]):
						best = c
				fills[i] = best
		if fills.is_empty():
			break
		for i: int in fills:
			grid[i] = fills[i]
		filled += fills.size()
	return filled


static func _neighbours(i: int, size: Vector3i) -> PackedInt32Array:
	var x: int = i % size.x
	var y: int = (i / size.x) % size.y
	var z: int = i / (size.x * size.y)
	var out := PackedInt32Array()
	if x > 0: out.append(i - 1)
	if x < size.x - 1: out.append(i + 1)
	if y > 0: out.append(i - size.x)
	if y < size.y - 1: out.append(i + size.x)
	if z > 0: out.append(i - size.x * size.y)
	if z < size.z - 1: out.append(i + size.x * size.y)
	return out


## Some downloads ship spare pieces lying on the floor next to the character (extra
## hands, weapons, a base). Drops loose pieces that sit low and lie outside the legs'
## footprint. A piece is a set of triangles joined by shared corners.
static func _drop_floor_props(tris: Dictionary) -> void:
	var pos: PackedVector3Array = tris["pos"]
	var n: int = pos.size() / 3
	var lo_y: float = INF
	var hi_y: float = -INF
	for p: Vector3 in pos:
		lo_y = minf(lo_y, p.y)
		hi_y = maxf(hi_y, p.y)
	var h: float = hi_y - lo_y
	if h <= 0.0 or n < 2:
		return
	# Join triangles that share a corner (union-find over snapped positions).
	var parent := PackedInt32Array()
	parent.resize(n)
	for t: int in n:
		parent[t] = t
	var seen: Dictionary = {}
	var snap: float = h * 0.00002
	for i: int in pos.size():
		var key: Vector3i = Vector3i((pos[i] / snap).round())
		var t: int = i / 3
		if seen.has(key):
			var a: int = _find(parent, t)
			var b: int = _find(parent, int(seen[key]))
			if a != b:
				parent[a] = b
		else:
			seen[key] = t
	# Legs' footprint: everything whose middle sits 15-45% up the body.
	var foot_lo := Vector2(INF, INF)
	var foot_hi := Vector2(-INF, -INF)
	var pieces: Dictionary = {}  # root -> [count, top, centre sum]
	for t: int in n:
		var c: Vector3 = (pos[t * 3] + pos[t * 3 + 1] + pos[t * 3 + 2]) / 3.0
		var f: float = (c.y - lo_y) / h
		if f > 0.15 and f < 0.45:
			foot_lo = foot_lo.min(Vector2(c.x, c.z))
			foot_hi = foot_hi.max(Vector2(c.x, c.z))
		var r: int = _find(parent, t)
		var top: float = maxf(pos[t * 3].y, maxf(pos[t * 3 + 1].y, pos[t * 3 + 2].y))
		if pieces.has(r):
			var e: Array = pieces[r]
			pieces[r] = [int(e[0]) + 1, maxf(float(e[1]), top), (e[2] as Vector3) + c]
		else:
			pieces[r] = [1, top, c]
	if foot_lo.x == INF:
		return
	var margin: float = h * 0.05
	var drop: Dictionary = {}
	var dropped: int = 0
	for r: int in pieces:
		var e: Array = pieces[r]
		var mid: Vector3 = (e[2] as Vector3) / float(e[0])
		var low: bool = (float(e[1]) - lo_y) / h < 0.2
		var outside: bool = (mid.x < foot_lo.x - margin or mid.x > foot_hi.x + margin
				or mid.z < foot_lo.y - margin or mid.z > foot_hi.y + margin)
		if low and outside and int(e[0]) < n / 4:
			drop[r] = true
			dropped += int(e[0])
	if drop.is_empty():
		return
	var keep_pos := PackedVector3Array()
	var keep_uv := PackedVector2Array()
	var keep_col := PackedColorArray()
	var keep_tex: Array = []
	var uv: PackedVector2Array = tris["uv"]
	var col: PackedColorArray = tris["col"]
	var tex: Array = tris["tex"]
	for t: int in n:
		if drop.has(_find(parent, t)):
			continue
		for k: int in 3:
			keep_pos.append(pos[t * 3 + k])
			keep_uv.append(uv[t * 3 + k])
			keep_col.append(col[t * 3 + k])
		keep_tex.append(tex[t])
	tris["pos"] = keep_pos
	tris["uv"] = keep_uv
	tris["col"] = keep_col
	tris["tex"] = keep_tex
	var notes: PackedStringArray = tris["notes"]
	notes.append("left out %d loose piece(s) lying on the floor beside the character (%d triangles)" % [drop.size(), dropped])
	tris["notes"] = notes


static func _find(parent: PackedInt32Array, i: int) -> int:
	while parent[i] != i:
		parent[i] = parent[parent[i]]
		i = parent[i]
	return i


## Finds tones that are only shading of another tone (lit and shaded cloth, painted-on
## muscle shading) and draws them with that tone. Each tone looks for a "base": a tone
## used by more voxels that it could be a shadow of (darker, no more saturated, hue
## within SHADOW_HUE degrees; texture shadows often drift warm) or a near twin. The most
## used base wins, so a cloth shadow goes to the cloth rather than to a skin tone that
## happens to be close. Bases are followed until a tone has none.
static func _fold_shades(tones: Array[Vector3], tone_of: Dictionary) -> PackedInt32Array:
	var n: int = tones.size()
	var counts := PackedInt32Array()
	counts.resize(n)
	for cell: int in tone_of:
		counts[int(tone_of[cell])] += 1
	var base := PackedInt32Array()
	for t: int in n:
		var pick: int = t
		for b: int in n:
			if counts[b] > counts[t] and (pick == t or counts[b] > counts[pick]) and _shade_of(tones[t], tones[b]):
				pick = b
		base.append(pick)
	var out := PackedInt32Array()
	for t: int in n:
		var r: int = t
		while base[r] != r:
			r = base[r]  # counts rise along the chain, so it ends
		out.append(r)
	return out


## True if tone t looks like shading of tone b (both in this file's weighted Oklab).
static func _shade_of(t: Vector3, b: Vector3) -> bool:
	const GREY: float = 0.035
	const SHADOW_HUE: float = 22.0
	const SHADOW_DEPTH: float = 0.25  ## deeper than this is a dark pattern (checks, stripes), not shading
	var lt: float = t.x / LIGHTNESS_WEIGHT
	var lb: float = b.x / LIGHTNESS_WEIGHT
	var ct: float = Vector2(t.y, t.z).length()
	var cb: float = Vector2(b.y, b.z).length()
	if ct < GREY and cb < GREY:
		return absf(lt - lb) < 0.14  # greys: only near greys (black stays apart from white)
	if ct < GREY or cb < GREY:
		return false
	var hue: float = absf(rad_to_deg(angle_difference(atan2(t.z, t.y), atan2(b.z, b.y))))
	if lt < lb and lb - lt < SHADOW_DEPTH and ct <= cb * 1.1 and hue < SHADOW_HUE:
		return true  # a shadow: darker (but not so dark it's a printed pattern), no stronger
	return absf(lt - lb) < 0.12 and hue < 14.0 and maxf(ct, cb) / minf(ct, cb) < 1.5  # a near twin


## Patches of one colour that are tiny (max_size voxels or fewer, joined on faces,
## edges or corners) take the most common colour touching them. These are leftovers
## of texture noise; real details that survived detail rescue are lines and shapes.
static func _despeckle(grid: PackedByteArray, surface: PackedInt32Array, size: Vector3i, max_size: int, head_start: float = HEAD_START) -> void:
	var sx: int = size.x
	var sxy: int = size.x * size.y
	var seen: Dictionary = {}
	for start: int in surface:
		if seen.has(start) or grid[start] == 0:
			continue
		var colour: int = grid[start]
		var patch: Array[int] = [start]
		seen[start] = true
		var touching: Dictionary = {}
		var i: int = 0
		while i < patch.size() and patch.size() <= max_size:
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
		if patch.size() > max_size or touching.is_empty() or start / sxy >= int(size.z * head_start):
			continue
		var top: int = 0
		var top_n: int = 0
		for c: int in touching:
			if int(touching[c]) > top_n:
				top = c
				top_n = touching[c]
		for cell: int in patch:
			grid[cell] = top
