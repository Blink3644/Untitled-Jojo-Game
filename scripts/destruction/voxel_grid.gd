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
## Cracked by a hit (beside an opened crack): weaker in the strain layer. Kept apart
## from CRACKED, which the sag's bend lines also set and which must stay full strength.
const HIT_CRACKED: int = 64
## An open crack runs along this voxel's borders with higher-numbered crack cells (and
## with anchored stone): the voxel stays (a crack has no width, and its faces still bear
## on each other in compression), but nothing is connected across those borders: a part
## the open cracks enclose is free (crack_blocks()).
const OPEN: int = 128

var size: Vector3i
var voxel_size: float = 0.05
## World (or body-local) position of voxel (0,0,0)'s low corner.
var origin: Vector3 = Vector3.ZERO
var data := PackedByteArray()
## 1 where a voxel is held by the static world (wall, floor, the next bay).
var anchor := PackedByteArray()
var materials: Array[StringName] = []
## Stress left by hits, one value per STRESS_BLOCK^3 block of voxels (stress is smooth, so
## a coarse field is enough and costs 64x less to update). Hits add to it; crack
## borders open where it passes their strength. Empty until the first crack().
var stress := PackedFloat32Array()
## Seeds this structure's one fixed crack pattern (set once, before the first hit).
var crack_seed: int = 0

const STRESS_BLOCK: int = 4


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


## Stress and cracks from one hit (after the crush). Every hit adds stress around
## `center` (falling off linearly to zero at p.reach metres, p.per_damage per damage
## point at the centre, capped at p.cap). The structure has one fixed crack pattern: the
## borders between cells of a domain-warped 3D Voronoi field (p.cell metres, warped by
## p.warp of a cell), so cracks run along organic lines, never the strain grid, and
## cracks from separate hits are the same borders and join up. A border voxel opens
## (it gets OPEN, it and its neighbours across the crack crack) once the stress passes p.open times the
## border's own strength (1 .. 1 + p.spread, from a hash of the two cells) times the
## voxel's toughness (material, times tough_cells[cell] when given: load-bearing stone
## is tougher). Only the lower-numbered side of a border carries the OPEN mark, and
## crack_blocks() reads it for every face pair across that border. Where unanchored
## stone meets anchored stone (a wall on its footing) is a border too. Anchored voxels
## never open. Returns {"opened": indices, "old": bytes, "lo", "hi"} (voxel box).
func crack(center: Vector3, damage: float, p: Dictionary, toughness: Dictionary = {}, tough_cells: PackedFloat32Array = PackedFloat32Array(), cell_dim: Vector3i = Vector3i.ZERO, cell_vox: int = 1) -> Dictionary:
	var opened := PackedInt32Array()
	var old := PackedByteArray()
	var reach: float = float(p.reach) / voxel_size
	var amp: float = damage * float(p.per_damage)
	if reach <= 0.0 or amp <= 0.0:
		return {"opened": opened, "old": old, "lo": Vector3i.ZERO, "hi": Vector3i.ZERO}
	var B: int = STRESS_BLOCK
	var bdim := Vector3i(ceili(size.x / float(B)), ceili(size.y / float(B)), ceili(size.z / float(B)))
	if stress.size() != bdim.x * bdim.y * bdim.z:
		stress.resize(bdim.x * bdim.y * bdim.z)
		stress.fill(0.0)
	var c: Vector3 = (center - origin) / voxel_size
	var cap: float = float(p.cap)
	# 1. Add this hit's stress to the blocks it reaches.
	var blo := Vector3i(floori((c.x - reach) / B), floori((c.y - reach) / B), floori((c.z - reach) / B)).clamp(Vector3i.ZERO, bdim - Vector3i.ONE)
	var bhi := Vector3i(floori((c.x + reach) / B), floori((c.y + reach) / B), floori((c.z + reach) / B)).clamp(Vector3i.ZERO, bdim - Vector3i.ONE)
	var bxy: int = bdim.x * bdim.y
	for bz: int in range(blo.z, bhi.z + 1):
		for by: int in range(blo.y, bhi.y + 1):
			for bx: int in range(blo.x, bhi.x + 1):
				var d: float = (Vector3((bx + 0.5) * B, (by + 0.5) * B, (bz + 0.5) * B) - c).length()
				if d >= reach:
					continue
				var bi: int = bx + by * bdim.x + bz * bxy
				stress[bi] = minf(stress[bi] + amp * (1.0 - d / reach), cap)
	# 2. Open crack borders where the stress now passes their strength. The weakest
	# possible border needs open * min toughness; blocks under that are skipped.
	var open_at: float = float(p.open)
	var spread: float = float(p.spread)
	_crack_setup(float(p.cell), float(p.warp))
	var tough_cache: Dictionary = {}
	var min_t: float = 1.0
	for k: Variant in toughness:
		min_t = minf(min_t, float(toughness[k]))
	var sx: int = size.x
	var sy: int = size.y
	var sz: int = size.z
	var sxy: int = sx * sy
	var lo := size
	var hi := Vector3i(-1, -1, -1)
	var tcx: int = cell_dim.x
	var tcxy: int = cell_dim.x * cell_dim.y
	var has_tc: bool = not tough_cells.is_empty()
	for bz: int in range(blo.z, bhi.z + 1):
		for by: int in range(blo.y, bhi.y + 1):
			for bx: int in range(blo.x, bhi.x + 1):
				var st: float = stress[bx + by * bdim.x + bz * bxy]
				if st < open_at * min_t:
					continue
				for z: int in range(bz * B, mini(bz * B + B, sz)):
					for y: int in range(by * B, mini(by * B + B, sy)):
						var row: int = y * sx + z * sxy
						for x: int in range(bx * B, mini(bx * B + B, sx)):
							var i: int = row + x
							var b: int = data[i]
							if b == 0 or anchor[i] or b & OPEN:
								continue
							var m: int = b & MAT_MASK
							if not tough_cache.has(m):
								tough_cache[m] = float(toughness.get(material_of(b), 1.0))
							var t: float = tough_cache[m]
							if has_tc:
								t *= tough_cells[x / cell_vox + (y / cell_vox) * tcx + (z / cell_vox) * tcxy]
							var lim: float = st / (open_at * t)
							if lim < 1.0:
								continue
							var need: float = _border_need(i, x, y, z, spread)
							if need <= lim:
								opened.push_back(i)
								old.push_back(b)
								lo = lo.min(Vector3i(x, y, z))
								hi = hi.max(Vector3i(x, y, z))
	# Open them all at once (so the order inside the loop never changes the answer), then
	# crack the stone either side: the lines read dark on the surface.
	for i: int in opened:
		data[i] = data[i] | OPEN | CRACKED | HIT_CRACKED
	for i: int in opened:
		var v: Vector3i = coords(i)
		for k: int in 6:
			var w: Vector3i = v
			w[k >> 1] += 1 if (k & 1) == 0 else -1
			if not inside(w):
				continue
			var j: int = w.x + w.y * sx + w.z * sxy
			if data[j] != 0 and crack_blocks(i, j):
				data[j] = data[j] | CRACKED | HIT_CRACKED
	if hi.x < 0:
		lo = Vector3i.ZERO
		hi = Vector3i.ZERO
	return {"opened": opened, "old": old, "lo": lo, "hi": hi}


## True when an open crack runs between face neighbours a and b (both solid).
func crack_blocks(a: int, b: int) -> bool:
	var da: int = data[a]
	var db: int = data[b]
	if (da | db) & OPEN == 0 or _site.is_empty():
		return false
	var G: int = CRACK_GROUP
	var va: Vector3i = coords(a)
	var vb: Vector3i = coords(b)
	if da & OPEN and anchor[b] and not anchor[a]:
		return true
	if db & OPEN and anchor[a] and not anchor[b]:
		return true
	var sa: int = _site_at(va.x / G, va.y / G, va.z / G)
	var sb: int = _site_at(vb.x / G, vb.y / G, vb.z / G)
	if sa == sb:
		return false
	return (da & OPEN != 0 and sb > sa) or (db & OPEN != 0 and sa > sb)


## Forgets the crack pattern's caches and the stress (a new round).
func reset_cracks() -> void:
	stress = PackedFloat32Array()
	_need = PackedFloat32Array()
	_site = PackedInt32Array()
	_crack_key = Vector2(-1, -1)


# Crack pattern caches (pure functions of the grid's size, crack_seed and settings, so
# every peer fills them the same; they only save time). Labels are per CRACK_GROUP^3
# voxels: 10 cm steps along a border are far below the 35 cm cells, and it makes the
# pattern 8x cheaper to work out.
const CRACK_GROUP: int = 2
var _site := PackedInt32Array()     # Voronoi cell of each label group, -1 = not yet
var _need := PackedFloat32Array()   # weakest border strength per voxel, -1 = not yet
var _gdim := Vector3i.ZERO
var _cellv: float = 7.0
var _warp: float = 2.0
var _crack_key: Vector2 = Vector2(-1, -1)


func _crack_setup(cell: float, warp: float) -> void:
	var key := Vector2(cell, warp)
	if key == _crack_key and _site.size() > 0 and _need.size() == data.size():
		return
	_crack_key = key
	_cellv = maxf(cell / voxel_size, 2.0) / CRACK_GROUP
	_warp = warp * _cellv
	_gdim = Vector3i(ceili(size.x / float(CRACK_GROUP)), ceili(size.y / float(CRACK_GROUP)), ceili(size.z / float(CRACK_GROUP)))
	_site.resize(_gdim.x * _gdim.y * _gdim.z)
	_site.fill(-1)
	_need.resize(data.size())
	_need.fill(-1.0)


## The weakest crack border voxel i sits on (on the lower-numbered side), as a strength
## 1 .. 1 + spread; INF when it sits on none. Neighbours that are air don't count, so a
## value cached before a neighbour went can only be lower than the truth: that voxel
## then opens a little early, beside a crack that is already open.
func _border_need(i: int, x: int, y: int, z: int, spread: float) -> float:
	var cached: float = _need[i]
	if cached >= 0.0:
		return cached
	var sx: int = size.x
	var sxy: int = sx * size.y
	var G: int = CRACK_GROUP
	var me: int = _site_at(x / G, y / G, z / G)
	var need: float = INF
	for k: int in 6:
		var w := Vector3i(x, y, z)
		var j: int
		match k:
			0:
				if x + 1 >= sx: continue
				j = i + 1; w.x += 1
			1:
				if x == 0: continue
				j = i - 1; w.x -= 1
			2:
				if y + 1 >= size.y: continue
				j = i + sx; w.y += 1
			3:
				if y == 0: continue
				j = i - sx; w.y -= 1
			4:
				if z + 1 >= size.z: continue
				j = i + sxy; w.z += 1
			_:
				if z == 0: continue
				j = i - sxy; w.z -= 1
		if data[j] == 0:
			continue
		if anchor[j]:
			need = minf(need, 1.0)
			continue
		if w.x / G == x / G and w.y / G == y / G and w.z / G == z / G:
			continue
		var other: int = _site_at(w.x / G, w.y / G, w.z / G)
		if other > me:
			need = minf(need, 1.0 + spread * hash01(me, other, 0, crack_seed + 31))
	_need[i] = need
	return need


## Which crack-pattern cell label group (gx, gy, gz) is in: the nearest jittered Voronoi
## site, after warping the position with smooth noise (so borders wander). Cached.
func _site_at(gx: int, gy: int, gz: int) -> int:
	var gi: int = gx + gy * _gdim.x + gz * _gdim.x * _gdim.y
	var s: int = _site[gi]
	if s >= 0:
		return s
	var cellv: float = _cellv
	var px: float = gx + 0.5
	var py: float = gy + 0.5
	var pz: float = gz + 0.5
	var seed: int = crack_seed
	if _warp > 0.0:
		# One smooth noise lattice, three hashes per corner (one per axis).
		var ws: float = maxf(2.0, cellv * 0.75)
		var fx: float = px / ws
		var fy: float = py / ws
		var fz: float = pz / ws
		var lx: int = floori(fx)
		var ly: int = floori(fy)
		var lz: int = floori(fz)
		fx -= lx
		fy -= ly
		fz -= lz
		var wx: float = 0.0
		var wy: float = 0.0
		var wz: float = 0.0
		for k: int in 8:
			var ox: int = k & 1
			var oy: int = (k >> 1) & 1
			var oz: int = (k >> 2) & 1
			var wt: float = (fx if ox else 1.0 - fx) * (fy if oy else 1.0 - fy) * (fz if oz else 1.0 - fz)
			var h: int = _hash_i(lx + ox, ly + oy, lz + oz, seed + 101)
			wx += wt * float(h & 1023)
			wy += wt * float((h >> 10) & 1023)
			wz += wt * float((h >> 20) & 1023)
		px += (wx / 1023.0 - 0.5) * 2.0 * _warp
		py += (wy / 1023.0 - 0.5) * 2.0 * _warp
		pz += (wz / 1023.0 - 0.5) * 2.0 * _warp
	var cx: int = floori(px / cellv)
	var cy: int = floori(py / cellv)
	var cz: int = floori(pz / cellv)
	var best: float = INF
	var best_id: int = 0
	for dz: int in range(-1, 2):
		for dy: int in range(-1, 2):
			for dx: int in range(-1, 2):
				var ax: int = cx + dx
				var ay: int = cy + dy
				var az: int = cz + dz
				var h: int = _hash_i(ax, ay, az, seed)
				var ox: float = (ax + 0.1 + 0.8 * float(h & 1023) / 1023.0) * cellv - px
				var oy: float = (ay + 0.1 + 0.8 * float((h >> 10) & 1023) / 1023.0) * cellv - py
				var oz: float = (az + 0.1 + 0.8 * float((h >> 20) & 1023) / 1023.0) * cellv - pz
				var d: float = ox * ox + oy * oy + oz * oz
				if d < best:
					best = d
					# Lattice coords packed into one id (offset so it is never negative).
					best_id = (ax + 512) + (ay + 512) * 1024 + (az + 512) * 1048576
	_site[gi] = best_id
	return best_id


static func _hash_i(x: int, y: int, z: int, seed: int) -> int:
	var h: int = (x * 73856093) ^ (y * 19349663) ^ (z * 83492791) ^ (seed * 2654435761)
	h = (h ^ (h >> 13)) * 1274126177
	h = h ^ (h >> 16)
	return h & 0x3FFFFFFF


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
