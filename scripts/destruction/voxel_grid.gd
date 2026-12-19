class_name VoxelGrid
extends RefCounted
## Dense voxel storage for one breakable structure or one loose piece.
##
## One byte per voxel: the low 4 bits are the material (index into `materials` plus one,
## 0 = air), bit 4 marks a cracked voxel (drawn darker, next to a hole). Pure data and
## integer maths only, so every peer that applies the same edits in the same order ends
## up with the same bytes (checked with hash()).

const MAT_MASK: int = 15
const CRACKED: int = 16
## Fresh break face (where a part snapped off): drawn as lighter, dusty stone.
const FRESH: int = 32

var size: Vector3i
var voxel_size: float = 0.05
## World (or body-local) position of voxel (0,0,0)'s low corner.
var origin: Vector3 = Vector3.ZERO
var data := PackedByteArray()
## 1 where a voxel is held by the static world (wall, floor, the next bay).
var anchor := PackedByteArray()
var materials: Array[StringName] = []


func _init(p_size: Vector3i = Vector3i.ONE, p_voxel: float = 0.05, p_origin: Vector3 = Vector3.ZERO) -> void:
	size = p_size
	voxel_size = p_voxel
	origin = p_origin
	data.resize(size.x * size.y * size.z)
	anchor.resize(data.size())


func index(x: int, y: int, z: int) -> int:
	return x + y * size.x + z * size.x * size.y


func coords(i: int) -> Vector3i:
	return Vector3i(i % size.x, (i / size.x) % size.y, i / (size.x * size.y))


func inside(v: Vector3i) -> bool:
	return v.x >= 0 and v.y >= 0 and v.z >= 0 and v.x < size.x and v.y < size.y and v.z < size.z


func get_v(v: Vector3i) -> int:
	if not inside(v):
		return 0
	return data[index(v.x, v.y, v.z)]


func material_id(key: StringName) -> int:
	var i: int = materials.find(key)
	if i < 0:
		materials.append(key)
		i = materials.size() - 1
	return i + 1


func material_of(byte: int) -> StringName:
	var m: int = byte & MAT_MASK
	return materials[m - 1] if m > 0 and m <= materials.size() else &""


func to_voxel(p: Vector3) -> Vector3i:
	var l: Vector3 = (p - origin) / voxel_size
	return Vector3i(floori(l.x), floori(l.y), floori(l.z))


func voxel_center(v: Vector3i) -> Vector3:
	return origin + (Vector3(v) + Vector3.ONE * 0.5) * voxel_size


func aabb() -> AABB:
	return AABB(origin, Vector3(size) * voxel_size)


## Fills the world-space box (snapped to voxels) with a material. anchored marks the
## voxels as held by the static world.
func fill_box(box: AABB, key: StringName, anchored: bool = false) -> void:
	var id: int = material_id(key)
	var lo: Vector3i = _snap(box.position).clamp(Vector3i.ZERO, size)
	var hi: Vector3i = _snap(box.end).clamp(Vector3i.ZERO, size)
	for z: int in range(lo.z, hi.z):
		for y: int in range(lo.y, hi.y):
			var row: int = y * size.x + z * size.x * size.y
			for x: int in range(lo.x, hi.x):
				data[row + x] = id
				if anchored:
					anchor[row + x] = 1


## Marks solid voxels inside a world-space box as anchored (held by the static world).
func anchor_box(box: AABB) -> void:
	var lo: Vector3i = _snap(box.position).clamp(Vector3i.ZERO, size)
	var hi: Vector3i = _snap(box.end).clamp(Vector3i.ZERO, size)
	for z: int in range(lo.z, hi.z):
		for y: int in range(lo.y, hi.y):
			var row: int = y * size.x + z * size.x * size.y
			for x: int in range(lo.x, hi.x):
				anchor[row + x] = 1


func _snap(p: Vector3) -> Vector3i:
	var l: Vector3 = (p - origin) / voxel_size
	return Vector3i(roundi(l.x), roundi(l.y), roundi(l.z))


## Carves a ragged ball: voxels within `radius` (stretched by smooth integer noise,
## amount `jag`) become air, voxels in the band just outside crack. Tough materials
## shrink the ball (radius / toughness). Returns the removed voxels as
## [PackedInt32Array indices, PackedByteArray old bytes] and the touched box.
func carve(center: Vector3, radius: float, jag: float, band: float, seed: int, toughness: Dictionary = {}) -> Dictionary:
	var c: Vector3 = (center - origin) / voxel_size
	var r: float = radius / voxel_size
	var rb: float = r * (1.0 + jag) + band / voxel_size
	var lo := Vector3i(floori(c.x - rb), floori(c.y - rb), floori(c.z - rb)).clamp(Vector3i.ZERO, size - Vector3i.ONE)
	var hi := Vector3i(ceili(c.x + rb), ceili(c.y + rb), ceili(c.z + rb)).clamp(Vector3i.ZERO, size - Vector3i.ONE)
	var removed := PackedInt32Array()
	var old := PackedByteArray()
	var band_v: float = band / voxel_size
	var tough_cache: Dictionary = {}
	for z: int in range(lo.z, hi.z + 1):
		for y: int in range(lo.y, hi.y + 1):
			for x: int in range(lo.x, hi.x + 1):
				var i: int = index(x, y, z)
				var b: int = data[i]
				if b == 0:
					continue
				var m: int = b & MAT_MASK
				if not tough_cache.has(m):
					tough_cache[m] = float(toughness.get(material_of(b), 1.0))
				var rr: float = r / float(tough_cache[m])
				var d := Vector3(x + 0.5, y + 0.5, z + 0.5) - c
				var dist: float = d.length()
				# Noise only where it can change the answer (it is the costly part).
				if dist > rr * (1.0 + jag) + band_v:
					continue
				var limit: float = rr * (1.0 - jag)
				if dist > limit:
					limit = rr * (1.0 + jag * (_noise(x, y, z, seed) - 0.5) * 2.0)
				if dist <= limit:
					removed.push_back(i)
					old.push_back(b)
					data[i] = 0
				elif dist <= limit + band_v:
					data[i] = b | CRACKED
	return {"indices": removed, "old": old, "lo": lo, "hi": hi}


## Breaks a flat face: the plane at voxel coordinate `plane` along `axis` (between
## plane - 1 and plane), over the box lo..hi (exclusive) on the other two axes. Voxels on
## both sides go as deep as smooth noise says (up to `depth` voxels), the next layer
## cracks, so a break line is ragged instead of a straight cut. Appends what it removes.
func roughen(axis: int, plane: int, lo: Vector3i, hi: Vector3i, depth: float, seed: int, removed: PackedInt32Array, old: PackedByteArray) -> void:
	var u: int = (axis + 1) % 3
	var v: int = (axis + 2) % 3
	var strides := Vector3i(1, size.x, size.x * size.y)
	var sa: int = strides[axis]
	var na: int = size[axis]
	var dm: int = ceili(depth)
	var p := Vector3i.ZERO
	p[axis] = plane
	for b: int in range(maxi(lo[v], 0), mini(hi[v], size[v])):
		p[v] = b
		for a: int in range(maxi(lo[u], 0), mini(hi[u], size[u])):
			p[u] = a
			var base: int = p.x * strides.x + p.y * strides.y + p.z * strides.z
			# One depth per column and side, from smooth noise across the face.
			for side: int in 2:
				var cut: float = depth * _noise(p.x, p.y, p.z, seed + side * 7919)
				for d: int in dm + 1:
					var c: int = plane + d if side == 0 else plane - 1 - d
					if c < 0 or c >= na:
						break
					var i: int = base + (c - plane) * sa
					var by: int = data[i]
					if by == 0:
						continue
					if d + 0.5 < cut:
						removed.push_back(i)
						old.push_back(by)
						data[i] = 0
					else:
						data[i] = by | FRESH
						break


## Where a loose part breaks off: instead of a flat face along the cell grid, the crack
## wanders. Per column across the face, smooth noise (on a `scale`-voxel lattice) says
## how far the break sits from the plane, up to `depth` voxels either way: voxels on the
## standing side go with the piece (take) or voxels on the piece's side stay (leave).
## piece_side: 0 = the piece is on the +axis side of the plane, 1 = the -axis side.
func interlock(axis: int, plane: int, lo: Vector3i, hi: Vector3i, depth: int, scale: int, seed: int, piece_side: int, take: PackedInt32Array, leave: PackedInt32Array) -> void:
	var u: int = (axis + 1) % 3
	var v: int = (axis + 2) % 3
	var strides := Vector3i(1, size.x, size.x * size.y)
	var sa: int = strides[axis]
	var na: int = size[axis]
	var p := Vector3i.ZERO
	p[axis] = plane
	for b: int in range(maxi(lo[v], 0), mini(hi[v], size[v])):
		p[v] = b
		for a: int in range(maxi(lo[u], 0), mini(hi[u], size[u])):
			p[u] = a
			var base: int = p.x * strides.x + p.y * strides.y + p.z * strides.z
			var o: int = roundi(depth * (2.0 * noise_at(p.x, p.y, p.z, seed, scale) - 1.0))
			if o == 0:
				continue
			# o > 0: the crack sits on the standing side, o < 0: inside the piece.
			var into_standing: bool = o > 0
			var side_plus: bool = (piece_side == 1) == into_standing
			for d: int in absi(o):
				var c: int = plane + d if side_plus else plane - 1 - d
				if c < 0 or c >= na:
					break
				var i: int = base + (c - plane) * sa
				if data[i] == 0:
					break
				if into_standing:
					take.push_back(i)
				else:
					leave.push_back(i)


## Smooth deterministic noise in 0..1: trilinear value noise on a 3-voxel lattice plus
## a little per-voxel grain, so hole edges are ragged but not speckled.
static func _noise(x: int, y: int, z: int, seed: int) -> float:
	return noise_at(x, y, z, seed, 3)


## Smooth value noise in 0..1 on an s-voxel lattice (plus the same light grain).
static func noise_at(x: int, y: int, z: int, seed: int, s: int) -> float:
	var gx: int = floori(x / float(s))
	var gy: int = floori(y / float(s))
	var gz: int = floori(z / float(s))
	var fx: float = (x - gx * s) / float(s)
	var fy: float = (y - gy * s) / float(s)
	var fz: float = (z - gz * s) / float(s)
	var v: float = 0.0
	for k: int in 8:
		var ox: int = k & 1
		var oy: int = (k >> 1) & 1
		var oz: int = (k >> 2) & 1
		var w: float = (fx if ox else 1.0 - fx) * (fy if oy else 1.0 - fy) * (fz if oz else 1.0 - fz)
		v += w * hash01(gx + ox, gy + oy, gz + oz, seed)
	return v * 0.8 + hash01(x, y, z, seed + 7) * 0.2


static func hash01(x: int, y: int, z: int, seed: int) -> float:
	var h: int = (x * 73856093) ^ (y * 19349663) ^ (z * 83492791) ^ (seed * 2654435761)
	h = (h ^ (h >> 13)) * 1274126177
	h = h ^ (h >> 16)
	return float(h & 0xFFFF) / 65535.0


## Removes the given voxels (by index), returning their old bytes.
func take(indices: PackedInt32Array) -> PackedByteArray:
	var old := PackedByteArray()
	old.resize(indices.size())
	for k: int in indices.size():
		old[k] = data[indices[k]]
		data[indices[k]] = 0
	return old


## Copies the given voxels into a new tight grid (for a loose piece). Keeps the world
## origin of its corner so the piece's surface pattern lines up where it broke off.
func extract(indices: PackedInt32Array, bytes: PackedByteArray) -> VoxelGrid:
	var lo := size
	var hi := Vector3i(-1, -1, -1)
	for i: int in indices:
		var v: Vector3i = coords(i)
		lo = lo.min(v)
		hi = hi.max(v)
	var g := VoxelGrid.new(hi - lo + Vector3i.ONE, voxel_size, origin + Vector3(lo) * voxel_size)
	g.materials = materials.duplicate()
	for k: int in indices.size():
		var v: Vector3i = coords(indices[k]) - lo
		g.data[g.index(v.x, v.y, v.z)] = bytes[k]
	return g


## A copy cropped to its solid voxels, the crop snapped outward to multiples of step
## (so cell-aligned data stays cell-aligned) and never past this grid. Same world
## placement: origin moves with the crop. Returns self when nothing would be cut.
func trimmed(step: int) -> VoxelGrid:
	var lo := size
	var hi := Vector3i(-1, -1, -1)
	var sx: int = size.x
	var sxy: int = sx * size.y
	for i: int in data.size():
		if data[i] != 0:
			var v := Vector3i(i % sx, (i / sx) % size.y, i / sxy)
			lo = lo.min(v)
			hi = hi.max(v)
	if hi.x < 0:
		return self
	var st: int = maxi(step, 1)
	lo = Vector3i(lo.x / st * st, lo.y / st * st, lo.z / st * st)
	var end := Vector3i(ceili((hi.x + 1) / float(st)) * st, ceili((hi.y + 1) / float(st)) * st, ceili((hi.z + 1) / float(st)) * st).min(size)
	var n: Vector3i = end - lo
	if n == size:
		return self
	var g := VoxelGrid.new(n, voxel_size, origin + Vector3(lo) * voxel_size)
	g.materials = materials.duplicate()
	var gx: int = n.x
	var gxy: int = gx * n.y
	for z: int in n.z:
		for y: int in n.y:
			var src: int = lo.x + (lo.y + y) * sx + (lo.z + z) * sxy
			var dst: int = y * gx + z * gxy
			for x: int in n.x:
				g.data[dst + x] = data[src + x]
	return g


## Moves every solid voxel inside the given boxes ([lo, hi) voxel ranges) into a new
## grid spanning [lo, hi] (inclusive voxel bounds of all boxes), and clears them here.
## Same world origin rules as extract(). Writes the member array in place (no copy).
func take_boxes(boxes: Array, lo: Vector3i, hi: Vector3i) -> VoxelGrid:
	var g := VoxelGrid.new(hi - lo + Vector3i.ONE, voxel_size, origin + Vector3(lo) * voxel_size)
	g.materials = materials.duplicate()
	var sx: int = size.x
	var sxy: int = sx * size.y
	var gx: int = g.size.x
	var gxy: int = gx * g.size.y
	for box: Array in boxes:
		var b0: Vector3i = box[0]
		var b1: Vector3i = box[1]
		for z: int in range(b0.z, b1.z):
			for y: int in range(b0.y, b1.y):
				var row: int = y * sx + z * sxy
				var grow: int = (y - lo.y) * gx + (z - lo.z) * gxy - lo.x
				for x: int in range(b0.x, b1.x):
					var b: int = data[row + x]
					if b != 0:
						g.data[grow + x] = b
						data[row + x] = 0
	return g


func count_solid() -> int:
	var n: int = 0
	for b: int in data:
		if b != 0:
			n += 1
	return n


## Same bytes -> same hash, for checking host and client grids match.
func checksum() -> int:
	return hash(data)
