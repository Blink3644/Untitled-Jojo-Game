extends SceneTree
## Full-map voxel cost benchmark: turns the whole grand hall into real voxels at each
## voxel size and times what full-world destruction would cost in GDScript.
##
##   godot --headless --script res://tools/voxel_map_bench.gd -- [--sizes=0.1,0.05] [--out=dir]
##
## Per size: voxelize time, solid voxels, chunks, memory, full mesh time + triangles,
## collision build time, 30 random wall/column hits (carve + remesh touched chunks),
## and one full strain trace over the whole map's 20 cm cells. Writes bench.json.

const CHUNK: int = 16

var _args: Dictionary = {}
var _map: Node3D


func _initialize() -> void:
	for a: String in OS.get_cmdline_user_args():
		if a.begins_with("--"):
			var kv := a.substr(2).split("=", true, 1)
			_args[kv[0]] = kv[1] if kv.size() > 1 else "1"
	_map = (load("res://scripts/map/mansion_hall.gd") as GDScript).new()
	root.add_child(_map)
	_run.call_deferred()


func _run() -> void:
	var boxes: Array = _map.call("hall_boxes")
	var report: Dictionary = {"boxes": boxes.size(), "cpu": OS.get_processor_name(), "threads": OS.get_processor_count(), "sizes": {}}
	for s: String in String(_args.get("sizes", "0.1,0.05")).split(","):
		var vs: float = float(s)
		report.sizes[s] = _bench(boxes, vs)
		print("[bench] ", s, " ", JSON.stringify(report.sizes[s]))
	var out: String = _args.get("out", "user://voxel_bench")
	DirAccess.make_dir_recursive_absolute(out)
	var f := FileAccess.open(out.path_join("bench.json"), FileAccess.WRITE)
	f.store_string(JSON.stringify(report, "  "))
	print("[bench] done ", out.path_join("bench.json"))
	quit()


func _bench(boxes: Array, vs: float) -> Dictionary:
	var r: Dictionary = {}
	var origin := Vector3(-13.0, -1.0, -12.0)
	var dims := Vector3i((Vector3(26.0, 13.0, 24.0) / vs).ceil())
	dims = ((dims + Vector3i.ONE * (CHUNK - 1)) / CHUNK) * CHUNK
	var g := VoxelGrid.new(dims, vs, origin)
	# --- voxelize (dense grid; a shipped version would store only non-empty chunks)
	var t0: int = Time.get_ticks_usec()
	var sx: int = dims.x
	var sxy: int = dims.x * dims.y
	for b: Array in boxes:
		var id: int = g.material_id(b[0])
		var xf: Transform3D = b[1]
		var size: Vector3 = b[2]
		var half: Vector3 = size * 0.5
		var box: AABB = xf * AABB(-half, size)
		var lo := Vector3i(((box.position - origin) / vs).round()).clamp(Vector3i.ZERO, dims)
		var hi := Vector3i(((box.end - origin) / vs).round()).clamp(Vector3i.ZERO, dims)
		hi = hi.max(lo + Vector3i.ONE).min(dims)
		var axis_aligned: bool = xf.basis.is_equal_approx(Basis())
		var inv: Transform3D = xf.affine_inverse()
		for z: int in range(lo.z, hi.z):
			for y: int in range(lo.y, hi.y):
				var row: int = y * sx + z * sxy
				for x: int in range(lo.x, hi.x):
					if not axis_aligned:
						var p: Vector3 = inv * (origin + (Vector3(x, y, z) + Vector3.ONE * 0.5) * vs)
						if absf(p.x) > half.x or absf(p.y) > half.y or absf(p.z) > half.z:
							continue
					g.data[row + x] = id
	r.voxelize_ms = (Time.get_ticks_usec() - t0) / 1000.0
	var cdim: Vector3i = dims / CHUNK
	var live: Array[Vector3i] = []
	var solid: int = 0
	for cz: int in cdim.z:
		for cy: int in cdim.y:
			for cx: int in cdim.x:
				var n: int = 0
				for z: int in range(cz * CHUNK, cz * CHUNK + CHUNK):
					for y: int in range(cy * CHUNK, cy * CHUNK + CHUNK):
						var row: int = y * sx + z * sxy
						for x: int in range(cx * CHUNK, cx * CHUNK + CHUNK):
							if g.data[row + x] != 0:
								n += 1
				if n > 0:
					live.append(Vector3i(cx, cy, cz))
					solid += n
	r.solid_voxels = solid
	r.chunks_with_voxels = live.size()
	r.sparse_memory_mb = snappedf(live.size() * CHUNK * CHUNK * CHUNK / 1048576.0, 0.1)
	# --- full mesh + collision
	var t1: int = Time.get_ticks_usec()
	var tris: int = 0
	var coll_us: int = 0
	for c: Vector3i in live:
		var surfaces: Dictionary = VoxelGreedyMesher.mesh(VoxelGreedyMesher.padded(g, c * CHUNK, Vector3i.ONE * CHUNK), Vector3i.ONE * CHUNK, vs, origin + Vector3(c * CHUNK) * vs)
		for m: int in surfaces:
			tris += (surfaces[m][3] as PackedInt32Array).size() / 3
		var tc: int = Time.get_ticks_usec()
		var faces := VoxelGreedyMesher.to_faces(surfaces)
		if not faces.is_empty():
			var sh := ConcavePolygonShape3D.new()
			sh.set_faces(faces)
		coll_us += Time.get_ticks_usec() - tc
	r.mesh_all_ms = (Time.get_ticks_usec() - t1 - coll_us) / 1000.0
	r.collision_all_ms = coll_us / 1000.0
	r.triangles = tris
	r.ms_per_chunk = snappedf(r.mesh_all_ms / maxf(live.size(), 1), 0.01)
	# --- hits: 30 carves of 0.3 m on random solid voxels, remeshing touched chunks
	var rng := RandomNumberGenerator.new()
	rng.seed = 7
	var worst: float = 0.0
	var total: float = 0.0
	var hits: int = 0
	while hits < 30:
		var i: int = rng.randi() % g.data.size()
		if g.data[i] == 0:
			continue
		var th: int = Time.get_ticks_usec()
		var res: Dictionary = g.carve(g.voxel_center(g.coords(i)), 0.3, 0.3, 0.1, hits)
		var clo: Vector3i = (res.lo as Vector3i - Vector3i.ONE).clamp(Vector3i.ZERO, dims - Vector3i.ONE) / CHUNK
		var chi: Vector3i = (res.hi as Vector3i + Vector3i.ONE).clamp(Vector3i.ZERO, dims - Vector3i.ONE) / CHUNK
		for cz: int in range(clo.z, chi.z + 1):
			for cy: int in range(clo.y, chi.y + 1):
				for cx: int in range(clo.x, chi.x + 1):
					var c := Vector3i(cx, cy, cz)
					var surfaces: Dictionary = VoxelGreedyMesher.mesh(VoxelGreedyMesher.padded(g, c * CHUNK, Vector3i.ONE * CHUNK), Vector3i.ONE * CHUNK, vs, origin + Vector3(c * CHUNK) * vs)
					var faces := VoxelGreedyMesher.to_faces(surfaces)
					if not faces.is_empty():
						var sh := ConcavePolygonShape3D.new()
						sh.set_faces(faces)
		var ms: float = (Time.get_ticks_usec() - th) / 1000.0
		worst = maxf(worst, ms)
		total += ms
		hits += 1
	r.hit_avg_ms = snappedf(total / hits, 0.01)
	r.hit_max_ms = snappedf(worst, 0.01)
	# --- strain: one full trace over the whole map's 20 cm cells (naive, whole map)
	var cell: int = maxi(1, int(round(0.2 / vs)))
	var cells: Dictionary = {}
	for i: int in g.data.size():
		if g.data[i] != 0:
			var v: Vector3i = g.coords(i)
			cells[Vector3i(v.x / cell, v.y / cell, v.z / cell)] = true
	r.strain_cells = cells.size()
	var ts: int = Time.get_ticks_usec()
	var cost: Dictionary = {}
	var frontier: Array = []
	for k: Vector3i in cells:
		if k.y <= int(1.0 / (vs * cell)):   # cells up to the floor surface are anchors
			cost[k] = 0.0
			frontier.append(k)
	var dirs: Array[Vector3i] = [Vector3i.RIGHT, Vector3i.LEFT, Vector3i.UP, Vector3i.DOWN, Vector3i.BACK, Vector3i.FORWARD]
	while not frontier.is_empty():
		var next: Array = []
		for k: Vector3i in frontier:
			for d: Vector3i in dirs:
				var n: Vector3i = k + d
				if cells.has(n) and not cost.has(n):
					cost[n] = float(cost[k]) + 1.0
					next.append(n)
		frontier = next
	r.strain_full_trace_ms = (Time.get_ticks_usec() - ts) / 1000.0
	return r
