class_name VoxelStructure
extends Node3D
## A breakable part of a map built from real 5 cm voxels, Teardown style, with The
## Finals' three layers on top:
##   damage    hits carve ragged holes and throw chips (carve())
##   strain    weight is traced to the world; overloaded links snap (VoxelStrain)
##   gradual   barely-failing parts hang from a hinge and swing before letting go
##   physics   loose parts fall as rigid bodies, crumble on landing and carve
##             whatever standing structure they hit (VoxelPiece)
##
## Networking (Teardown's model): the host decides every carve and crumble and sends
## them as small commands; every peer applies them in the same order and gets the same
## voxels, the same snapped links and the same pieces with the same ids. Only the host
## simulates the pieces; it streams their transforms (snapshot()) and clients follow.
## Late joiners replay the command log (commands()).
##
## Coordinates: the grid is axis-aligned in world space; keep this node at the origin
## with no rotation (map geometry is built in world space anyway).

## Host: something solid hit standing voxels hard enough to carve (a falling piece).
## Route it through the same path as attack hits so it is broadcast like one.
signal carve_requested(center: Vector3, radius: float, push: Vector3)
## Host: a falling piece landed hard enough to break apart.
signal crumble_requested(piece_id: int)
## Every peer: stats of the last command (timings, voxels, pieces), for tools.
signal applied(stats: Dictionary)

const CHUNK: int = 16
const CMD_CARVE: int = 0
const CMD_CRUMBLE: int = 1

@export var tuning: VoxelDestructionTuning
## Host (true) simulates pieces; clients (false) follow snapshots.
var simulate: bool = true
var floor_y: float = 0.0

var grid: VoxelGrid
var strain: VoxelStrain
var materials: Dictionary = {}     # StringName -> Material (the map's voxel shaders)
var pieces: Dictionary = {}        # id -> VoxelPiece
var _pieces_root: Node3D
var _chunks: Dictionary = {}       # Vector3i -> {mesh, body, shape}
var _chunk_dims: Vector3i
var _next_piece: int = 1
var _log: Array = []               # commands applied since build/repair, in order
var _source := PackedByteArray()   # intact voxels, for repair()
var _source_anchor := PackedByteArray()
var _mark := PackedByteArray()
var _seen := PackedInt32Array()    # flood fill visit stamps (no per-search Dictionary)
var _stamp: int = 0
var _colors: Dictionary = {}       # material index -> debris colour


## Call once after filling `g` (fill_box / anchor_box) and before adding pieces.
func build(g: VoxelGrid, p_materials: Dictionary, p_tuning: VoxelDestructionTuning = null) -> void:
	if p_tuning:
		tuning = p_tuning
	if tuning == null:
		tuning = VoxelDestructionTuning.new()
	grid = g
	materials = p_materials
	_source = grid.data.duplicate()
	_source_anchor = grid.anchor.duplicate()
	_pieces_root = Node3D.new()
	_pieces_root.name = "Pieces"
	_pieces_root.top_level = true
	add_child(_pieces_root)
	for m: int in grid.materials.size():
		_colors[m + 1] = _base_color(grid.materials[m])
	_rebuild_all()


## Back to the intact structure (new round).
func repair() -> void:
	grid.data = _source.duplicate()
	grid.anchor = _source_anchor.duplicate()
	for p: VoxelPiece in pieces.values():
		p.queue_free()
	pieces.clear()
	for c: Node in get_children():
		if c is VoxelDebris or c is FogVolume:
			c.queue_free()
	_next_piece = 1
	_log.clear()
	_rebuild_all()


func is_damaged() -> bool:
	return not _log.is_empty()


## Every command since build or repair, for a late joiner: [[type, args...], ...].
func commands() -> Array:
	return _log.duplicate(true)


## Applies a command from the host (or the log). quiet: no chips, dust or sound (replay).
func apply_command(cmd: Array, quiet: bool = false) -> void:
	match int(cmd[0]):
		CMD_CARVE:
			carve(cmd[1], cmd[2], cmd[3], int(cmd[4]), quiet)
		CMD_CRUMBLE:
			crumble(int(cmd[1]), int(cmd[2]), quiet)


## Does a sphere at `center` touch any solid voxel? (cheap pre-check for hits)
func touches(center: Vector3, radius: float) -> bool:
	if not grid.aabb().grow(radius).has_point(center):
		return false
	var c: Vector3i = grid.to_voxel(center)
	var r: int = ceili(radius / grid.voxel_size)
	var r2: float = pow(radius / grid.voxel_size + 0.5, 2.0)
	for z: int in range(c.z - r, c.z + r + 1):
		for y: int in range(c.y - r, c.y + r + 1):
			for x: int in range(c.x - r, c.x + r + 1):
				if Vector3(x - c.x, y - c.y, z - c.z).length_squared() <= r2 and grid.get_v(Vector3i(x, y, z)) != 0:
					return true
	return false


## Carve radius for an attack of `damage` (host side, before sending the command).
func radius_for_damage(damage: float) -> float:
	return minf(tuning.carve_base + damage * tuning.carve_per_damage, tuning.carve_max)


## Layer 0 + 1 + 2: carve a hole, re-trace the strain, cut loose what no longer holds.
func carve(center: Vector3, radius: float, push: Vector3, seed: int, quiet: bool = false) -> Dictionary:
	var t0: int = Time.get_ticks_usec()
	_log.append([CMD_CARVE, center, radius, push, seed])
	var res: Dictionary = grid.carve(center, radius, tuning.carve_jag, tuning.crack_band, seed, tuning.toughness)
	var removed: PackedInt32Array = res.indices
	var stats := {"cmd": "carve", "removed": removed.size(), "pieces": 0, "snapped": 0}
	if removed.is_empty():
		stats.ms = (Time.get_ticks_usec() - t0) / 1000.0
		applied.emit(stats)
		return stats
	if not quiet:
		_spawn_chips(removed, res.old, push, seed)
	var lo: Vector3i = res.lo
	var hi: Vector3i = res.hi
	strain.refresh(lo, hi)
	var dirty_lo: Vector3i = lo
	var dirty_hi: Vector3i = hi
	stats.strain_ms = 0.0
	stats.islands_ms = 0.0
	# Snap, cut loose, and look again: removing a piece can leave what is left
	# overloaded (a beam that was resting on it), up to a few passes per hit.
	for pass_i: int in 4:
		var t1: int = Time.get_ticks_usec()
		var snapped: Array = strain.solve()
		stats.strain_ms += (Time.get_ticks_usec() - t1) / 1000.0
		stats.snapped += snapped.size()
		if pass_i > 0 and snapped.is_empty():
			break
		var t2: int = Time.get_ticks_usec()
		var loose: Array = _strain_islands(snapped)
		if pass_i == 0:
			loose.append_array(_local_islands(lo - Vector3i.ONE, hi + Vector3i.ONE))
		stats.islands_ms += (Time.get_ticks_usec() - t2) / 1000.0
		if loose.is_empty():
			break
		var cut_lo: Vector3i = grid.size
		var cut_hi := Vector3i(-1, -1, -1)
		for isl: Dictionary in loose:
			cut_lo = cut_lo.min(isl.lo)
			cut_hi = cut_hi.max(isl.hi)
		stats.pieces += _cut_loose(loose, push, quiet)
		strain.refresh(cut_lo, cut_hi)
		dirty_lo = dirty_lo.min(cut_lo)
		dirty_hi = dirty_hi.max(cut_hi)
	var t3: int = Time.get_ticks_usec()
	_remesh(dirty_lo - Vector3i.ONE, dirty_hi + Vector3i.ONE)
	stats.mesh_ms = (Time.get_ticks_usec() - t3) / 1000.0
	stats.ms = (Time.get_ticks_usec() - t0) / 1000.0
	applied.emit(stats)
	return stats


## Layer 3: a falling piece breaks into a few pieces (Voronoi cells around seeded
## points); slivers turn into chips. Same seed -> same split on every peer.
func crumble(piece_id: int, seed: int, quiet: bool = false) -> void:
	var p: VoxelPiece = pieces.get(piece_id)
	if p == null:
		return
	_log.append([CMD_CRUMBLE, piece_id, seed])
	var g: VoxelGrid = p.grid
	var solid := PackedInt32Array()
	for i: int in g.data.size():
		if g.data[i] != 0:
			solid.push_back(i)
	var n_parts: int = clampi(solid.size() / maxi(tuning.crumble_voxels_per_piece, 1), 2, 8)
	var rng := RandomNumberGenerator.new()
	rng.seed = seed
	var seeds: Array[Vector3] = []
	for k: int in n_parts:
		seeds.append(Vector3(g.coords(solid[rng.randi_range(0, solid.size() - 1)])))
	var groups: Array = []
	for k: int in n_parts:
		groups.append(PackedInt32Array())
	for i: int in solid:
		var v := Vector3(g.coords(i))
		var best: int = 0
		var bd: float = INF
		for k: int in n_parts:
			var d: float = v.distance_squared_to(seeds[k])
			if d < bd:
				bd = d
				best = k
		(groups[best] as PackedInt32Array).push_back(i)
	var xf: Transform3D = p.global_transform
	var lin: Vector3 = p.linear_velocity
	var ang: Vector3 = p.angular_velocity
	pieces.erase(piece_id)
	p.queue_free()
	for grp: PackedInt32Array in groups:
		# Each Voronoi part can itself be in several bits; split by connectivity.
		for part: PackedInt32Array in _components(g, grp):
			var bytes := PackedByteArray()
			for i: int in part:
				bytes.push_back(g.data[i])
			var sub: VoxelGrid = g.extract(part, bytes)
			# extract() keeps the pattern origin; the part's offset inside the body is
			# the difference, which places it in the world.
			var off: Vector3 = sub.origin - g.origin
			var world_xf := Transform3D(xf.basis, xf * off)
			if part.size() < tuning.min_body_voxels or pieces.size() >= tuning.max_bodies:
				if not quiet:
					_chips_from_grid(sub, world_xf, lin, rng.randi())
				continue
			var np: VoxelPiece = _spawn_piece(sub, world_xf, sub.origin)
			if simulate:
				np.linear_velocity = lin * 0.6 + Vector3(rng.randf_range(-0.6, 0.6), 0.4, rng.randf_range(-0.6, 0.6))
				np.angular_velocity = ang * 0.5 + Vector3(rng.randf_range(-2, 2), rng.randf_range(-2, 2), rng.randf_range(-2, 2))
	if not quiet:
		_spawn_dust(xf.origin, 1.2)
	applied.emit({"cmd": "crumble", "piece": piece_id})


## Host: transforms of all moving pieces, for clients ([id, Transform3D] pairs).
func snapshot() -> Array:
	var out: Array = []
	var ids: Array = pieces.keys()
	ids.sort()
	for id: int in ids:
		var p: VoxelPiece = pieces[id]
		if not p.sleeping and not p.freeze:
			out.append([id, p.global_transform])
	return out


## Client: queue a snapshot for interpolation.
func apply_snapshot(t: float, snap: Array) -> void:
	for e: Array in snap:
		var p: VoxelPiece = pieces.get(int(e[0]))
		if p:
			p.push_snapshot(t, e[1])


func follow_snapshots(now: float, delay: float) -> void:
	for p: VoxelPiece in pieces.values():
		p.follow(now, delay)


## Same bytes and same pieces -> same number on every peer.
func checksum() -> int:
	var ids: Array = pieces.keys()
	ids.sort()
	var h: int = grid.checksum()
	for id: int in ids:
		h = hash([h, id, (pieces[id] as VoxelPiece).grid.checksum()])
	return h


# ------------------------------------------------------------------ islands

## Strain islands: cells the load trace can no longer reach. Each connected bit becomes
## an island; if it snapped off through a link that was only a little overloaded it
## keeps a hinge there (layer 2).
func _strain_islands(snapped: Array) -> Array:
	var out: Array = []
	if snapped.is_empty():
		return out
	var cells := PackedInt32Array()
	for ci: int in strain.ccount:
		if strain.solid[ci] > 0 and strain.cost[ci] == INF:
			cells.push_back(ci)
	if cells.is_empty():
		return out
	var idx := PackedInt32Array()
	var cs: int = strain.cs
	for ci: int in cells:
		var c0: Vector3i = strain.cell_coords(ci) * cs
		var c1: Vector3i = (c0 + Vector3i.ONE * cs).min(grid.size)
		for z: int in range(c0.z, c1.z):
			for y: int in range(c0.y, c1.y):
				for x: int in range(c0.x, c1.x):
					var i: int = grid.index(x, y, z)
					if grid.data[i] != 0:
						idx.push_back(i)
	for part: PackedInt32Array in _components(grid, idx):
		var isl: Dictionary = _island_info(part)
		isl.hinge = _find_hinge(part, snapped)
		out.append(isl)
	return out


## Bits cut off by the hole itself (a chip, a post sliced through): flood fill from
## voxels around the hole; whatever can't reach an anchored voxel is loose.
func _local_islands(lo: Vector3i, hi: Vector3i) -> Array:
	var out: Array = []
	lo = lo.clamp(Vector3i.ZERO, grid.size - Vector3i.ONE)
	hi = hi.clamp(Vector3i.ZERO, grid.size - Vector3i.ONE)
	if _mark.size() != grid.data.size():
		_mark.resize(grid.data.size())
	_mark.fill(0)
	var cap: int = 6000
	for z: int in range(lo.z, hi.z + 1):
		for y: int in range(lo.y, hi.y + 1):
			for x: int in range(lo.x, hi.x + 1):
				var s: int = grid.index(x, y, z)
				if grid.data[s] == 0 or _mark[s] != 0:
					continue
				var found: Array = _flood(s, cap)
				var visited: PackedInt32Array = found[0]
				var supported: bool = found[1]
				for j: int in visited:
					_mark[j] = 2 if supported else 3
				if not supported:
					out.append(_island_info(visited))
	return out


## Flood fill from voxel s through solid voxels, never across a snapped strain link.
## Returns [visited, supported]; stops early once it reaches an anchor, a voxel
## already proven supported, or `cap` voxels (big enough to count as attached).
func _flood(s: int, cap: int) -> Array:
	var visited := PackedInt32Array()
	var stack := PackedInt32Array([s])
	if _seen.size() != grid.data.size():
		_seen.resize(grid.data.size())
		_seen.fill(0)
		_stamp = 0
	_stamp += 1
	_seen[s] = _stamp
	var sx: int = grid.size.x
	var sxy: int = sx * grid.size.y
	while not stack.is_empty():
		var i: int = stack[stack.size() - 1]
		stack.resize(stack.size() - 1)
		visited.push_back(i)
		if grid.anchor[i] or _mark[i] == 2 or visited.size() >= cap:
			return [visited, true]
		var v: Vector3i = grid.coords(i)
		# Down last so it is tried first (columns prove support fastest that way).
		for k: int in [2, 0, 1, 4, 5, 3]:
			var axis: int = k >> 1
			var plus: bool = (k & 1) == 0
			var w: Vector3i = v
			w[axis] += 1 if plus else -1
			if w[axis] < 0 or w[axis] >= grid.size[axis]:
				continue
			var j: int = w.x + w.y * sx + w.z * sxy
			if grid.data[j] == 0 or _seen[j] == _stamp or _mark[j] == 3:
				continue
			if strain.crosses_broken(v, axis, plus):
				continue
			_seen[j] = _stamp
			stack.push_back(j)
	return [visited, false]


## Splits a set of voxel indices into face-connected parts (in index order).
func _components(g: VoxelGrid, idx: PackedInt32Array) -> Array:
	var inset: Dictionary = {}
	for i: int in idx:
		inset[i] = true
	var parts: Array = []
	var sorted := idx.duplicate()
	sorted.sort()
	for s: int in sorted:
		if not inset.has(s) or inset[s] == false:
			continue
		var part := PackedInt32Array()
		var stack := PackedInt32Array([s])
		inset[s] = false
		while not stack.is_empty():
			var i: int = stack[stack.size() - 1]
			stack.resize(stack.size() - 1)
			part.push_back(i)
			var v: Vector3i = g.coords(i)
			for k: int in 6:
				var axis: int = k >> 1
				var w: Vector3i = v
				w[axis] += 1 if (k & 1) == 0 else -1
				if not g.inside(w):
					continue
				var j: int = g.index(w.x, w.y, w.z)
				if inset.get(j, false):
					inset[j] = false
					stack.push_back(j)
		part.sort()
		parts.append(part)
	return parts


func _island_info(part: PackedInt32Array) -> Dictionary:
	var lo := grid.size
	var hi := Vector3i(-1, -1, -1)
	for i: int in part:
		var v: Vector3i = grid.coords(i)
		lo = lo.min(v)
		hi = hi.max(v)
	return {"idx": part, "lo": lo, "hi": hi, "hinge": {}}


## A hinge where the island snapped off through links loaded less than hinge_ratio
## times their strength: point = middle of those links, axis = along them (or across
## the drop if there is just one).
func _find_hinge(part: PackedInt32Array, snapped: Array) -> Dictionary:
	var cells: Dictionary = {}
	for i: int in part:
		cells[strain.cell_of_voxel(grid.coords(i))] = true
	var pts: Array[Vector3] = []
	var worst: float = 0.0
	for e: Array in snapped:
		var bond: int = e[0]
		var a: int = bond / 3
		var axis: int = bond % 3
		var bc: Vector3i = strain.cell_coords(a)
		bc[axis] += 1
		if bc[axis] >= strain.cdim[axis]:
			continue
		var b: int = strain.cell_index(bc)
		var a_in: bool = cells.has(a)
		var b_in: bool = cells.has(b)
		if a_in == b_in:
			continue
		# The other side must still be standing.
		var other: int = b if a_in else a
		if strain.cost[other] == INF:
			continue
		if float(e[1]) > tuning.hinge_ratio:
			return {}   # one hard snap anywhere on the edge: it just drops
		worst = maxf(worst, float(e[1]))
		pts.append(strain.bond_point(bond))
	if pts.is_empty():
		return {}
	var mid := Vector3.ZERO
	for p: Vector3 in pts:
		mid += p
	mid /= pts.size()
	var axis_v := Vector3.ZERO
	var far: float = 0.0
	for p: Vector3 in pts:
		for q: Vector3 in pts:
			if p.distance_to(q) > far:
				far = p.distance_to(q)
				axis_v = (q - p)
	if far < grid.voxel_size * strain.cs * 1.5:
		# One spot: swing across the drop, away from where it hangs.
		var com := Vector3.ZERO
		for i: int in part:
			com += grid.voxel_center(grid.coords(i))
		com /= part.size()
		var out := com - mid
		out.y = 0.0
		axis_v = Vector3.UP.cross(out) if out.length() > 0.01 else Vector3.RIGHT
	return {"point": mid, "axis": axis_v.normalized(), "ratio": worst}


## Removes loose islands from the grid and turns them into pieces or chips.
func _cut_loose(loose: Array, push: Vector3, quiet: bool) -> int:
	var made: int = 0
	for isl: Dictionary in loose:
		var idx: PackedInt32Array = isl.idx
		var bytes: PackedByteArray = grid.take(idx)
		var sub: VoxelGrid = grid.extract(idx, bytes)
		if idx.size() < tuning.min_body_voxels or pieces.size() >= tuning.max_bodies:
			if not quiet:
				_chips_from_grid(sub, Transform3D(Basis(), sub.origin), push, idx.size())
			continue
		var p: VoxelPiece = _spawn_piece(sub, Transform3D(Basis(), sub.origin), sub.origin)
		made += 1
		var h: Dictionary = isl.hinge
		if not h.is_empty():
			p.attach_hinge(h.point, h.axis)
		elif simulate:
			p.linear_velocity = push * 0.6
	return made


func _spawn_piece(sub: VoxelGrid, xf: Transform3D, pattern_origin: Vector3) -> VoxelPiece:
	var p := VoxelPiece.new()
	var id: int = _next_piece
	_next_piece += 1
	# Pattern stays where it was in the world when the piece broke off.
	var g := VoxelGrid.new(sub.size, sub.voxel_size, pattern_origin)
	g.data = sub.data
	g.materials = sub.materials
	p.setup(id, g, tuning, materials, simulate)
	_pieces_root.add_child(p)
	p.global_transform = xf
	pieces[id] = p
	if simulate:
		p.landed_hard.connect(_on_piece_landed)
		p.struck.connect(_on_piece_struck)
	return p


func _on_piece_landed(p: VoxelPiece, _speed: float) -> void:
	if p.voxel_count() >= tuning.min_body_voxels * 2 and p.hinge == null:
		crumble_requested.emit(p.piece_id)


func _on_piece_struck(p: VoxelPiece, point: Vector3, speed: float) -> void:
	var r: float = minf(speed * sqrt(float(p.voxel_count())) * tuning.chain_carve_scale, tuning.carve_max)
	if r >= tuning.carve_base and touches(point, r):
		carve_requested.emit(point, r, p.linear_velocity.normalized())


# ------------------------------------------------------------------ meshes

func _rebuild_all() -> void:
	for e: Dictionary in _chunks.values():
		(e.mesh as Node).queue_free()
	_chunks.clear()
	strain = VoxelStrain.new(grid, tuning)
	strain.calibrate(tuning.design_margin)
	_chunk_dims = Vector3i(ceili(grid.size.x / float(CHUNK)), ceili(grid.size.y / float(CHUNK)), ceili(grid.size.z / float(CHUNK)))
	_remesh(Vector3i.ZERO, grid.size - Vector3i.ONE)


func _remesh(lo: Vector3i, hi: Vector3i) -> void:
	var clo := (lo.clamp(Vector3i.ZERO, grid.size - Vector3i.ONE)) / CHUNK
	var chi := (hi.clamp(Vector3i.ZERO, grid.size - Vector3i.ONE)) / CHUNK
	for cz: int in range(clo.z, chi.z + 1):
		for cy: int in range(clo.y, chi.y + 1):
			for cx: int in range(clo.x, chi.x + 1):
				_mesh_chunk(Vector3i(cx, cy, cz))


func _mesh_chunk(c: Vector3i) -> void:
	var v0: Vector3i = c * CHUNK
	var n: Vector3i = (v0 + Vector3i.ONE * CHUNK).min(grid.size) - v0
	var pad: PackedByteArray = VoxelGreedyMesher.padded(grid, v0, n)
	var surfaces: Dictionary = VoxelGreedyMesher.mesh(pad, n, grid.voxel_size, grid.origin + Vector3(v0) * grid.voxel_size)
	var e: Dictionary = _chunks.get(c, {})
	if e.is_empty():
		var mi := MeshInstance3D.new()
		mi.name = "Chunk_%d_%d_%d" % [c.x, c.y, c.z]
		mi.set_instance_shader_parameter("tint_amount", 1.0)
		add_child(mi)
		var body := StaticBody3D.new()
		body.set_meta(&"voxel_structure", self)
		var shape := CollisionShape3D.new()
		body.add_child(shape)
		mi.add_child(body)
		e = {"mesh": mi, "body": body, "shape": shape}
		_chunks[c] = e
	(e.mesh as MeshInstance3D).mesh = VoxelGreedyMesher.to_array_mesh(surfaces, grid, materials) if not surfaces.is_empty() else null
	var faces: PackedVector3Array = VoxelGreedyMesher.to_faces(surfaces)
	if faces.is_empty():
		(e.shape as CollisionShape3D).shape = null
	else:
		var sh := ConcavePolygonShape3D.new()
		sh.set_faces(faces)
		(e.shape as CollisionShape3D).shape = sh


# ------------------------------------------------------------------ effects

func _spawn_chips(removed: PackedInt32Array, old: PackedByteArray, push: Vector3, seed: int) -> void:
	var n: int = mini(removed.size(), tuning.debris_per_carve)
	if n == 0:
		return
	var pts := PackedVector3Array()
	var cols := PackedColorArray()
	var step: float = removed.size() / float(n)
	for k: int in n:
		var j: int = int(k * step)
		pts.push_back(grid.voxel_center(grid.coords(removed[j])))
		cols.push_back(_colors.get(old[j] & VoxelGrid.MAT_MASK, Color.GRAY))
	var d := VoxelDebris.new()
	add_child(d)
	d.setup(pts, cols, push, floor_y, tuning, seed)
	if removed.size() > 40:
		_spawn_dust(pts[0], clampf(removed.size() / 400.0, 0.4, 1.0))


func _chips_from_grid(g: VoxelGrid, xf: Transform3D, push: Vector3, seed: int) -> void:
	var pts := PackedVector3Array()
	var cols := PackedColorArray()
	var total: int = 0
	for i: int in g.data.size():
		if g.data[i] != 0:
			total += 1
	var every: int = maxi(1, total / maxi(tuning.debris_per_carve, 1))
	var k: int = 0
	for i: int in g.data.size():
		var b: int = g.data[i]
		if b == 0:
			continue
		k += 1
		if k % every != 0:
			continue
		var local: Vector3 = (Vector3(g.coords(i)) + Vector3.ONE * 0.5) * g.voxel_size
		pts.push_back(xf * local)
		cols.push_back(_colors.get(b & VoxelGrid.MAT_MASK, Color.GRAY))
	if pts.is_empty():
		return
	var d := VoxelDebris.new()
	add_child(d)
	d.setup(pts, cols, push, floor_y, tuning, seed)


func _spawn_dust(at: Vector3, amount: float) -> void:
	if tuning.dust_per_carve <= 0.0:
		return
	var dust := FogVolume.new()
	dust.size = Vector3(1.6, 1.4, 1.6) * (0.6 + amount)
	dust.position = at
	var fm := FogMaterial.new()
	fm.density = 0.5 * amount * tuning.dust_per_carve
	fm.albedo = Color(0.55, 0.48, 0.4)
	fm.edge_fade = 0.7
	dust.material = fm
	add_child(dust)
	var tw := dust.create_tween()
	tw.set_parallel(true)
	tw.tween_property(fm, "density", 0.0, 2.5).set_ease(Tween.EASE_IN)
	tw.tween_property(dust, "size", dust.size * 1.8, 2.5)
	tw.chain().tween_callback(dust.queue_free)


func _base_color(key: StringName) -> Color:
	var m: Material = materials.get(key)
	if m is ShaderMaterial:
		var c: Variant = (m as ShaderMaterial).get_shader_parameter("color_a")
		if c is Color:
			return c
	return Color(0.5, 0.45, 0.4)
