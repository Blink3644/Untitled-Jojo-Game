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

const DEFAULTS: Dictionary = {
	"height": 64,  ## voxels from feet to crown (art direction: about 64)
	"palette": "gaslight",  ## "gaslight" = art-direction tones, "source" = the model's own colours
	"colors": 16,  ## how many flat tones the model's colours are grouped into first
	"arms_down": -1.0,  ## degrees to swing T-pose arms down; -1 = auto (arms hang 12 deg out), 0 = keep pose
	"flatten": 4,  ## passes that melt baked texture shading into flat colour (0 = off)
	"smooth": 1,  ## cleanup passes that recolour stray voxels close in colour to their neighbours
	"yaw": 0.0,  ## extra turn in degrees, for models that don't face +Z
	"fill": true,  ## fill the inside (solid model) or keep only the shell
	"allow_glow": false,  ## let colours snap to the reserved glowing materials
	"alpha_cutoff": 0.5,  ## texture alpha below this is treated as a hole
}

## Samples per voxel along a triangle edge. 2 means one sample every half voxel.
const SAMPLES_PER_VOXEL: float = 2.0
## How much lightness counts next to hue when comparing colours (see _oklab).
const LIGHTNESS_WEIGHT: float = 0.5


## Returns {"size", "voxels", "palette"} plus "stats", or {"error": message}.
static func convert_file(path: String, options: Dictionary = {}) -> Dictionary:
	var opts: Dictionary = DEFAULTS.duplicate()
	opts.merge(options, true)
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
	var result: Dictionary = voxelize(tris, opts)
	if result.has("stats"):
		result["stats"]["notes"] = tris["notes"]
	return result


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
	var stack: Array[Node] = [root]
	while not stack.is_empty():
		var n: Node = stack.pop_back()
		for c: Node in n.get_children():
			stack.append(c)
		var mi := n as MeshInstance3D
		if mi == null or mi.mesh == null or not mi.visible:
			continue
		_add_mesh_instance(mi, root, out, image_cache)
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
	var scale: float = float(height) / extent.z
	var size := Vector3i(int(extent.x * scale) + 1, int(extent.y * scale) + 1, height)
	if size.x > VoxWriterScript.MAX_SIDE or size.y > VoxWriterScript.MAX_SIDE or size.z > VoxWriterScript.MAX_SIDE:
		return {"error": "model would be %s voxels; .vox allows %d per side. Use a smaller --height." % [size, VoxWriterScript.MAX_SIDE]}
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
	var tone_labs: Array[Vector3] = _kmeans(pts, weights, int(opts["colors"]))
	tone_labs = _drop_blend_tones(tone_labs, pts)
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
		var t: int = _nearest(lab[cell], tone_labs)
		tone_count[t] += 1
		grid[cell] = tone_index[t]
	var tones: Array = []
	for t: int in tone_labs.size():
		tones.append({"colour": "#" + _from_oklab(tone_labs[t]).to_html(false), "index": tone_index[t], "voxels": tone_count[t]})
	var surface_count: int = surface.size()
	var pal_labs: Array[Vector3] = []
	for i: int in 256:
		pal_labs.append(_oklab(palette[i]))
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
		"size": size, "voxels": voxels, "palette": palette,
		"stats": {
			"surface_voxels": surface_count, "voxels": voxels.size() / 4,
			"colours_used": used, "triangles": pos.size() / 3, "warnings": warnings,
			"tones": tones,
		},
	}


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
	var cells: int = grid.size()
	var outside := PackedByteArray()
	outside.resize(cells)
	var queue := PackedInt32Array()
	for z: int in size.z:
		for y: int in size.y:
			for x: int in size.x:
				if x == 0 or y == 0 or z == 0 or x == size.x - 1 or y == size.y - 1 or z == size.z - 1:
					var i: int = x + size.x * (y + size.y * z)
					if grid[i] == 0:
						outside[i] = 1
						queue.append(i)
	var head: int = 0
	while head < queue.size():
		var i: int = queue[head]
		head += 1
		for nb: int in _neighbours(i, size):
			if grid[nb] == 0 and outside[nb] == 0:
				outside[nb] = 1
				queue.append(nb)
	queue = PackedInt32Array()
	for i: int in cells:
		if grid[i] != 0:
			queue.append(i)
	head = 0
	while head < queue.size():
		var i: int = queue[head]
		head += 1
		for nb: int in _neighbours(i, size):
			if grid[nb] == 0 and outside[nb] == 0:
				grid[nb] = grid[i]
				queue.append(nb)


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
