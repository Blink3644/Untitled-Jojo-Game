class_name VoxelStructure
extends Node3D
## A breakable part of a map built from real 5 cm voxels, Teardown style, with The
## Finals' three layers on top:
##   damage    hits carve ragged holes and throw chips (CMD_CARVE)
##   strain    weight is traced to the world; overloaded links snap (VoxelStrain)
##   gradual   a part that loses a support bows and cracks instead of falling (sag
##             stages, see _sag_policy()); barely-failing parts that do come loose
##             hang from a hinge and swing before letting go
##   physics   loose parts fall as rigid bodies, crumble on landing and carve
##             whatever standing structure they hit (VoxelPiece)
##
## Networking (Teardown's model): the host decides every carve and crumble and sends
## them as small commands; every peer applies them in the same order and gets the same
## voxels, the same snapped links and the same pieces with the same ids. Only the host
## simulates the pieces; it streams their transforms (snapshot()) and clients follow.
## Late joiners replay the command log (commands()).
##
## Real time: a command's data work (carve, strain, islands) runs on a worker thread,
## then every changed chunk and new piece is meshed in parallel, then the main thread
## commits the results in one short step. Commands run strictly one after another in
## arrival order, so the threads never change what happens, only when it shows up.
##
## Coordinates: the grid is axis-aligned in world space; keep this node at the origin
## with no rotation (map geometry is built in world space anyway).

## Host: something solid hit standing voxels hard enough to carve (a falling piece).
## Route it through the same path as attack hits so it is broadcast like one.
signal carve_requested(center: Vector3, radius: float, push: Vector3, stress: float)
## Host: a falling piece landed hard enough to break apart.
signal crumble_requested(piece_id: int)
## Every peer: stats of the last command (timings, voxels, pieces), for tools.
signal applied(stats: Dictionary)

const CHUNK: int = 16
const CMD_CARVE: int = 0
const CMD_CRUMBLE: int = 1
const CMD_CREEP: int = 2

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
## Pipeline: false runs every command to completion inside apply_command (tests).
var threaded: bool = true
var _queue: Array = []             # [cmd, quiet] waiting their turn
var _job: Dictionary = {}          # the command in flight
var _stage: int = 0                # 0 idle, 1 data work, 2 meshing
var _task: int = -1
var _group: int = -1
## Chunk collision waiting to be rebuilt (chunk -> faces), a few per frame: building a
## trimesh is the costly part of a commit, and collision can trail the picture by a
## frame or two.
var _pending_shapes: Dictionary = {}
## Sag (layer 2): how many stages the part that lost a support has bowed (0 = none), and
## where. Worked out from the commands alone, so every peer agrees. Only the worker
## touches these while a command runs.
var sag_stage: int = 0
var _sag_zone := AABB()
var _sag_center := Vector3.ZERO    # xz: where the load is worst; y: where the dip starts
var _sag_span: float = 1.0
var _sag_share: float = 1.0        # how overloaded it was when it started (0..1 of sag_depth)
var _sag_wear: float = 0.0         # mean wear of its overloaded bent links (0..1)
var _sag_broke: bool = false       # set by _strain_islands when the sagging part came loose
var _sag_cells: Dictionary = {}    # cells the bending links run through (last settle)
var _creep_t: float = 0.0
var _creep_seed: int = 0
var _sag_bonds := PackedInt32Array() # the bending links (last settle)
## The dip as drawn (local, cosmetic): a spring toward the stage's depth.
var _sag_draw := Vector3.ZERO      # centre of the dip being drawn
var _sag_draw_to := Vector3.ZERO   # where that centre is heading (it eases, never jumps)
var _sag_draw_span: float = 1.0
var _sag_depth: float = 0.0
var _sag_vel: float = 0.0
var _sag_target: float = 0.0
var _sag_drawn: float = 0.0
var _sag_meshes: Array = []        # chunk MeshInstance3Ds inside the dip


## Call once after filling `g` (fill_box / anchor_box) and before adding pieces.
func build(g: VoxelGrid, p_materials: Dictionary, p_tuning: VoxelDestructionTuning = null) -> void:
	if p_tuning:
		tuning = p_tuning
	if tuning == null:
		tuning = VoxelDestructionTuning.new()
	grid = g
	materials = p_materials
	# One fixed crack pattern per structure, the same on every peer (same grid).
	if grid.crack_seed == 0:
		grid.crack_seed = hash([grid.size, grid.origin]) & 0x3FFFFFFF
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
	_finish_in_flight()
	_queue.clear()
	_spawn_queue.clear()
	_pending_shapes.clear()
	grid.data = _source.duplicate()
	grid.anchor = _source_anchor.duplicate()
	grid.reset_cracks()
	for p: VoxelPiece in pieces.values():
		p.queue_free()
	pieces.clear()
	for c: Node in get_children():
		if c is VoxelDebris or c is VoxelDust:
			c.queue_free()
	_next_piece = 1
	_creep_t = 0.0
	_log.clear()
	_rebuild_all()


func is_damaged() -> bool:
	return not _log.is_empty()


## Every command since build or repair, for a late joiner: [[type, args...], ...].
func commands() -> Array:
	return _log.duplicate(true)


## Applies a command from the host (or the log). quiet: no chips, dust or sound (replay).
## Commands queue and run in order; the result shows a few frames later (applied).
func apply_command(cmd: Array, quiet: bool = false) -> void:
	_log.append(cmd.duplicate(true))
	_queue.append([cmd, quiet])
	_pump(not threaded)


## Host: a carve command for a hit. The host's body budget rides along, so every peer
## makes the same pieces from it whatever its own bodies are doing.
## stress: how hard it cracks the stone around it (1 for a fighter's hit, chain_stress
## for a falling piece striking stone).
func make_carve(center: Vector3, radius: float, push: Vector3, seed: int, stress: float = 1.0) -> Array:
	return [CMD_CARVE, center, radius, push, seed, host_budget(), stress]


## Host: a crumble command for a piece that landed hard.
func make_crumble(piece_id: int, seed: int) -> Array:
	return [CMD_CRUMBLE, piece_id, seed, host_budget() + 1]


## Host, every frame: while something sags and its bending links are loaded past
## creep_floor of their strength, returns a creep command every creep_interval seconds
## (empty otherwise). The load keeps cracking them, faster the worse it is, so a bad sag
## comes down by itself and a light one holds. The time rides in the command, so every
## peer cracks the same amount.
func host_creep(delta: float) -> Array:
	if sag_stage == 0 or not tuning.sag_enabled or tuning.creep_rate <= 0.0:
		_creep_t = 0.0
		return []
	_creep_t += delta
	if _creep_t < tuning.creep_interval or busy():
		return []
	var loaded: bool = false
	for b: int in _sag_bonds:
		if strain.broken[b] == 0 and strain.ratio[b] > tuning.creep_floor:
			loaded = true
			break
	if not loaded:
		_creep_t = 0.0
		return []
	var dt: float = minf(_creep_t, tuning.creep_interval * 4.0)
	_creep_t = 0.0
	_creep_seed += 1
	return [CMD_CREEP, _sag_center, 0.0, Vector3.ZERO, 900000 + _creep_seed, host_budget(), dt]


## How many more moving bodies the host can afford (resting rubble is free).
func host_budget() -> int:
	var active: int = 0
	for p: VoxelPiece in pieces.values():
		if not p.freeze:
			active += 1
	return maxi(0, tuning.max_bodies - active)


func _cmd_budget(cmd: Array, at: int) -> int:
	return int(cmd[at]) if cmd.size() > at else tuning.max_bodies


## True while commands are queued or in flight.
func busy() -> bool:
	return _stage != 0 or not _queue.is_empty()


## Runs everything queued to completion now (tools, tests, before a checksum).
func flush() -> void:
	_pump(true)
	_apply_shapes(-1)


## Last frame's main-thread cost (ms) per step, for the lab.
var frame_cost: Dictionary = {}


func _process(delta: float) -> void:
	var t: int = Time.get_ticks_usec()
	_spawn_pending(tuning.spawn_per_frame)
	var t1: int = Time.get_ticks_usec()
	_pump(false)
	var t2: int = Time.get_ticks_usec()
	_pump_collision(false)
	_throttle_physics()
	var t3: int = Time.get_ticks_usec()
	_apply_shapes(2000)
	var t4: int = Time.get_ticks_usec()
	_sag_step(delta)
	var t5: int = Time.get_ticks_usec()
	frame_cost = {"spawn": (t1 - t) / 1000.0, "commit": (t2 - t1) / 1000.0, "collide": (t3 - t2) / 1000.0,
		"shapes": (t4 - t3) / 1000.0, "sag": (t5 - t4) / 1000.0}


## Rebuilds pending chunk collision for up to budget_us microseconds (all if < 0).
func _apply_shapes(budget_us: int) -> void:
	if _pending_shapes.is_empty():
		return
	var t0: int = Time.get_ticks_usec()
	for c: Vector3i in _pending_shapes.keys():
		var faces: PackedVector3Array = _pending_shapes[c]
		_pending_shapes.erase(c)
		var e: Dictionary = _chunks.get(c, {})
		if not e.is_empty():
			if faces.is_empty():
				(e.shape as CollisionShape3D).shape = null
			else:
				var sh := ConcavePolygonShape3D.new()
				sh.set_faces(faces)
				(e.shape as CollisionShape3D).shape = sh
		if budget_us >= 0 and Time.get_ticks_usec() - t0 > budget_us:
			return


func _exit_tree() -> void:
	_finish_in_flight()


## Waits for worker work in flight (without committing it).
func _finish_in_flight() -> void:
	_pump_collision(true)
	if _task >= 0:
		WorkerThreadPool.wait_for_task_completion(_task)
		_task = -1
	if _group >= 0:
		WorkerThreadPool.wait_for_group_task_completion(_group)
		_group = -1
	_stage = 0
	_job = {}


func _pump(block: bool) -> void:
	while true:
		if _stage == 1:
			if _task >= 0:
				if not block and not WorkerThreadPool.is_task_completed(_task):
					return
				WorkerThreadPool.wait_for_task_completion(_task)
				_task = -1
			_start_meshing()
		if _stage == 2:
			if _group >= 0:
				if not block and not WorkerThreadPool.is_group_task_completed(_group):
					return
				WorkerThreadPool.wait_for_group_task_completion(_group)
				_group = -1
			_commit()
		if _queue.is_empty():
			return
		var e: Array = _queue.pop_front()
		# A new command may act on any piece, so every queued one must exist first.
		_spawn_pending(-1)
		_start(e[0], e[1])


func _start(cmd: Array, quiet: bool) -> void:
	_job = {"cmd": cmd, "quiet": quiet, "t0": Time.get_ticks_usec(), "chunks": [], "new_pieces": [],
		"seam_removed": PackedInt32Array(), "seam_old": PackedByteArray(),
		"stats": {"cmd": ["carve", "crumble", "creep"][int(cmd[0])]}}
	_stage = 1
	match int(cmd[0]):
		CMD_CARVE, CMD_CREEP:
			_job.budget = _cmd_budget(cmd, 5)
			if threaded:
				_task = WorkerThreadPool.add_task(_carve_work.bind(_job), true, "voxel carve")
			else:
				_carve_work(_job)
		CMD_CRUMBLE:
			var p: VoxelPiece = pieces.get(int(cmd[1]))
			_job.stats.piece = int(cmd[1])
			if p == null:
				return
			# What the worker needs, read now; the body keeps falling meanwhile and the
			# parts are moved along with it when they are committed.
			_job.piece_grid = p.grid
			_job.xf = p.global_transform
			_job.lin = p.linear_velocity
			_job.ang = p.angular_velocity
			_job.budget = _cmd_budget(cmd, 3)
			if threaded:
				_task = WorkerThreadPool.add_task(_crumble_work.bind(_job), true, "voxel crumble")
			else:
				_crumble_work(_job)


# ------------------------------------------------------------------ commands: data
# Runs on a worker thread: reads and writes the grid and the strain, nothing else.

## Layer 0 + 1 + 2: carve a hole, re-trace the strain, cut loose what no longer holds.
func _carve_work(job: Dictionary) -> void:
	var cmd: Array = job.cmd
	var center: Vector3 = cmd[1]
	var push: Vector3 = cmd[3]
	var t0: int = Time.get_ticks_usec()
	var creep: bool = int(cmd[0]) == CMD_CREEP
	var stats: Dictionary = job.stats
	stats.pieces = 0
	stats.snapped = 0
	var removed := PackedInt32Array()
	var chunk_set: Dictionary = {}
	if creep:
		job.removed = removed
		job.old = PackedByteArray()
		stats.removed = 0
		if sag_stage == 0:
			return
	else:
		# Crush a small core (it throws the chips), then stress and crack around it.
		var radius: float = float(cmd[2])
		var res: Dictionary = grid.carve(center, radius * tuning.crush_fraction, tuning.carve_jag, tuning.crack_band, int(cmd[4]), tuning.toughness)
		removed = res.indices
		stats.removed = removed.size()
		job.removed = removed
		job.old = res.old
		var stress_scale: float = float(cmd[6]) if cmd.size() > 6 else 1.0
		var tc: int = Time.get_ticks_usec()
		stats.carve_ms = (tc - t0) / 1000.0
		var cr: Dictionary = grid.crack(center, tuning.damage_for_radius(radius) * stress_scale, tuning.crack_params(), tuning.toughness,
				_tough_cells(center), strain.cdim, strain.cs)
		var opened: PackedInt32Array = cr.opened
		stats.crack_ms = (Time.get_ticks_usec() - tc) / 1000.0
		stats.opened = opened.size()
		job.opened = opened
		if removed.is_empty() and opened.is_empty():
			return
		var lo: Vector3i = res.lo
		var hi: Vector3i = res.hi
		if not opened.is_empty():
			lo = lo.min(cr.lo) if not removed.is_empty() else cr.lo
			hi = hi.max(cr.hi) if not removed.is_empty() else cr.hi
		# Breakout seeds: what was crushed and the stone along the cracks just opened.
		removed = removed.duplicate()
		removed.append_array(opened)
		strain.refresh(lo, hi)
		_add_chunks(chunk_set, lo - Vector3i.ONE, hi + Vector3i.ONE)
		var tb: int = Time.get_ticks_usec()
		_breakout(job, removed, push, chunk_set)
		stats.breakout_ms = (Time.get_ticks_usec() - tb) / 1000.0
	stats.strain_ms = 0.0
	stats.islands_ms = 0.0
	var count: int = int(stats.get("pieces", 0))
	strain.begin_hit(ceili(tuning.sag_tear_radius / (strain.cs * grid.voxel_size)))
	var policy: Dictionary = _creep_policy(float(cmd[6])) if creep else _sag_policy(center)
	# Snap, cut loose, and look again: removing a piece can leave what is left
	# overloaded (a beam that was resting on it), up to a few passes per hit.
	for pass_i: int in 4:
		var t1: int = Time.get_ticks_usec()
		var snapped: Array = strain.solve()
		if sag_stage == 0 and strain.yield_enabled and not strain.last_yielded.is_empty() \
				and strain.last_yielded.size() < tuning.sag_min_links:
			# Only a little load moved (around a hole, not off a lost support): it gives
			# the old way.
			strain.yield_enabled = false
			strain.release_yield()
			snapped.append_array(strain.solve())
		stats.strain_ms += (Time.get_ticks_usec() - t1) / 1000.0
		stats.snapped += snapped.size()
		stats["solve%d" % pass_i] = strain.solve_stats
		if pass_i > 0 and snapped.is_empty() and strain.disconnected.is_empty():
			break
		var t2: int = Time.get_ticks_usec()
		_sag_broke = false
		var loose: Array = _strain_islands(snapped, strain.take_disconnected(), policy.collapse or sag_stage > 0)
		if _sag_broke and not policy.collapse:
			# Worn-through links let the sagging part go: it came down by itself.
			policy.collapse = true
			strain.yield_enabled = false
			strain.release_yield()
		stats.strain_islands_ms = stats.get("strain_islands_ms", 0.0) + (Time.get_ticks_usec() - t2) / 1000.0
		if pass_i == 0 and not creep:
			loose.append_array(_local_islands(removed))
		stats.islands_ms += (Time.get_ticks_usec() - t2) / 1000.0
		var t3: int = Time.get_ticks_usec()
		if loose.is_empty():
			break
		var hinged_cells: Dictionary = {}
		for isl: Dictionary in loose:
			if isl.has("cells") and not (isl.get("hinge", {}) as Dictionary).is_empty():
				for ci: int in isl.cells:
					hinged_cells[ci] = true
		for isl: Dictionary in loose:
			if isl.has("cells"):
				_roughen_breaks(isl, int(cmd[4]), job, hinged_cells)
				for box: Array in isl.boxes:
					_add_chunks(chunk_set, box[0] - Vector3i.ONE - Vector3i.ONE * strain.cs, box[1] + Vector3i.ONE * strain.cs)
			else:
				_add_chunks(chunk_set, isl.lo - Vector3i.ONE, isl.hi + Vector3i.ONE)
			var np: Dictionary = _take_island(isl, push, count, int(job.budget))
			job.new_pieces.append(np)
			if not np.chips and not np.rubble:
				count += 1
				stats.pieces += 1
			if isl.has("cells"):
				strain.refresh_list(isl.cells)
				if not (isl.get("touched", []) as Array).is_empty():
					strain.refresh_list(PackedInt32Array(isl.touched))
			else:
				strain.refresh(isl.lo, isl.hi)
		stats.take_ms = stats.get("take_ms", 0.0) + (Time.get_ticks_usec() - t3) / 1000.0
	_sag_settle(policy, center, float(cmd[2]), job, chunk_set)
	stats.sag_stage = sag_stage
	stats.sag_wear = snappedf(_sag_wear, 0.01)
	stats.sag_worn = policy.worn
	# Chunks left with nothing in them need no meshing, just clearing.
	var keys: Array = chunk_set.keys()
	keys.sort()
	var full: Array = []
	var empty: Array = []
	for c: Vector3i in keys:
		if _chunk_empty(c):
			empty.append(c)
		else:
			full.append(c)
	job.chunks = full
	job.empty_chunks = empty
	stats.data_ms = (Time.get_ticks_usec() - t0) / 1000.0


## Per strain cell, how much tougher its stone is against cracks: load_toughness where
## the cell carries something else (a slab, a beam), more than load_toughness_from times
## the stone stacked straight above it; 1 where it only holds itself up (a wall, a free
## column, a wall hung from its top). Only cells within stress reach of the hit.
func _tough_cells(center: Vector3) -> PackedFloat32Array:
	var out := PackedFloat32Array()
	if is_equal_approx(tuning.load_toughness, 1.0):
		return out
	out.resize(strain.ccount)
	out.fill(1.0)
	var cs: int = strain.cs
	var reach: int = ceili(tuning.stress_reach / (grid.voxel_size * cs)) + 1
	var c: Vector3i = grid.to_voxel(center) / cs
	var lo: Vector3i = (c - Vector3i.ONE * reach).clamp(Vector3i.ZERO, strain.cdim - Vector3i.ONE)
	var hi: Vector3i = (c + Vector3i.ONE * reach).clamp(Vector3i.ZERO, strain.cdim - Vector3i.ONE)
	var cdy: int = strain.cdim.y
	for z: int in range(lo.z, hi.z + 1):
		for x: int in range(lo.x, hi.x + 1):
			# Stone stacked straight above, from the top of the column of cells down.
			var stack := PackedFloat32Array()
			stack.resize(cdy + 1)
			for y: int in range(cdy - 1, -1, -1):
				var ci: int = strain.cell_index(Vector3i(x, y, z))
				stack[y] = stack[y + 1] + strain.mass[ci] if strain.solid[ci] > 0 else 0.0
			for y: int in range(lo.y, hi.y + 1):
				var ci: int = strain.cell_index(Vector3i(x, y, z))
				if strain.solid[ci] > 0 and strain.load[ci] - stack[y] > tuning.load_toughness_from * stack[y]:
					out[ci] = tuning.load_toughness
	return out


## Chunk breakout: wherever this hit's crush and opened cracks finished cutting a part of
## the stone free (it touches no anchored voxel and is no bigger than chunk_max_voxels),
## that part leaves as a piece of the wall's own voxels, thrown along the hit. The crack
## network decides how many; there is no count. Parts in a sagging zone stay (the dip is
## drawn displaced, a piece would pop out of place).
func _breakout(job: Dictionary, removed: PackedInt32Array, push: Vector3, chunk_set: Dictionary) -> void:
	var stats: Dictionary = job.stats
	stats.freed = 0
	if removed.is_empty() or tuning.chunk_max_voxels <= 0:
		return
	if _mark.size() != grid.data.size():
		_mark.resize(grid.data.size())
	_mark.fill(0)
	var sx: int = grid.size.x
	var sy: int = grid.size.y
	var sz: int = grid.size.z
	var sxy: int = sx * sy
	var parts: Array = []
	for r: int in removed:
		var rx: int = r % sx
		var ry: int = (r / sx) % sy
		var rz: int = r / sxy
		for k: int in 6:
			var s: int
			match k:
				0:
					if rx + 1 >= sx: continue
					s = r + 1
				1:
					if rx == 0: continue
					s = r - 1
				2:
					if ry + 1 >= sy: continue
					s = r + sx
				3:
					if ry == 0: continue
					s = r - sx
				4:
					if rz + 1 >= sz: continue
					s = r + sxy
				_:
					if rz == 0: continue
					s = r - sxy
			if grid.data[s] == 0 or _mark[s] != 0:
				continue
			var found: Array = _flood(s, tuning.chunk_max_voxels)
			var visited: PackedInt32Array = found[0]
			var supported: bool = found[1]
			for j: int in visited:
				_mark[j] = 2 if supported else 3
			if supported:
				continue
			if sag_stage > 0 and _sag_zone.has_point(grid.voxel_center(grid.coords(visited[0]))):
				continue
			visited.sort()
			parts.append(visited)
	var count: int = 0
	for part: PackedInt32Array in parts:
		var isl: Dictionary = _island_info(part)
		var np: Dictionary = _take_island(isl, push, count, int(job.budget))
		np.lin = Vector3.ZERO if np.rubble else push * tuning.chunk_push
		job.new_pieces.append(np)
		stats.freed += part.size()
		if not np.chips:
			count += 1
		_add_chunks(chunk_set, isl.lo - Vector3i.ONE, isl.hi + Vector3i.ONE)
		strain.refresh(isl.lo, isl.hi)
	stats.pieces = count


## Ragged break lines: every face where a loose part still touches material (where it
## snapped off, or where it was split into sections) loses voxels on both sides.
## hinged: cells of pieces that will hang from a hinge (the crack doesn't bite into them).
func _roughen_breaks(isl: Dictionary, seed: int, job: Dictionary, hinged: Dictionary = {}) -> void:
	var depth: float = tuning.seam_depth / grid.voxel_size
	if depth <= 0.0:
		return
	var inpart: Dictionary = {}
	for ci: int in isl.cells:
		inpart[ci] = true
	var cs: int = strain.cs
	var removed: PackedInt32Array = job.seam_removed
	var old: PackedByteArray = job.seam_old
	var take := PackedInt32Array()
	var leave := PackedInt32Array()
	var touched: Dictionary = {}
	var crack: int = roundi(tuning.crack_wander / grid.voxel_size)
	var crack_scale: int = maxi(2, roundi(tuning.crack_scale / grid.voxel_size))
	for ci: int in isl.cells:
		for k: int in 6:
			var n: int = strain._nbr[ci * 6 + k]
			if n < 0 or inpart.has(n) or strain.contact[strain._bnd[ci * 6 + k]] == 0:
				continue
			var axis: int = k >> 1
			var c0: Vector3i = strain.cell_coords(ci) * cs
			var c1: Vector3i = (c0 + Vector3i.ONE * cs).min(grid.size)
			var plane: int = c1[axis] if (k & 1) == 0 else c0[axis]
			if crack > 0 and not hinged.has(n):
				# The same noise from both sides of a face (seeded by the plane, not the
				# cell), so neighbouring pieces fit together like a real crack.
				var fseed: int = seed + axis * 1000003 + plane * 7919
				grid.interlock(axis, plane, c0, c1, crack, crack_scale, fseed, 1 if (k & 1) == 0 else 0, take, leave)
				touched[n] = true
			grid.roughen(axis, plane, c0, c1, depth, seed + ci * 6 + k, removed, old)
	job.seam_removed = removed
	job.seam_old = old
	isl.take = take
	isl.leave = leave
	isl.touched = touched.keys()
	isl.pad = crack


## True when every strain cell in chunk c is empty (needs chunks made of whole cells).
func _chunk_empty(c: Vector3i) -> bool:
	var cs: int = strain.cs
	if CHUNK % cs != 0:
		return false
	var per: int = CHUNK / cs
	var c0: Vector3i = c * per
	for z: int in range(c0.z, mini(c0.z + per, strain.cdim.z)):
		for y: int in range(c0.y, mini(c0.y + per, strain.cdim.y)):
			for x: int in range(c0.x, mini(c0.x + per, strain.cdim.x)):
				if strain.solid[x + y * strain.cdim.x + z * strain.cdim.x * strain.cdim.y] > 0:
					return false
	return true


func _add_chunks(set: Dictionary, lo: Vector3i, hi: Vector3i) -> void:
	var clo := (lo.clamp(Vector3i.ZERO, grid.size - Vector3i.ONE)) / CHUNK
	var chi := (hi.clamp(Vector3i.ZERO, grid.size - Vector3i.ONE)) / CHUNK
	for cz: int in range(clo.z, chi.z + 1):
		for cy: int in range(clo.y, chi.y + 1):
			for cx: int in range(clo.x, chi.x + 1):
				set[Vector3i(cx, cy, cz)] = true


## Removes an island from the grid; returns what the main thread will spawn for it.
func _take_island(isl: Dictionary, push: Vector3, count: int, job_budget: int) -> Dictionary:
	var sub: VoxelGrid
	var n: int = 0
	if isl.has("cells"):
		for ci: int in isl.cells:
			n += strain.solid[ci]
		var pad := Vector3i.ONE * int(isl.get("pad", 0))
		var lo: Vector3i = (isl.lo - pad).max(Vector3i.ZERO)
		var hi: Vector3i = (isl.hi + pad).min(grid.size - Vector3i.ONE)
		sub = grid.take_boxes(isl.boxes, lo, hi)
		# The crack wanders off the cell faces: some voxels beside the piece go with it,
		# some of its own stay behind.
		var gx: int = grid.size.x
		var gxy: int = gx * grid.size.y
		var sx: int = sub.size.x
		var sxy: int = sx * sub.size.y
		# A piece that hangs from a hinge keeps clean edges: one that bit into its support
		# would jam against it.
		var hinged: bool = not (isl.get("hinge", {}) as Dictionary).is_empty()
		var leave: PackedInt32Array = PackedInt32Array() if hinged else isl.get("leave", PackedInt32Array())
		var take: PackedInt32Array = PackedInt32Array() if hinged else isl.get("take", PackedInt32Array())
		for i: int in leave:
			var c := Vector3i(i % gx, (i / gx) % grid.size.y, i / gxy) - lo
			var j: int = c.x + c.y * sx + c.z * sxy
			if sub.data[j] != 0:
				grid.data[i] = sub.data[j]
				sub.data[j] = 0
				n -= 1
		for i: int in take:
			if grid.data[i] == 0:
				continue
			var c := Vector3i(i % gx, (i / gx) % grid.size.y, i / gxy) - lo
			if c.x < 0 or c.y < 0 or c.z < 0 or c.x >= sub.size.x or c.y >= sub.size.y or c.z >= sub.size.z:
				continue
			sub.data[c.x + c.y * sx + c.z * sxy] = grid.data[i]
			grid.data[i] = 0
			n += 1
		# The padding was only room for the crack; crop it back to the stone (in whole
		# cells, so colliders and the pattern line up exactly as before).
		if int(isl.get("pad", 0)) > 0:
			sub = sub.trimmed(tuning.cells_for(grid.voxel_size))
	else:
		var idx: PackedInt32Array = isl.idx
		n = idx.size()
		sub = grid.extract(idx, grid.take(idx))
	var rubble: bool = isl.get("rubble", false)
	var chips: bool = n < tuning.min_body_voxels or (count >= int(job_budget) and not rubble)
	return {"grid": sub, "xf": Transform3D(Basis(), sub.origin), "pattern": sub.origin,
		"hinge": isl.hinge, "lin": Vector3.ZERO if rubble else push * 0.6, "ang": Vector3.ZERO,
		"chips": chips, "chip_seed": n, "rubble": rubble}


## Layer 3: a falling piece breaks into a few pieces (Voronoi cells around seeded
## points); slivers turn into chips. Same seed -> same split on every peer. Main thread
## (it reads the piece's body), the meshing still runs on workers.
func _crumble_work(job: Dictionary) -> void:
	var cmd: Array = job.cmd
	var g: VoxelGrid = job.piece_grid
	var solid := PackedInt32Array()
	for i: int in g.data.size():
		if g.data[i] != 0:
			solid.push_back(i)
	if solid.is_empty():
		return
	var n_parts: int = clampi(solid.size() / maxi(tuning.crumble_voxels_per_piece, 1), 2, 8)
	var rng := RandomNumberGenerator.new()
	rng.seed = int(cmd[2])
	var seeds: Array[Vector3] = []
	for k: int in n_parts:
		seeds.append(Vector3(g.coords(solid[rng.randi_range(0, solid.size() - 1)])))
	var groups: Array = []
	for k: int in n_parts:
		groups.append(PackedInt32Array())
	# Noisy cells, not flat cuts: each voxel's distance to every seed gets its own smooth
	# noise, so the bits come out with rough, wandering edges.
	var wander: float = tuning.crack_wander / g.voxel_size * 0.6
	var nscale: int = maxi(2, roundi(tuning.crack_scale / g.voxel_size))
	var cseed: int = int(cmd[2])
	for i: int in solid:
		var cv: Vector3i = g.coords(i)
		var v := Vector3(cv)
		var best: int = 0
		var bd: float = INF
		for k: int in n_parts:
			var d: float = v.distance_to(seeds[k])
			if wander > 0.0:
				d += wander * VoxelGrid.noise_at(cv.x, cv.y, cv.z, cseed + k * 104729, nscale)
			if d < bd:
				bd = d
				best = k
		(groups[best] as PackedInt32Array).push_back(i)
	if wander > 0.0:
		groups = _fold_slivers(g, groups, tuning.sliver_voxels)
	var xf: Transform3D = job.xf
	var lin: Vector3 = job.lin
	var ang: Vector3 = job.ang
	job.dust = xf * (Vector3(g.size) * g.voxel_size * 0.5)
	job.dust_voxels = solid.size()
	job.remove_piece = int(cmd[1])
	var count: int = 0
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
			# Past the command's body budget a part still stays, as resting rubble: it has
			# just landed, so it is where it would come to rest anyway.
			var chips: bool = part.size() < tuning.min_body_voxels
			var rubble: bool = not chips and count >= int(job.budget)
			var chip_seed: int = rng.randi()
			var lv: Vector3 = lin * 0.6 + Vector3(rng.randf_range(-0.6, 0.6), 0.4, rng.randf_range(-0.6, 0.6))
			var av: Vector3 = ang * 0.5 + Vector3(rng.randf_range(-2, 2), rng.randf_range(-2, 2), rng.randf_range(-2, 2))
			if not chips and not rubble:
				count += 1
			job.new_pieces.append({"grid": sub, "xf": Transform3D(xf.basis, xf * off), "pattern": sub.origin,
				"hinge": {}, "lin": lv, "ang": av, "chips": chips, "chip_seed": chip_seed, "rubble": rubble})


# ------------------------------------------------------------------ commands: meshes

func _start_meshing() -> void:
	_stage = 2
	var n: int = _job.chunks.size() + _job.new_pieces.size()
	var out: Array = []
	out.resize(n)
	_job.mesh_out = out
	_job.t_mesh = Time.get_ticks_usec()
	if n == 0:
		return
	if threaded:
		_group = WorkerThreadPool.add_group_task(_mesh_item.bind(_job), n, maxi(1, OS.get_processor_count() - 1), true, "voxel mesh")
	else:
		for i: int in n:
			_mesh_item(i, _job)


## Worker: one chunk's or one new piece's mesh (and collision data).
func _mesh_item(i: int, job: Dictionary) -> void:
	var chunks: Array = job.chunks
	if i < chunks.size():
		var c: Vector3i = chunks[i]
		var v0: Vector3i = c * CHUNK
		var n: Vector3i = (v0 + Vector3i.ONE * CHUNK).min(grid.size) - v0
		var pad: PackedByteArray = VoxelGreedyMesher.padded(grid, v0, n)
		var surfaces: Dictionary = VoxelGreedyMesher.mesh(pad, n, grid.voxel_size, grid.origin + Vector3(v0) * grid.voxel_size)
		var mesh: ArrayMesh = null if surfaces.is_empty() else VoxelGreedyMesher.to_array_mesh(surfaces, grid, materials)
		# Collision is meshed after the break is drawn (_start_collision), from this copy.
		job.mesh_out[i] = [mesh, VoxelGreedyMesher.solid_only(pad), n, grid.origin + Vector3(v0) * grid.voxel_size]
		return
	var np: Dictionary = job.new_pieces[i - chunks.size()]
	if np.chips:
		if not bool(job.get("quiet", false)):
			job.mesh_out[i] = _chip_points(np.grid)
		return
	var g: VoxelGrid = np.grid
	var local := VoxelGrid.new(g.size, g.voxel_size, Vector3.ZERO)
	local.data = g.data
	local.materials = g.materials
	var surfaces: Dictionary = VoxelGreedyMesher.mesh(VoxelGreedyMesher.padded(local, Vector3i.ZERO, g.size), g.size, g.voxel_size, Vector3.ZERO)
	job.mesh_out[i] = [VoxelGreedyMesher.to_array_mesh(surfaces, g, materials), VoxelPiece.shape_data(g, tuning)]


# ------------------------------------------------------------------ commands: commit

## Main thread: swaps in the new chunk meshes, spawns pieces, chips and dust.
## Collision jobs in flight, oldest first: {chunks, items, faces, group}. The new stone
## is drawn first and its collision follows a few frames later, so a break shows sooner.
var _collide_jobs: Array = []


func _start_collision(chunks: Array, out: Array) -> void:
	if chunks.is_empty():
		return
	var cj: Dictionary = {"chunks": chunks.duplicate(), "items": [], "faces": []}
	for k: int in chunks.size():
		cj.items.append([out[k][1], out[k][2], out[k][3]])
	(cj.faces as Array).resize(chunks.size())
	if threaded:
		cj.group = WorkerThreadPool.add_group_task(_collide_item.bind(cj), chunks.size(), maxi(1, OS.get_processor_count() - 1), true, "voxel collision")
	else:
		cj.group = -1
		for k: int in chunks.size():
			_collide_item(k, cj)
	_collide_jobs.append(cj)


func _collide_item(k: int, cj: Dictionary) -> void:
	var it: Array = cj.items[k]
	cj.faces[k] = VoxelGreedyMesher.to_faces(VoxelGreedyMesher.mesh(it[0], it[1], grid.voxel_size, it[2]))


## Hands finished collision jobs, in order, to the shape queue (all of them if block).
func _pump_collision(block: bool) -> void:
	while not _collide_jobs.is_empty():
		var cj: Dictionary = _collide_jobs[0]
		if int(cj.group) >= 0:
			if not block and not WorkerThreadPool.is_group_task_completed(cj.group):
				return
			WorkerThreadPool.wait_for_group_task_completion(cj.group)
		_collide_jobs.pop_front()
		for k: int in (cj.chunks as Array).size():
			var c: Vector3i = cj.chunks[k]
			if _chunks.has(c):
				_pending_shapes[c] = cj.faces[k]


## When the last physics step ran over budget, the slowest loose pieces settle into
## rubble early (a few per frame), so a big pile can't push frames past their slot.
## Only debris: players and combat keep every physics tick.
func _throttle_physics() -> void:
	if not simulate or tuning.physics_budget_ms <= 0.0:
		return
	if Performance.get_monitor(Performance.TIME_PHYSICS_PROCESS) * 1000.0 <= tuning.physics_budget_ms:
		return
	var slow: Array = []
	for p: VoxelPiece in pieces.values():
		# Only pieces resting on something: one slow at the top of a bounce or tipping off
		# a ledge would freeze in mid-air.
		if p.freeze or p.sleeping or p.hinge != null or p.get_contact_count() == 0:
			continue
		var sp: float = p.linear_velocity.length()
		if sp < tuning.throttle_speed:
			slow.append([sp, p])
	slow.sort_custom(func(a: Array, b: Array) -> bool: return a[0] < b[0])
	for k: int in mini(tuning.throttle_per_frame, slow.size()):
		(slow[k][1] as VoxelPiece).freeze = true


## Loose pieces waiting to be added: [new-piece entry, prebuilt mesh+shapes, transform].
var _spawn_queue: Array = []


func _count_hinged(q: Array) -> int:
	var n: int = 0
	for e: Array in q:
		if not ((e[0] as Dictionary).hinge as Dictionary).is_empty():
			n += 1
	return n


## Adds up to budget queued pieces (all of them if budget < 0), in order, so ids stay
## the same on host and client.
func _spawn_pending(budget: int) -> void:
	var done: int = 0
	while not _spawn_queue.is_empty() and (budget < 0 or done < budget):
		var e: Array = _spawn_queue.pop_front()
		var np: Dictionary = e[0]
		var h: Dictionary = np.hinge
		var p: VoxelPiece = _spawn_piece(np.grid, e[2], np.pattern, e[1])
		done += 1
		if np.get("rubble", false):
			p.make_rubble()
		elif not h.is_empty():
			p.keep_hinge = h.has("sag_reach") and tuning.sag_halves_hang
			p.attach_hinge(h.point, h.axis)
		elif simulate:
			p.linear_velocity = np.lin
			p.angular_velocity = np.ang


func _commit() -> void:
	var job: Dictionary = _job
	_job = {}
	_stage = 0
	var stats: Dictionary = job.stats
	var t0: int = Time.get_ticks_usec()
	var quiet: bool = job.quiet
	var cmd: Array = job.cmd
	var chunks: Array = job.chunks
	var out: Array = job.get("mesh_out", [])
	for k: int in chunks.size():
		_set_chunk(chunks[k], out[k][0], null)
	_start_collision(chunks, out)
	for c: Vector3i in job.get("empty_chunks", []):
		_set_chunk(c, null, PackedVector3Array())
	stats.commit_chunks_ms = (Time.get_ticks_usec() - t0) / 1000.0
	var push: Vector3 = cmd[3] if int(cmd[0]) == CMD_CARVE else Vector3.ZERO
	if int(cmd[0]) == CMD_CARVE and not quiet and job.has("removed"):
		if not (job.removed as PackedInt32Array).is_empty():
			_spawn_chips(job.removed, job.old, push, int(cmd[4]))
		# Dust from what was crushed, what broke out and the cracks that opened.
		var nrem: int = (job.removed as PackedInt32Array).size() + int(stats.get("freed", 0)) + int(stats.get("opened", 0)) / 4
		if nrem > 40:
			_spawn_dust(cmd[1], float(cmd[2]), nrem)
	var seams: PackedInt32Array = job.seam_removed
	if not quiet and not seams.is_empty():
		_spawn_chips(seams, job.seam_old, Vector3.DOWN, int(cmd[4]) + 1)
		# Dust bursts out along the break, a few clouds spread over it.
		var clouds: int = clampi(seams.size() / 400, 1, 5)
		for k: int in clouds:
			var at: Vector3 = grid.voxel_center(grid.coords(seams[int((k + 0.5) * seams.size() / clouds)]))
			_spawn_dust(at, 0.6, seams.size() / clouds)
	var t_fx: int = Time.get_ticks_usec()
	stats.commit_fx_ms = (t_fx - t0) / 1000.0 - float(stats.commit_chunks_ms)
	var nps: Array = job.new_pieces
	var moved := Transform3D()
	if job.has("remove_piece"):
		var old: VoxelPiece = pieces.get(int(job.remove_piece))
		if old:
			moved = old.global_transform * (job.xf as Transform3D).affine_inverse()
			pieces.erase(int(job.remove_piece))
			old.queue_free()
		job.dust = moved * (job.dust as Vector3)
	for k: int in nps.size():
		var np: Dictionary = nps[k]
		var g: VoxelGrid = np.grid
		if np.chips:
			if not quiet:
				var pc: Variant = out[chunks.size() + k]
				if pc == null:
					pc = _chip_points(g)
				_chips_from_points(pc, moved * (np.xf as Transform3D), np.lin, int(np.chip_seed))
			continue
		var xf: Transform3D = moved * (np.xf as Transform3D)
		if (np.hinge as Dictionary).has("sag_reach"):
			xf = _tilt_to_dip(xf, np.hinge, g)
		_spawn_queue.append([np, out[chunks.size() + k], xf])
	var t_pc: int = Time.get_ticks_usec()
	stats.commit_piece_chips_ms = (t_pc - t_fx) / 1000.0
	# Hinged halves first: they replace stone that was just removed, so they can't wait.
	_spawn_pending(maxi(tuning.spawn_per_frame, _count_hinged(_spawn_queue)))
	var t_sp: int = Time.get_ticks_usec()
	stats.commit_spawn_ms = (t_sp - t_pc) / 1000.0
	stats.commit_spawned = mini(maxi(tuning.spawn_per_frame, 0), nps.size())
	if job.has("sag"):
		_sag_show(job.sag, quiet)
	if job.has("dust") and not quiet:
		var gsz: Vector3 = Vector3((job.piece_grid as VoxelGrid).size) * grid.voxel_size
		_spawn_dust(job.dust, gsz.length() * 0.35, int(job.get("dust_voxels", 400)))
	var now: int = Time.get_ticks_usec()
	stats.commit_sag_dust_ms = (now - t_sp) / 1000.0
	stats.mesh_ms = (t0 - int(job.get("t_mesh", t0))) / 1000.0
	stats.commit_ms = (now - t0) / 1000.0
	stats.chunks = chunks.size()
	stats.chunks_cleared = job.get("empty_chunks", []).size()
	## ms: from the command starting to its result on screen (the hit's latency).
	stats.ms = (now - int(job.t0)) / 1000.0
	applied.emit(stats)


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
	_spawn_pending(-1)
	var ids: Array = pieces.keys()
	ids.sort()
	var h: int = hash([grid.checksum(), sag_stage])
	for id: int in ids:
		h = hash([h, id, (pieces[id] as VoxelPiece).grid.checksum()])
	return h


# ------------------------------------------------------------------ islands

## Strain islands: cells the load trace can no longer reach. Each connected bit becomes
## an island (big ones broken into sections); a section that snapped off through links
## only a little overloaded keeps a hinge there (layer 2). Works on cells, never on
## single voxels, so a whole floor coming loose costs about as much as a column.
## halve: the sag gave way (this hit brought it down): what sagged breaks in half over
## the lost support instead of into strips (_halves()).
func _strain_islands(snapped: Array, cells: PackedInt32Array, halve: bool = false) -> Array:
	var out: Array = []
	if cells.is_empty():
		return out
	var inset: Dictionary = {}
	for ci: int in cells:
		inset[ci] = true
	# Snapped links between a loose cell and a standing one: where it may hang (hinge).
	var edges: Dictionary = {}   # loose cell -> [[bond, ratio], ...]
	for e: Array in snapped:
		var bond: int = e[0]
		var a: int = bond / 3
		var axis: int = bond % 3
		var b: int = a + (1 if axis == 0 else (strain.cdim.x if axis == 1 else strain.cdim.x * strain.cdim.y))
		if b >= strain.ccount:
			continue
		var a_in: bool = inset.has(a)
		var b_in: bool = inset.has(b)
		if a_in == b_in:
			continue
		var loose: int = a if a_in else b
		if not strain.reaches_world(b if a_in else a):
			continue
		if not edges.has(loose):
			edges[loose] = []
		(edges[loose] as Array).append([bond, float(e[1])])
	for ci: int in cells:
		if not inset.get(ci, false):
			continue
		# A loose part falls as one piece across its own cracks (links that snapped
		# inside it); it breaks up when it lands (crumble), not in mid-air.
		var comp := PackedInt32Array([ci])
		inset[ci] = false
		var q: int = 0
		while q < comp.size():
			var c: int = comp[q]
			q += 1
			for k: int in 6:
				var n: int = strain._nbr[c * 6 + k]
				if n < 0 or not inset.get(n, false):
					continue
				if strain.contact[strain._bnd[c * 6 + k]] > 0:
					inset[n] = false
					comp.push_back(n)
		comp.sort()
		if halve and _sags_over(comp):
			_sag_broke = true
			out.append_array(_halves(comp))
			continue
		for part: PackedInt32Array in _split_cells(comp):
			var isl: Dictionary = _cell_island(part)
			isl.hinge = _find_hinge(part, isl.com, edges)
			out.append(isl)
	return out


## Is this loose part what was sagging? It holds a good share of the cells the bending
## links run through (a column falling out from under it does not).
func _sags_over(comp: PackedInt32Array) -> bool:
	if _sag_cells.is_empty():
		return false
	var n: int = 0
	var lo := Vector3i(1 << 30, 1 << 30, 1 << 30)
	var hi := -lo
	for ci: int in comp:
		if _sag_cells.has(ci):
			n += 1
		var c: Vector3i = strain.cell_coords(ci)
		lo = lo.min(c)
		hi = hi.max(c)
	if n * 3 < _sag_cells.size():
		return false
	# And it reaches well out on both sides of the bend: a corner a hit knocks off over
	# the lost support is just a chunk.
	var cell_m: float = strain.cs * grid.voxel_size
	var wlo: Vector3 = grid.origin + Vector3(lo) * cell_m
	var whi: Vector3 = grid.origin + Vector3(hi + Vector3i.ONE) * cell_m
	var axis: int = 0 if whi.x - wlo.x >= whi.z - wlo.z else 2
	var reach: float = _sag_span * 0.5
	return _sag_center[axis] - wlo[axis] >= reach and whi[axis] - _sag_center[axis] >= reach


## The sagging part cracks in half where it bowed most, over the lost support, along its
## longer horizontal side (cut between whole cell lines). Each half folds down from the
## nearest support still standing under it (its bottom edge there is the hinge), so the
## two spans next to the lost support drop into a V. What lies past those supports stays
## put as resting rubble: it still sits on its own supports.
func _halves(comp: PackedInt32Array) -> Array:
	var lo := Vector3i(1 << 30, 1 << 30, 1 << 30)
	var hi := -lo
	var inset: Dictionary = {}
	for ci: int in comp:
		inset[ci] = true
		var c: Vector3i = strain.cell_coords(ci)
		lo = lo.min(c)
		hi = hi.max(c)
	var axis: int = 0 if hi.x - lo.x >= hi.z - lo.z else 2
	var cell_m: float = strain.cs * grid.voxel_size
	var cut: int = int(floor((_sag_center[axis] - grid.origin[axis]) / cell_m))
	# Cells resting on standing material, by line along the axis.
	var rests: Dictionary = {}
	for ci: int in comp:
		var below: int = strain._nbr[ci * 6 + 3]
		if below >= 0 and not inset.has(below) and strain.solid[below] > 0 and strain.reaches_world(below) \
				and strain.contact[strain._bnd[ci * 6 + 3]] > 0:
			rests[strain.cell_coords(ci)[axis]] = true
	var out: Array = []
	var across := Vector3.FORWARD if axis == 0 else Vector3.RIGHT
	for side: int in 2:
		var dir: int = -1 if side == 0 else 1
		# The nearest line toward this side's end that rests on a support.
		var pivot: int = -1
		var line: int = cut if side == 1 else cut - 1
		while line >= lo[axis] and line <= hi[axis]:
			if rests.has(line):
				pivot = line
				break
			line += dir
		var span := PackedInt32Array()
		var beyond := PackedInt32Array()
		for ci: int in comp:
			var l: int = strain.cell_coords(ci)[axis]
			if (l < cut) != (side == 0):
				continue
			# The line it breaks along crushes and drops as rubble, so the halves swing
			# down past each other instead of jamming at the crack and bouncing back up.
			if (pivot >= 0 and (l - pivot) * dir > 0) or (l == cut and pivot != cut):
				beyond.push_back(ci)
			else:
				span.push_back(ci)
		for part: PackedInt32Array in _cell_components(span):
			var isl: Dictionary = _cell_island(part)
			# Hinge: the bottom edge on the support's side nearest the lost support, or
			# the far end if nothing holds this half up.
			var p: Vector3 = isl.com
			var edge: int = pivot if pivot >= 0 else (lo[axis] if side == 0 else hi[axis])
			p[axis] = grid.origin[axis] + (edge + (1 if side == 0 else 0)) * cell_m
			p.y = grid.origin.y + isl.lo.y * grid.voxel_size
			isl.hinge = {"point": p, "axis": across, "sag_reach": absf(_sag_center[axis] - p[axis])}
			out.append(isl)
		for part: PackedInt32Array in _cell_components(beyond):
			var isl: Dictionary = _cell_island(part)
			isl.rubble = true
			out.append(isl)
	return out


## Breaks a loose group of cells into sections of at most max_piece_voxels, in strips
## across its longest side (a fallen floor breaks into planks, not cubes).
func _split_cells(comp: PackedInt32Array) -> Array:
	var total: int = 0
	var lo := Vector3i(1 << 30, 1 << 30, 1 << 30)
	var hi := -lo
	for ci: int in comp:
		total += strain.solid[ci]
		var c: Vector3i = strain.cell_coords(ci)
		lo = lo.min(c)
		hi = hi.max(c)
	var k: int = ceili(total / float(maxi(tuning.max_piece_voxels, 1)))
	if k <= 1:
		return [comp]
	var ext: Vector3i = hi - lo
	var axis: int = 0 if ext.x >= ext.y and ext.x >= ext.z else (1 if ext.y >= ext.z else 2)
	var keys := PackedInt64Array()
	for ci: int in comp:
		keys.push_back((strain.cell_coords(ci)[axis] << 32) | ci)
	keys.sort()
	var parts: Array = []
	var cur := PackedInt32Array()
	var acc: int = 0
	var per: float = total / float(k)
	var last_line: int = -1
	for key: int in keys:
		var ci: int = key & 0xFFFFFFFF
		var line: int = key >> 32
		# Cut between whole lines of cells only, so every section's edge is straight.
		if acc >= per and line != last_line and parts.size() < k - 1:
			parts.append(cur)
			cur = PackedInt32Array()
			acc = 0
		cur.push_back(ci)
		acc += strain.solid[ci]
		last_line = line
	parts.append(cur)
	# A strip of an L- or U-shaped group can be in more than one bit.
	var out: Array = []
	for part: PackedInt32Array in parts:
		out.append_array(_cell_components(part))
	return out


func _cell_components(cells: PackedInt32Array) -> Array:
	var inset: Dictionary = {}
	for ci: int in cells:
		inset[ci] = true
	var out: Array = []
	var sorted := cells.duplicate()
	sorted.sort()
	for ci: int in sorted:
		if not inset.get(ci, false):
			continue
		var comp := PackedInt32Array([ci])
		inset[ci] = false
		var q: int = 0
		while q < comp.size():
			var c: int = comp[q]
			q += 1
			for k: int in 6:
				var n: int = strain._nbr[c * 6 + k]
				if n >= 0 and inset.get(n, false) and strain.contact[strain._bnd[c * 6 + k]] > 0:
					inset[n] = false
					comp.push_back(n)
		comp.sort()
		out.append(comp)
	return out


## Voxel bounds, cell boxes and centre of mass of a group of cells.
func _cell_island(cells: PackedInt32Array) -> Dictionary:
	var cs: int = strain.cs
	var lo := grid.size
	var hi := Vector3i(-1, -1, -1)
	var boxes: Array = []
	var com := Vector3.ZERO
	var m: float = 0.0
	for ci: int in cells:
		var c0: Vector3i = strain.cell_coords(ci) * cs
		var c1: Vector3i = (c0 + Vector3i.ONE * cs).min(grid.size)
		boxes.append([c0, c1])
		lo = lo.min(c0)
		hi = hi.max(c1 - Vector3i.ONE)
		var w: float = strain.mass[ci]
		com += (grid.origin + Vector3(c0 + c1) * 0.5 * grid.voxel_size) * w
		m += w
	return {"cells": cells, "boxes": boxes, "lo": lo, "hi": hi, "com": com / maxf(m, 0.001), "hinge": {}}


## Bits cut off by the hole itself (a chip, a post sliced through): flood fill from the
## voxels around the hole (only they can have lost their way to the world); whatever
## can't reach an anchored voxel is loose.
func _local_islands(removed: PackedInt32Array) -> Array:
	var out: Array = []
	if _mark.size() != grid.data.size():
		_mark.resize(grid.data.size())
	_mark.fill(0)
	# Anything bigger than a couple of strain cells that is cut off is cut at cell level
	# too, and the strain layer finds it; the flood only has to catch small bits.
	var cap: int = 2 * strain.cs * strain.cs * strain.cs
	var sx: int = grid.size.x
	var sy: int = grid.size.y
	var sz: int = grid.size.z
	var sxy: int = sx * sy
	var steps: Array[int] = [1, -1, sx, -sx, sxy, -sxy]
	for r: int in removed:
		var rx: int = r % sx
		var ry: int = (r / sx) % sy
		var rz: int = r / sxy
		for k: int in 6:
			match k:
				0:
					if rx + 1 >= sx: continue
				1:
					if rx == 0: continue
				2:
					if ry + 1 >= sy: continue
				3:
					if ry == 0: continue
				4:
					if rz + 1 >= sz: continue
				_:
					if rz == 0: continue
			var s: int = r + steps[k]
			if grid.data[s] == 0 or _mark[s] != 0:
				continue
			if not strain.reaches_world(strain.cell_of_voxel(grid.coords(s))):
				continue   # a strain island takes it
			var found: Array = _flood(s, cap)
			var visited: PackedInt32Array = found[0]
			var supported: bool = found[1]
			for j2: int in visited:
				_mark[j2] = 2 if supported else 3
			if not supported:
				visited.sort()
				out.append(_island_info(visited))
	return out


## Flood fill from voxel s through solid voxels, never across a snapped strain link.
## Returns [visited, supported]; stops early once it reaches an anchor, a voxel
## already proven supported, or `cap` voxels (big enough to count as attached).
const _FLOOD_ORDER: PackedInt32Array = [2, 0, 1, 4, 5, 3]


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
	var sy: int = grid.size.y
	var sz: int = grid.size.z
	var sxy: int = sx * sy
	var data: PackedByteArray = grid.data
	var anchor: PackedByteArray = grid.anchor
	var cs: int = strain.cs
	var open: int = VoxelGrid.OPEN
	while not stack.is_empty():
		var i: int = stack[stack.size() - 1]
		stack.resize(stack.size() - 1)
		visited.push_back(i)
		if anchor[i] or _mark[i] == 2 or visited.size() >= cap:
			return [visited, true]
		var x: int = i % sx
		var y: int = (i / sx) % sy
		var z: int = i / sxy
		var di: int = data[i]
		# Down last so it is tried first (columns prove support fastest that way).
		for k: int in _FLOOD_ORDER:
			var j: int
			var c: int   # coordinate along the step's axis, before the step
			var axis: int = k >> 1
			var plus: bool = (k & 1) == 0
			match k:
				0:
					if x + 1 >= sx: continue
					j = i + 1; c = x
				1:
					if x == 0: continue
					j = i - 1; c = x
				2:
					if y + 1 >= sy: continue
					j = i + sx; c = y
				3:
					if y == 0: continue
					j = i - sx; c = y
				4:
					if z + 1 >= sz: continue
					j = i + sxy; c = z
				_:
					if z == 0: continue
					j = i - sxy; c = z
			var dj: int = data[j]
			if dj == 0 or _seen[j] == _stamp or _mark[j] == 3:
				continue
			if (di | dj) & open != 0 and grid.crack_blocks(i, j):
				continue
			# Strain cell faces only lie between two cells along this axis.
			var lo: int = c if plus else c - 1
			if (lo + 1) % cs == 0 and strain.crosses_broken(Vector3i(x, y, z), axis, plus):
				continue
			_seen[j] = _stamp
			stack.push_back(j)
	return [visited, false]


## Splits a set of voxel indices into face-connected parts (in index order).
## Noisy cuts leave thin bits; each bit under min_size voxels joins the group it touches
## most, so a shatter makes a few solid chunks and not a cloud of slivers.
func _fold_slivers(g: VoxelGrid, groups: Array, min_size: int) -> Array:
	var label := PackedInt32Array()
	label.resize(g.data.size())
	label.fill(-1)
	for k: int in groups.size():
		for i: int in (groups[k] as PackedInt32Array):
			label[i] = k
	var sx: int = g.size.x
	var sxy: int = sx * g.size.y
	var n: int = label.size()
	for k: int in groups.size():
		for part: PackedInt32Array in _components(g, groups[k]):
			if part.size() >= min_size:
				continue
			var touch := PackedInt32Array()
			touch.resize(groups.size())
			for i: int in part:
				var x: int = i % sx
				var y: int = (i / sx) % g.size.y
				for j: int in [i - 1 if x > 0 else -1, i + 1 if x + 1 < sx else -1,
						i - sx if y > 0 else -1, i + sx if y + 1 < g.size.y else -1, i - sxy, i + sxy]:
					if j >= 0 and j < n and label[j] >= 0 and label[j] != k:
						touch[label[j]] += 1
			var best: int = -1
			var most: int = 0
			for m: int in touch.size():
				if touch[m] > most:
					most = touch[m]
					best = m
			if best >= 0:
				for i: int in part:
					label[i] = best
	var out: Array = []
	for k: int in groups.size():
		out.append(PackedInt32Array())
	for k: int in groups.size():
		for i: int in (groups[k] as PackedInt32Array):
			(out[label[i]] as PackedInt32Array).push_back(i)
	return out


func _components(g: VoxelGrid, idx: PackedInt32Array) -> Array:
	# 1 = in the set and not yet taken; stamps on a grid-sized array, no Dictionary.
	var inset := PackedByteArray()
	inset.resize(g.data.size())
	for i: int in idx:
		inset[i] = 1
	var parts: Array = []
	var sorted := idx.duplicate()
	sorted.sort()
	var sx: int = g.size.x
	var sy: int = g.size.y
	var sz: int = g.size.z
	var sxy: int = sx * sy
	var stack := PackedInt32Array()
	for s: int in sorted:
		if inset[s] != 1:
			continue
		var part := PackedInt32Array()
		stack.resize(0)
		stack.push_back(s)
		inset[s] = 2
		while not stack.is_empty():
			var i: int = stack[stack.size() - 1]
			stack.resize(stack.size() - 1)
			part.push_back(i)
			var x: int = i % sx
			var y: int = (i / sx) % sy
			var z: int = i / sxy
			if x + 1 < sx and inset[i + 1] == 1:
				inset[i + 1] = 2
				stack.push_back(i + 1)
			if x > 0 and inset[i - 1] == 1:
				inset[i - 1] = 2
				stack.push_back(i - 1)
			if y + 1 < sy and inset[i + sx] == 1:
				inset[i + sx] = 2
				stack.push_back(i + sx)
			if y > 0 and inset[i - sx] == 1:
				inset[i - sx] = 2
				stack.push_back(i - sx)
			if z + 1 < sz and inset[i + sxy] == 1:
				inset[i + sxy] = 2
				stack.push_back(i + sxy)
			if z > 0 and inset[i - sxy] == 1:
				inset[i - sxy] = 2
				stack.push_back(i - sxy)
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
func _find_hinge(cells_list: PackedInt32Array, com: Vector3, edges: Dictionary) -> Dictionary:
	var pts: Array[Vector3] = []
	var worst: float = 0.0
	for ci: int in cells_list:
		for e: Array in edges.get(ci, []):
			if float(e[1]) > tuning.hinge_ratio:
				return {}   # one hard snap anywhere on the edge: it just drops
			worst = maxf(worst, float(e[1]))
			pts.append(strain.bond_point(int(e[0])))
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
		var out := com - mid
		out.y = 0.0
		axis_v = Vector3.UP.cross(out) if out.length() > 0.01 else Vector3.RIGHT
	return {"point": mid, "axis": axis_v.normalized(), "ratio": worst}


func _spawn_piece(sub: VoxelGrid, xf: Transform3D, pattern_origin: Vector3, pre: Array = []) -> VoxelPiece:
	var p := VoxelPiece.new()
	var id: int = _next_piece
	_next_piece += 1
	# Pattern stays where it was in the world when the piece broke off.
	var g := VoxelGrid.new(sub.size, sub.voxel_size, pattern_origin)
	g.data = sub.data
	g.materials = sub.materials
	p.setup(id, g, tuning, materials, simulate, pre)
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
		carve_requested.emit(point, r, p.linear_velocity.normalized(), tuning.chain_stress)


# ------------------------------------------------------------------ meshes

func _rebuild_all() -> void:
	for e: Dictionary in _chunks.values():
		(e.mesh as Node).queue_free()
	_chunks.clear()
	strain = VoxelStrain.new(grid, tuning)
	strain.calibrate(tuning.design_margin)
	sag_stage = 0
	_sag_wear = 0.0
	_sag_cells.clear()
	_sag_bonds = PackedInt32Array()
	_sag_zone = AABB()
	_sag_meshes.clear()
	_sag_depth = 0.0
	_sag_vel = 0.0
	_sag_target = 0.0
	_sag_drawn = 0.0
	_chunk_dims = Vector3i(ceili(grid.size.x / float(CHUNK)), ceili(grid.size.y / float(CHUNK)), ceili(grid.size.z / float(CHUNK)))
	# Every chunk, meshed in parallel like a hit's changed chunks.
	var all: Array = []
	for cz: int in _chunk_dims.z:
		for cy: int in _chunk_dims.y:
			for cx: int in _chunk_dims.x:
				all.append(Vector3i(cx, cy, cz))
	var job := {"chunks": all, "new_pieces": [], "mesh_out": []}
	var out: Array = []
	out.resize(all.size())
	job.mesh_out = out
	if threaded:
		var gid: int = WorkerThreadPool.add_group_task(_mesh_item.bind(job), all.size(), -1, true, "voxel build")
		WorkerThreadPool.wait_for_group_task_completion(gid)
	else:
		for i: int in all.size():
			_mesh_item(i, job)
	for k: int in all.size():
		_set_chunk(all[k], out[k][0], null)
	_start_collision(all, out)
	_pump_collision(true)
	_apply_shapes(-1)


## faces null: leave the collision as it is (a later collision job brings the new one).
func _set_chunk(c: Vector3i, mesh: ArrayMesh, faces: Variant) -> void:
	var e: Dictionary = _chunks.get(c, {})
	if e.is_empty():
		if mesh == null:
			return
		var mi := MeshInstance3D.new()
		mi.name = "Chunk_%d_%d_%d" % [c.x, c.y, c.z]
		mi.set_instance_shader_parameter("tint_amount", 1.0)
		mi.set_instance_shader_parameter("fresh_amount", tuning.fresh_break_light)
		add_child(mi)
		var body := StaticBody3D.new()
		body.set_meta(&"voxel_structure", self)
		var shape := CollisionShape3D.new()
		body.add_child(shape)
		mi.add_child(body)
		e = {"mesh": mi, "body": body, "shape": shape}
		_chunks[c] = e
	(e.mesh as MeshInstance3D).mesh = mesh
	if faces != null:
		_pending_shapes[c] = faces


# ------------------------------------------------------------------ sag (layer 2)

## Decides, before a carve's strain solve, how the structure may give (worker thread).
## Losing a support (links overloaded only because weight moved onto them) makes what it
## held bow instead of falling: those links yield (VoxelStrain.yield_enabled). Every later
## hit wears the bent links (more for hits on the sagging part); worn-through links snap
## in the solve, and it comes down when what is left lets go (_strain_islands sees it come
## loose). Between hits the load keeps cracking them (host_creep). sag_hit_cap, if set,
## brings it down after that many hits anyway.
func _sag_policy(center: Vector3) -> Dictionary:
	var out := {"collapse": false, "deeper": false, "wore": false, "worn": 0}
	var hits: int = tuning.sag_hit_cap
	if not tuning.sag_enabled:
		strain.yield_enabled = false
		return out
	strain.yield_enabled = true
	if sag_stage == 0:
		return out
	var near: bool = _in_sag(center)
	out.worn = strain.wear_bent(_sag_bonds, tuning.sag_wear_rate * (1.0 if near else tuning.sag_far_wear_share), tuning.bow_floor)
	out.wore = true
	if near:
		sag_stage += 1
		out.deeper = true
		if hits > 0 and sag_stage > hits:
			_crack_through(out)
	if not out.collapse:
		_crack_if_worn(out)
	# A hit elsewhere that moves more weight onto it (another support going) just makes
	# more links bend: the wear and the load decide when it goes, not a rule.
	return out


## Creep (worker thread): the load alone keeps cracking the bending links, by how far
## past creep_floor of their strength each one is, for dt seconds. Cracked links are
## weaker, so the load climbs on them and it speeds up until one goes through and snaps.
func _creep_policy(dt: float) -> Dictionary:
	var out := {"collapse": false, "deeper": false, "wore": true, "worn": 0, "creep": true}
	strain.yield_enabled = true
	out.worn = strain.wear_bent(_sag_bonds, tuning.creep_rate * dt, tuning.creep_floor)
	_crack_if_worn(out)
	return out


## Once the crack along the line where it bends most has worn through somewhere, it
## tears along that line through the part that bends and wherever else the line is
## cracked (tear_wear); where the line is sound (over a support), it stops. The solve
## then says what still holds.
func _crack_if_worn(out: Dictionary) -> void:
	var line: PackedInt32Array = _crack_line_bonds()
	var through: bool = false
	for b: int in line:
		if strain.broken[b] == 0 and strain.wear[b] >= 1.0:
			through = true
			break
	if not through:
		return
	var tear := PackedInt32Array()
	for b: int in line:
		if strain.wear[b] >= tuning.tear_wear or _sag_cells.has(b / 3):
			tear.push_back(b)
	strain.break_bonds(tear)
	out.worn += tear.size()
	# The part that bends lets go: its yielded links crack through and snap if they are
	# still overloaded, and what comes loose falls as halves. Links yielding below it
	# (a wall arching over a gap under a ceiling) keep holding.
	var let_go := PackedInt32Array()
	for b: int in strain.yielded_bonds():
		if strain.bond_point(b).y >= _sag_center.y:
			let_go.push_back(b)
	strain.release_yield_list(let_go)
	# The sag goes on: the load now hangs on what is left either side of the crack, and
	# keeps working on it until it holds or lets go.


## The hit cap: it cracks right through along the line where it bent most, and every
## bending link cracks through. What happens next is the load's business:
## halves that still rest on something hang on, the rest falls.
func _crack_through(out: Dictionary) -> void:
	out.collapse = true
	strain.break_bonds(_crack_line_bonds())
	strain.wear_through(_sag_bonds)
	strain.yield_enabled = false
	strain.release_yield()


## Is this point on the part that sags? Within the dip (sag_span around the lost
## support) and above where it starts, so not the stump left below it.
func _in_sag(p: Vector3) -> bool:
	return sag_stage > 0 and p.y >= _sag_center.y - 0.2 and p.y <= _sag_zone.end.y \
		and Vector2(p.x - _sag_center.x, p.z - _sag_center.z).length() <= _sag_span


## After the solve (worker thread): starts, deepens or ends the sag, cracks the yielded
## links' faces and leaves what the main thread should draw in job.sag.
func _sag_settle(policy: Dictionary, center: Vector3, radius: float, job: Dictionary, chunk_set: Dictionary) -> void:
	if policy.collapse:
		sag_stage = 0
		_sag_wear = 0.0
		_sag_cells.clear()
		_sag_bonds = PackedInt32Array()
		_sag_zone = AABB()
		job.sag = {"stage": 0}
		return
	if not tuning.sag_enabled:
		return
	# What bends: links that yielded, and sideways links that weight moved onto, loaded
	# near their strength (they deflect before they give).
	var bonds: PackedInt32Array = strain.stressed_bonds(tuning.bow_rise, tuning.bow_floor, sag_stage == 0)
	if sag_stage == 0 and bonds.size() < tuning.bow_min_links:
		return
	if bonds.is_empty() and policy.get("creep", false):
		# Nothing bends any more: what fell fell, what is left holds.
		policy.collapse = true
		_sag_settle(policy, center, radius, job, chunk_set)
		return
	if bonds.is_empty():
		if sag_stage > 0 and policy.deeper:
			job.sag = {"stage": sag_stage, "zone": _sag_zone, "center": _sag_center, "span": _sag_span, "share": _sag_share, "wear": _sag_wear, "points": []}
		return
	var started: bool = sag_stage == 0
	if started:
		sag_stage = 1
		# The dip starts at the lowest bending link: hits below it (on the support under
		# it, the wall under a ceiling) are not hits on the part that bends.
		var base_y: float = INF
		for b: int in bonds:
			base_y = minf(base_y, strain.bond_point(b).y)
		_sag_center = Vector3(center.x, base_y - 0.2, center.z)
	if not started and not policy.deeper and not policy.wore and strain.last_yielded.is_empty():
		return
	# Where it bends and will crack: the middle of the yielded links, each weighted by
	# how overloaded it is (log, so one extreme link can't drag it), snapped to voxels.
	# Hits that weaken one side pull it that way.
	var wsum: float = 0.0
	var wx: float = 0.0
	var wz: float = 0.0
	var lsum: float = 0.0
	for b: int in bonds:
		var r: float = strain.ratio[b]
		var p: Vector3 = strain.bond_point(b)
		var w: float = log(1.0 + maxf(r, 0.0))
		wx += p.x * w
		wz += p.z * w
		wsum += w
		lsum += minf(r, 3.0)
	# Creep alone doesn't move it: the bend stays where it is until a hit moves the load.
	if wsum > 0.0 and (started or not policy.get("creep", false)):
		var vs: float = grid.voxel_size
		_sag_center.x = roundf(wx / wsum / vs) * vs
		_sag_center.z = roundf(wz / wsum / vs) * vs
	var wsum2: float = 0.0
	var nover: int = 0
	for b: int in bonds:
		wsum2 += minf(strain.wear[b], 1.0)
		nover += 1
	_sag_wear = wsum2 / nover if nover > 0 else 0.0
	if started:
		# How hard the weight that moved loads what is left decides how far it bows.
		_sag_share = clampf(lsum / bonds.size() / maxf(tuning.sag_overload_full, 0.001),
			tuning.sag_depth_min_share, 1.0)
	_sag_cells.clear()
	_sag_bonds = bonds
	for b: int in bonds:
		var a: int = b / 3
		_sag_cells[a] = true
		var ax: int = b % 3
		_sag_cells[a + (1 if ax == 0 else (strain._sx if ax == 1 else strain._sxy))] = true
	var zone := AABB(_sag_center, Vector3.ZERO)
	var span: float = 0.0
	for b: int in bonds:
		var p: Vector3 = strain.bond_point(b)
		zone = zone.expand(p)
		span = maxf(span, Vector2(p.x - _sag_center.x, p.z - _sag_center.z).length())
	_sag_span = span + tuning.sag_zone_margin
	# Everything the dip can move: around the lost support out to the span, from where
	# it starts up to the top of the yielded links.
	zone = zone.merge(AABB(Vector3(_sag_center.x - _sag_span, _sag_center.y - 0.2, _sag_center.z - _sag_span),
		Vector3(_sag_span * 2.0, 0.0, _sag_span * 2.0)))
	_sag_zone = zone.grow(tuning.sag_zone_margin)
	_crack_faces(bonds, chunk_set)
	_crack_middle(chunk_set)
	# A few points along the yielded links for dust: first, middle, last.
	var points: Array = []
	for k: int in 3:
		points.append(strain.bond_point(bonds[int((k + 0.5) * bonds.size() / 3.0)]))
	job.sag = {"stage": sag_stage, "zone": _sag_zone, "center": _sag_center, "span": _sag_span, "share": _sag_share, "wear": _sag_wear, "points": points,
		"kick": not policy.get("creep", false)}


## Marks voxels on both sides of each yielded link's face as cracked (darker), more of
## them each stage, in a fixed pattern per link so a crack only ever grows.
func _crack_faces(bonds: PackedInt32Array, chunk_set: Dictionary) -> void:
	var share: int = clampi(roundi(1024.0 * tuning.sag_crack_fraction * (0.35 + 0.65 * _sag_wear)), 0, 1024)
	var cs: int = strain.cs
	for b: int in bonds:
		var axis: int = b % 3
		var c: Vector3i = strain.cell_coords(b / 3)
		var lo: Vector3i = c * cs
		var hi: Vector3i = lo + Vector3i.ONE * (cs - 1)
		# The two voxel layers that meet at the face to the +axis neighbour.
		lo[axis] = lo[axis] + cs - 1
		hi[axis] = lo[axis] + 1
		lo = lo.clamp(Vector3i.ZERO, grid.size - Vector3i.ONE)
		hi = hi.clamp(Vector3i.ZERO, grid.size - Vector3i.ONE)
		for z: int in range(lo.z, hi.z + 1):
			for y: int in range(lo.y, hi.y + 1):
				for x: int in range(lo.x, hi.x + 1):
					var i: int = grid.index(x, y, z)
					var by: int = grid.data[i]
					if by & VoxelGrid.MAT_MASK == 0 or by & VoxelGrid.CRACKED != 0:
						continue
					if ((i * 73856093) ^ (b * 19349663)) & 1023 < share:
						grid.data[i] = by | VoxelGrid.CRACKED
		_add_chunks(chunk_set, lo - Vector3i.ONE, hi + Vector3i.ONE)


## The links crossing the crack line: across the sagging part's longer side at the
## sag centre, from where the dip starts to the top of the zone, over its width.
func _crack_line_bonds() -> PackedInt32Array:
	var out := PackedInt32Array()
	var axis: int = 0 if _sag_zone.size.x >= _sag_zone.size.z else 2
	var other: int = 2 - axis
	var cell_m: float = strain.cs * grid.voxel_size
	var line: int = int(floor((_sag_center[axis] - grid.origin[axis]) / cell_m))
	var y0: int = maxi(0, int(floor((_sag_center.y - 0.2 - grid.origin.y) / cell_m)))
	var y1: int = mini(strain.cdim.y - 1, int(floor((_sag_zone.end.y - grid.origin.y) / cell_m)))
	var w0: int = maxi(0, int(floor((_sag_zone.position[other] - grid.origin[other]) / cell_m)))
	var w1: int = mini(strain.cdim[other] - 1, int(floor((_sag_zone.end[other] - grid.origin[other]) / cell_m)))
	if line < 0 or line >= strain.cdim[axis] - 1:
		return out
	for y: int in range(y0, y1 + 1):
		for w: int in range(w0, w1 + 1):
			var c := Vector3i(0, y, 0)
			c[axis] = line
			c[other] = w
			var ci: int = strain.cell_index(c)
			if strain.solid[ci] > 0:
				out.push_back(ci * 3 + axis)
	return out


## A half of a sagging part that gave way starts tilted about its hinge as far as the
## drawn dip had bent it (deepest at the lost support), so it carries on from where the
## picture was instead of popping back up level.
func _tilt_to_dip(xf: Transform3D, h: Dictionary, g: VoxelGrid) -> Transform3D:
	var reach: float = float(h.sag_reach)
	if reach < 0.1 or _sag_depth <= 0.0:
		return xf
	var angle: float = atan(_sag_depth / reach)
	var axis: Vector3 = h.axis
	var pivot: Vector3 = h.point
	var com: Vector3 = xf * (Vector3(g.size) * g.voxel_size * 0.5)
	# Turn the way that takes its centre down.
	var down := Basis(axis, angle)
	if (down * (com - pivot)).y > (Basis(axis, -angle) * (com - pivot)).y:
		down = Basis(axis, -angle)
	var turn := Transform3D(down, pivot - down * pivot)
	return turn * xf


## The crack where it will break in half: a ragged line across the sagging part right
## over the lost support, on every face it shows on, growing each stage (fixed pattern).
func _crack_middle(chunk_set: Dictionary) -> void:
	var axis: int = 0 if _sag_zone.size.x >= _sag_zone.size.z else 2
	var share: int = clampi(roundi(1024.0 * minf(1.0, 0.45 + 0.55 * _sag_wear)), 0, 1024)
	var lo: Vector3i = grid.to_voxel(_sag_zone.position).clamp(Vector3i.ZERO, grid.size - Vector3i.ONE)
	var hi: Vector3i = grid.to_voxel(_sag_zone.end).clamp(Vector3i.ZERO, grid.size - Vector3i.ONE)
	lo.y = clampi(grid.to_voxel(Vector3(0, _sag_center.y, 0)).y, 0, grid.size.y - 1)
	var line: int = grid.to_voxel(_sag_center)[axis]
	var other: int = 2 - axis
	for y: int in range(lo.y, hi.y + 1):
		for w: int in range(lo[other], hi[other] + 1):
			# The line wanders up to two voxels either side, stepping every few voxels.
			var h: int = ((y * 73856093) ^ ((w / 3) * 19349663)) & 0xFFFF
			var at: int = line + (h % 5) - 2
			for d: int in 2:
				var v := Vector3i(0, y, 0)
				v[axis] = at + d
				v[other] = w
				if not grid.inside(v):
					continue
				var i: int = grid.index(v.x, v.y, v.z)
				var by: int = grid.data[i]
				if by & VoxelGrid.MAT_MASK == 0 or by & VoxelGrid.CRACKED != 0:
					continue
				if ((i * 83492791) & 1023) < share:
					grid.data[i] = by | VoxelGrid.CRACKED
	var box_lo := lo
	var box_hi := hi
	box_lo[axis] = line - 3
	box_hi[axis] = line + 4
	_add_chunks(chunk_set, box_lo - Vector3i.ONE, box_hi + Vector3i.ONE)


## Main thread, after a command: aim the drawn dip at the new stage, with a jolt and
## dust when it gives (none when replaying for a late joiner).
func _sag_show(sag: Dictionary, quiet: bool) -> void:
	var stage: int = int(sag.stage)
	if stage == 0:
		_sag_target = 0.0
		_sag_vel = 0.0
		_sag_depth = 0.0
		_sag_step(0.0)
		_sag_meshes.clear()
		return
	_sag_draw_to = sag.center
	if _sag_target <= 0.0:
		_sag_draw = sag.center
	_sag_draw_span = float(sag.span)
	# Bows as far as its overload allows, deeper as the bent links wear toward giving way.
	_sag_target = tuning.sag_depth * float(sag.get("share", 1.0)) * (0.35 + 0.65 * float(sag.get("wear", 0.0)))
	var zone: AABB = sag.zone
	_sag_meshes.clear()
	var csz: float = CHUNK * grid.voxel_size
	for c: Vector3i in _chunks.keys():
		var box := AABB(grid.origin + Vector3(c) * csz, Vector3.ONE * csz)
		if box.intersects(zone):
			_sag_meshes.append(_chunks[c].mesh)
	if quiet:
		_sag_depth = _sag_target
		_sag_vel = 0.0
		_sag_draw = _sag_draw_to
	elif sag.get("kick", true):
		# A hit makes it give: a quick drop past the new depth, then a bounce that settles.
		# Between hits (creep) it just sinks slowly toward the new depth.
		_sag_vel = maxf(_sag_vel, tuning.sag_depth * tuning.sag_jolt)
		for p: Vector3 in sag.points:
			_spawn_dust(p, 0.5, 300)
	_sag_drawn = INF
	_sag_step(0.0)


## Springs the drawn dip toward its target and hands it to the chunk shaders.
func _sag_step(delta: float) -> void:
	if delta > 0.0:
		var w: float = TAU * tuning.sag_spring_hz
		var step: float = minf(delta, 1.0 / 30.0)
		var t: float = 0.0
		while t < delta - 0.00001:
			var h: float = minf(step, delta - t)
			# Depth in metres down, velocity in m/s down (semi-implicit Euler).
			_sag_vel += (-w * w * (_sag_depth - _sag_target) - 2.0 * tuning.sag_spring_damp * w * _sag_vel) * h
			_sag_depth += _sag_vel * h
			t += h
		# The bend's centre slides to where the load is now worst at the spring's pace.
		var moved: bool = not _sag_draw.is_equal_approx(_sag_draw_to)
		_sag_draw = _sag_draw.lerp(_sag_draw_to, 1.0 - exp(-w * delta))
		if moved:
			_sag_drawn = INF
	if absf(_sag_depth - _sag_drawn) < 0.0002:
		return
	_sag_drawn = _sag_depth
	var v := Vector4(_sag_draw.x, _sag_draw.y, _sag_draw.z, maxf(_sag_depth, 0.0) if _sag_target > 0.0 else 0.0)
	for mi: MeshInstance3D in _sag_meshes:
		if is_instance_valid(mi):
			mi.set_instance_shader_parameter("sag", v)
			mi.set_instance_shader_parameter("sag_span", _sag_draw_span)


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
	d.setup(pts, cols, push, floor_y, tuning, seed, _chip_look(old[0]))


func _chips_from_grid(g: VoxelGrid, xf: Transform3D, push: Vector3, seed: int) -> void:
	_chips_from_points(_chip_points(g), xf, push, seed)


## Picks a bit's chip points (local to its grid) and colours: safe on a worker thread.
func _chip_points(g: VoxelGrid) -> Array:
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
		if pts.size() >= tuning.debris_per_carve:
			break
		pts.push_back((Vector3(g.coords(i)) + Vector3.ONE * 0.5) * g.voxel_size)
		cols.push_back(_colors.get(b & VoxelGrid.MAT_MASK, Color.GRAY))
	return [pts, cols]


func _chips_from_points(pc: Array, xf: Transform3D, push: Vector3, seed: int) -> void:
	var local: PackedVector3Array = pc[0]
	var cols: PackedColorArray = pc[1]
	if local.is_empty():
		return
	var pts := PackedVector3Array()
	pts.resize(local.size())
	for k: int in local.size():
		pts[k] = xf * local[k]
	var d := VoxelDebris.new()
	add_child(d)
	d.setup(pts, cols, push, floor_y, tuning, seed, _chip_look_color(cols[0]))


## The material chips of this voxel byte are drawn with: the map's own voxel shader for
## that stone, so they take the room's light like the wall does (a plain material went
## purple-blue under the hall's ambient while the stone beside it stayed dark brown).
func _chip_look(byte: int) -> Material:
	return materials.get(grid.material_of(byte))


## Same, found from a chip colour (pieces' chip points carry colours, not bytes).
func _chip_look_color(c: Color) -> Material:
	for m: int in _colors:
		if _colors[m] == c:
			return _chip_look(m)
	return null


## A dust cloud of a size (m) for this many voxels breaking or landing.
func _spawn_dust(at: Vector3, size: float, voxels: int) -> void:
	if tuning.dust_per_carve <= 0.0 or voxels <= 0:
		return
	var puffs: int = clampi(roundi(voxels * tuning.dust_per_voxel * tuning.dust_per_carve), 6, tuning.dust_max_puffs)
	VoxelDust.spawn(self, at, size, puffs, tuning)


func _base_color(key: StringName) -> Color:
	var m: Material = materials.get(key)
	if m is ShaderMaterial:
		var c: Variant = (m as ShaderMaterial).get_shader_parameter("color_a")
		if c is Color:
			return c
	return Color(0.5, 0.45, 0.4)
