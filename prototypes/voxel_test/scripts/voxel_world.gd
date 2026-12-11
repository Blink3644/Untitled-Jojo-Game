class_name VoxelWorld
extends Node3D
## A small destructible voxel room.
##
## Storage is one dense byte grid (fine for a room; an open area would need chunked storage).
## Rendering and collision are split into chunks, so a hit only remeshes the chunks it touches.
## Carving is deterministic, so the host only needs to send "carve at P with radius R" and every
## peer applies the same edit locally (The Finals style: host decides, clients replay results).

signal remesh_finished(stats: Dictionary)
## A piece the last hit cut loose: {idx: PackedInt32Array, ids: PackedByteArray, lo: Vector3i, hi: Vector3i}.
signal islands_detached(island: Dictionary)

const ISLAND_SEARCH_CAP: int = 40000  # bigger than this counts as "still attached"

enum Mat { BRICK, PLASTER, WOOD, CONCRETE, BEDROCK }
const MAT_COLORS: Array[Color] = [
	Color(0.55, 0.25, 0.18), Color(0.82, 0.78, 0.68), Color(0.45, 0.30, 0.17),
	Color(0.55, 0.55, 0.55), Color(0.2, 0.2, 0.22),
]

var settings: VoxelTestSettings
var size: Vector3i                 # in voxels, multiple of chunk_size
var chunk_counts: Vector3i
var voxels := PackedByteArray()
var palette := PackedColorArray()
var material: StandardMaterial3D

var _chunks: Dictionary = {}       # Vector3i -> {mesh: MeshInstance3D, body: StaticBody3D, shape: CollisionShape3D, gen: int}
var _results: Array = []           # finished worker jobs, guarded by _mutex
var _mutex := Mutex.new()
var _pending: int = 0
var _job: Dictionary = {}          # timing of the current remesh batch
var _carve_log: Array[PackedFloat32Array] = []
var _hit_supported: bool = false
var _mark := PackedByteArray()     # connectivity scratch: 0 unseen, 1 in current search, 2 supported

## Totals for the report.
var stats := {"triangles": 0, "chunks_meshed": 0}


func setup(p_settings: VoxelTestSettings) -> void:
	settings = p_settings
	material = GreedyMesher.make_material()
	_build_palette()
	_generate_room()


func world_to_voxel(p: Vector3) -> Vector3i:
	var local: Vector3 = (p - position) / settings.voxel_size
	return Vector3i(floori(local.x), floori(local.y), floori(local.z))


func get_voxel(v: Vector3i) -> int:
	if v.x < 0 or v.y < 0 or v.z < 0 or v.x >= size.x or v.y >= size.y or v.z >= size.z:
		return 0
	return voxels[v.x + v.y * size.x + v.z * size.x * size.y]


## Builds every chunk synchronously. Returns milliseconds spent.
func build_all() -> Dictionary:
	var t0: int = Time.get_ticks_usec()
	var mesh_us: int = 0
	var coll_us: int = 0
	for cz: int in chunk_counts.z:
		for cy: int in chunk_counts.y:
			for cx: int in chunk_counts.x:
				var c := Vector3i(cx, cy, cz)
				var t1: int = Time.get_ticks_usec()
				var arrays: Array = _mesh_chunk_data(c, _extract_padded(c))
				mesh_us += Time.get_ticks_usec() - t1
				var t2: int = Time.get_ticks_usec()
				_apply_chunk(c, arrays, _chunk_gen(c))
				coll_us += Time.get_ticks_usec() - t2
	return {
		"total_ms": (Time.get_ticks_usec() - t0) / 1000.0,
		"mesh_ms": mesh_us / 1000.0,
		"apply_ms": coll_us / 1000.0,
		"chunks": chunk_counts.x * chunk_counts.y * chunk_counts.z,
		"triangles": stats.triangles,
	}


## Removes a sphere of voxels and queues the touched chunks for remeshing.
## Returns timings for the synchronous part.
func carve(center: Vector3, radius_m: float) -> Dictionary:
	var t0: int = Time.get_ticks_usec()
	_carve_log.push_back(PackedFloat32Array([center.x, center.y, center.z, radius_m]))
	var c: Vector3 = (center - position) / settings.voxel_size
	var r: float = radius_m / settings.voxel_size
	var lo := Vector3i(maxi(floori(c.x - r), 0), maxi(floori(c.y - r), 1), maxi(floori(c.z - r), 0))
	var hi := Vector3i(mini(ceili(c.x + r), size.x - 1), mini(ceili(c.y + r), size.y - 1), mini(ceili(c.z + r), size.z - 1))
	var r2: float = r * r
	var removed: int = 0
	var sxy: int = size.x * size.y
	for z: int in range(lo.z, hi.z + 1):
		var dz: float = z + 0.5 - c.z
		for y: int in range(lo.y, hi.y + 1):
			var dy: float = y + 0.5 - c.y
			var row: int = y * size.x + z * sxy
			for x: int in range(lo.x, hi.x + 1):
				var dx: float = x + 0.5 - c.x
				if dx * dx + dy * dy + dz * dz <= r2:
					var idx: int = row + x
					if voxels[idx] != 0:
						voxels[idx] = 0
						removed += 1
	var carve_us: int = Time.get_ticks_usec() - t0
	if removed == 0:
		return {"removed": 0, "carve_ms": carve_us / 1000.0, "chunks": 0}
	# Anything the hit cut loose falls as debris instead of floating.
	var t_conn: int = Time.get_ticks_usec()
	var islands: Array[Dictionary] = _detach_islands(lo - Vector3i.ONE, hi + Vector3i.ONE)
	var conn_us: int = Time.get_ticks_usec() - t_conn
	var island_voxels: int = 0
	for isl: Dictionary in islands:
		island_voxels += (isl.idx as PackedInt32Array).size()
		lo = Vector3i(mini(lo.x, isl.lo.x), mini(lo.y, isl.lo.y), mini(lo.z, isl.lo.z))
		hi = Vector3i(maxi(hi.x, isl.hi.x), maxi(hi.y, isl.hi.y), maxi(hi.z, isl.hi.z))
		islands_detached.emit(isl)
	# Chunks whose padded border saw the change also need a remesh.
	var cs: int = settings.chunk_size
	var clo := Vector3i(maxi((lo.x - 1) / cs, 0), maxi((lo.y - 1) / cs, 0), maxi((lo.z - 1) / cs, 0))
	var chi := Vector3i(mini((hi.x + 1) / cs, chunk_counts.x - 1), mini((hi.y + 1) / cs, chunk_counts.y - 1), mini((hi.z + 1) / cs, chunk_counts.z - 1))
	var dirty: Array[Vector3i] = []
	for cz: int in range(clo.z, chi.z + 1):
		for cy: int in range(clo.y, chi.y + 1):
			for cx: int in range(clo.x, chi.x + 1):
				dirty.push_back(Vector3i(cx, cy, cz))
	var t1: int = Time.get_ticks_usec()
	_remesh(dirty)
	return {
		"removed": removed,
		"carve_ms": carve_us / 1000.0,
		"queue_ms": (Time.get_ticks_usec() - t1) / 1000.0,
		"chunks": dirty.size(),
		"connectivity_ms": conn_us / 1000.0,
		"islands": islands.size(),
		"island_voxels": island_voxels,
	}


## Marches a ray through the voxel grid. Returns the first solid point, or null.
func raycast(from: Vector3, dir: Vector3, max_dist: float) -> Variant:
	var step: float = settings.voxel_size * 0.5
	var d: Vector3 = dir.normalized()
	var t: float = 0.0
	while t <= max_dist:
		var p: Vector3 = from + d * t
		if get_voxel(world_to_voxel(p)) != 0:
			return p
		t += step
	return null


## Every carve since the last repair, packed for a late joiner (16 bytes per hit).
func carve_log_bytes() -> PackedByteArray:
	var out := PackedByteArray()
	for e: PackedFloat32Array in _carve_log:
		out.append_array(e.to_byte_array())
	return out


func is_busy() -> bool:
	return _pending > 0


## Finds solid voxels next to the hit that no longer reach bedrock (y == 0), removes them from
## the grid and returns them. Depth-first search that tries "down" first, so attached walls
## prove support in about one wall-height of steps; real islands are explored completely.
func _detach_islands(lo: Vector3i, hi: Vector3i) -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	var sx: int = size.x
	var sy: int = size.y
	var sz: int = size.z
	var sxy: int = sx * sy
	if _mark.size() != voxels.size():
		_mark.resize(voxels.size())
		_mark.fill(0)
	var supported_list := PackedInt32Array()
	var stack := PackedInt32Array()
	stack.resize(ISLAND_SEARCH_CAP * 6 + 6)
	lo = lo.clamp(Vector3i.ZERO, size - Vector3i.ONE)
	hi = hi.clamp(Vector3i.ZERO, size - Vector3i.ONE)
	for z: int in range(lo.z, hi.z + 1):
		for y: int in range(maxi(lo.y, 1), hi.y + 1):
			for x: int in range(lo.x, hi.x + 1):
				var seed_i: int = x + y * sx + z * sxy
				if voxels[seed_i] == 0 or _mark[seed_i] != 0:
					continue
				# Search from this seed.
				var visited := PackedInt32Array()
				var top: int = 0
				stack[top] = seed_i
				top += 1
				_mark[seed_i] = 1
				var supported: bool = false
				_hit_supported = false
				while top > 0:
					top -= 1
					var i: int = stack[top]
					visited.push_back(i)
					var vy: int = (i / sx) % sy
					if vy == 0 or visited.size() >= ISLAND_SEARCH_CAP:
						supported = true
						break
					var vx: int = i % sx
					var vz: int = i / sxy
					# Pushed last = popped first, so "down" goes last.
					if vy + 1 < sy:
						top = _push(i + sx, stack, top)
					if vx + 1 < sx:
						top = _push(i + 1, stack, top)
					if vx > 0:
						top = _push(i - 1, stack, top)
					if vz + 1 < sz:
						top = _push(i + sxy, stack, top)
					if vz > 0:
						top = _push(i - sxy, stack, top)
					top = _push(i - sx, stack, top)
					if _hit_supported:
						supported = true
						break
				# Anything still on the stack was marked but not visited; clear it too.
				for k: int in top:
					var j: int = stack[k]
					if _mark[j] == 1:
						_mark[j] = 0
				if supported:
					for j: int in visited:
						_mark[j] = 2
					supported_list.append_array(visited)
				else:
					var ids := PackedByteArray()
					ids.resize(visited.size())
					var ilo := Vector3i(sx, sy, sz)
					var ihi := Vector3i(-1, -1, -1)
					for k: int in visited.size():
						var j: int = visited[k]
						ids[k] = voxels[j]
						voxels[j] = 0
						_mark[j] = 0
						var v := Vector3i(j % sx, (j / sx) % sy, j / sxy)
						ilo = Vector3i(mini(ilo.x, v.x), mini(ilo.y, v.y), mini(ilo.z, v.z))
						ihi = Vector3i(maxi(ihi.x, v.x), maxi(ihi.y, v.y), maxi(ihi.z, v.z))
					out.push_back({"idx": visited, "ids": ids, "lo": ilo, "hi": ihi})
	for j: int in supported_list:
		_mark[j] = 0
	return out


func _push(j: int, stack: PackedInt32Array, top: int) -> int:
	if voxels[j] == 0:
		return top
	var m: int = _mark[j]
	if m == 2:
		_hit_supported = true  # touches something already proven supported
		return top
	if m == 1:
		return top
	if top >= stack.size():
		_hit_supported = true
		return top
	_mark[j] = 1
	stack[top] = j
	return top + 1


# --- internals ---------------------------------------------------------------

func _build_palette() -> void:
	palette.resize(256)
	palette[0] = Color.BLACK
	var shades: int = settings.shades_per_material
	for m: int in MAT_COLORS.size():
		for s: int in shades:
			var k: float = 1.0 + (float(s) - float(shades - 1) * 0.5) * 0.06
			var col: Color = MAT_COLORS[m] * k
			col.a = 1.0
			palette[_id(m, s)] = col


func _id(mat: int, shade: int) -> int:
	return 1 + mat * settings.shades_per_material + shade


func _shade_at(x: int, y: int, z: int) -> int:
	# Deterministic hash, so every peer builds the same room.
	var h: int = (x * 73856093) ^ (y * 19349663) ^ (z * 83492791)
	return absi(h) % settings.shades_per_material


func _generate_room() -> void:
	var vs: float = settings.voxel_size
	var wt: int = roundi(settings.wall_thickness_m / vs)
	var k: float = 0.1 / vs  # layout below is authored in 0.1 m units
	var inner := Vector3i(roundi(settings.room_size_m.x / vs), roundi(settings.room_size_m.y / vs), roundi(settings.room_size_m.z / vs))
	var need := Vector3i(inner.x + 2 * wt, inner.y + wt, inner.z + 2 * wt)
	var cs: int = settings.chunk_size
	chunk_counts = Vector3i(ceili(need.x / float(cs)), ceili(need.y / float(cs)), ceili(need.z / float(cs)))
	size = chunk_counts * cs
	voxels.resize(size.x * size.y * size.z)
	voxels.fill(0)
	var sxy: int = size.x * size.y
	for z: int in need.z:
		for y: int in need.y:
			for x: int in need.x:
				var mat: int = -1
				var in_wall: bool = x < wt or z < wt or x >= need.x - wt or z >= need.z - wt
				if y == 0:
					mat = Mat.BEDROCK
				elif y < wt:
					mat = Mat.WOOD
				elif in_wall:
					# Plaster on the inside face, brick behind it.
					var inner_face: bool = x == wt - 1 or z == wt - 1 or x == need.x - wt or z == need.z - wt
					mat = Mat.PLASTER if inner_face else Mat.BRICK
					# A window in the +x wall.
					if x >= need.x - wt and y > roundi(12 * k) and y < roundi(28 * k) and z > need.z / 2 - roundi(10 * k) and z < need.z / 2 + roundi(10 * k):
						mat = -1
				if mat >= 0:
					voxels[x + y * size.x + z * sxy] = _id(mat, _shade_at(x, y, z))
	# Two concrete pillars and a few wooden crates.
	var p4: int = roundi(4 * k)
	_fill_box(Vector3i(need.x / 3, wt, need.z / 3), Vector3i(p4, inner.y, p4), Mat.CONCRETE)
	_fill_box(Vector3i(2 * need.x / 3, wt, 2 * need.z / 3), Vector3i(p4, inner.y, p4), Mat.CONCRETE)
	_fill_box(Vector3i(wt + roundi(6 * k), wt, wt + roundi(6 * k)), Vector3i.ONE * roundi(8 * k), Mat.WOOD)
	_fill_box(Vector3i(wt + roundi(6 * k), wt + roundi(8 * k), wt + roundi(6 * k)), Vector3i.ONE * roundi(6 * k), Mat.WOOD)
	_fill_box(Vector3i(need.x - wt - roundi(16 * k), wt, wt + roundi(10 * k)), Vector3i(roundi(10 * k), roundi(7 * k), roundi(10 * k)), Mat.WOOD)


func _fill_box(at: Vector3i, box: Vector3i, mat: int) -> void:
	var sxy: int = size.x * size.y
	for z: int in range(at.z, at.z + box.z):
		for y: int in range(at.y, at.y + box.y):
			for x: int in range(at.x, at.x + box.x):
				voxels[x + y * size.x + z * sxy] = _id(mat, _shade_at(x, y, z))


func _chunk_gen(c: Vector3i) -> int:
	if not _chunks.has(c):
		return 0
	return _chunks[c].gen


## Copies a chunk plus a one-voxel border out of the world grid.
func _extract_padded(c: Vector3i) -> PackedByteArray:
	var cs: int = settings.chunk_size
	var p: int = cs + 2
	var out := PackedByteArray()
	out.resize(p * p * p)
	var o: Vector3i = c * cs - Vector3i.ONE
	var sxy: int = size.x * size.y
	for z: int in p:
		var wz: int = o.z + z
		if wz < 0 or wz >= size.z:
			continue
		for y: int in p:
			var wy: int = o.y + y
			if wy < 0 or wy >= size.y:
				continue
			var dst: int = y * p + z * p * p
			var src: int = wy * size.x + wz * sxy
			var x0: int = maxi(0, -o.x)
			var x1: int = mini(p, size.x - o.x)
			for x: int in range(x0, x1):
				out[dst + x] = voxels[src + o.x + x]
	return out


func _mesh_chunk_data(c: Vector3i, padded: PackedByteArray) -> Array:
	var cs: int = settings.chunk_size
	var origin: Vector3 = Vector3(c * cs) * settings.voxel_size
	return GreedyMesher.mesh_padded(padded, Vector3i(cs, cs, cs), palette, settings.voxel_size, origin)


func _remesh(dirty: Array[Vector3i]) -> void:
	if _pending == 0:
		_job = {"start_us": Time.get_ticks_usec(), "chunks": 0, "worker_us": 0, "apply_us": 0}
	for c: Vector3i in dirty:
		var gen: int = _chunk_gen(c) + 1
		if _chunks.has(c):
			_chunks[c].gen = gen
		var padded: PackedByteArray = _extract_padded(c)
		_pending += 1
		_job.chunks += 1
		if settings.remesh_on_threads:
			WorkerThreadPool.add_task(_worker_mesh.bind(c, padded, gen), false, "voxel remesh")
		else:
			_worker_mesh(c, padded, gen)


func _worker_mesh(c: Vector3i, padded: PackedByteArray, gen: int) -> void:
	if settings == null:
		return  # world freed while the task was queued (quitting)
	var t0: int = Time.get_ticks_usec()
	var arrays: Array = _mesh_chunk_data(c, padded)
	var faces := PackedVector3Array()
	if settings.build_collision:
		faces = GreedyMesher.arrays_to_faces(arrays)
	var dt: int = Time.get_ticks_usec() - t0
	_mutex.lock()
	_results.push_back([c, arrays, faces, gen, dt])
	_mutex.unlock()


func _process(_delta: float) -> void:
	flush_results()


## Applies finished worker results on the main thread. Public so benchmarks can pump it.
func flush_results() -> void:
	if _pending == 0:
		return
	_mutex.lock()
	var done: Array = _results
	_results = []
	_mutex.unlock()
	for r: Array in done:
		var t0: int = Time.get_ticks_usec()
		var c: Vector3i = r[0]
		if r[3] >= _chunk_gen(c):
			_apply_chunk(c, r[1], r[3], r[2])
		_job.apply_us += Time.get_ticks_usec() - t0
		_job.worker_us += r[4]
		_pending -= 1
	if _pending == 0 and not done.is_empty():
		remesh_finished.emit({
			"chunks": _job.chunks,
			"latency_ms": (Time.get_ticks_usec() - _job.start_us) / 1000.0,
			"worker_ms": _job.worker_us / 1000.0,
			"apply_ms": _job.apply_us / 1000.0,
		})


func _apply_chunk(c: Vector3i, arrays: Array, gen: int, faces: PackedVector3Array = PackedVector3Array()) -> void:
	var entry: Dictionary
	if _chunks.has(c):
		entry = _chunks[c]
	else:
		var mi := MeshInstance3D.new()
		mi.name = "Chunk_%d_%d_%d" % [c.x, c.y, c.z]
		add_child(mi)
		var body := StaticBody3D.new()
		var shape := CollisionShape3D.new()
		body.add_child(shape)
		mi.add_child(body)
		entry = {"mesh": mi, "body": body, "shape": shape, "gen": gen, "tris": 0}
		_chunks[c] = entry
	entry.gen = gen
	var old_tris: int = entry.tris
	var mesh: ArrayMesh = GreedyMesher.arrays_to_mesh(arrays, material)
	entry.mesh.mesh = mesh
	var tris: int = 0 if arrays.is_empty() else (arrays[3] as PackedInt32Array).size() / 3
	entry.tris = tris
	stats.triangles += tris - old_tris
	stats.chunks_meshed += 1
	if settings.build_collision:
		if faces.is_empty() and not arrays.is_empty():
			faces = GreedyMesher.arrays_to_faces(arrays)
		if faces.is_empty():
			entry.shape.shape = null
		else:
			var shape := ConcavePolygonShape3D.new()
			shape.set_faces(faces)
			entry.shape.shape = shape
