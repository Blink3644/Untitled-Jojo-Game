extends SceneTree
## Destruction lab: the hall with its voxel bay, a scripted fight's worth of hits on the
## column (a barrage of chips, then heavies), and everything the three layers do after:
## strain snaps, hinged sag, falling pieces, crumbling and chain hits. This process is
## the host. A second copy of the bay in its own physics world plays the client: it only
## receives the host's commands and snapshots, and its voxels must match at the end.
##
## Clip (cloud or Linux), one command:  tools/destruction_lab.sh [out_dir]
## Perf on a real GPU (Windows):         Godot.exe --path . --script res://tools/destruction_lab.gd -- --out=lab
##
## Args: --out=dir, --record (write frames), --seconds=12, --cam=bay|wide|close,
##       --schedule=column (default) | chip | sag (column, then heavies on the sagging
##       bay until it comes down) | chunks (a heavy and a jab combo on the east wall) |
##       column2 (two clean heavies on the column).
## Writes <out>/perf.json: frame times, every command's cost (carve, strain, islands,
## mesh), pieces, chips, and match = host and client voxel checksums are equal.

const CAMS: Dictionary = {
	"hall": {"pos": Vector3(5.0, 2.9, 5.8), "look": Vector3(9.8, 2.7, 1.6), "fov": 66.0},
	"bay": {"pos": Vector3(4.6, 2.6, 8.4), "look": Vector3(9.6, 2.6, 2.4), "fov": 62.0},
	"wide": {"pos": Vector3(2.0, 3.4, 10.0), "look": Vector3(9.4, 2.5, 1.8), "fov": 66.0},
	"close": {"pos": Vector3(7.0, 1.6, 4.6), "look": Vector3(9.4, 1.4, 2.5), "fov": 58.0},
	"wall": {"pos": Vector3(4.0, 1.6, 0.4), "look": Vector3(12.3, 1.4, 0.0), "fov": 55.0},
	"gallery": {"pos": Vector3(0.5, 3.2, 0.0), "look": Vector3(10.0, 3.6, 0.0), "fov": 82.0},
}
const SNAP_HZ: float = 20.0
const CLIENT_DELAY: float = 0.1

var _args: Dictionary = {}
var _map: Node3D
var _host: VoxelStructure
var _client: VoxelStructure
var _client_vp: SubViewport
var _tuning: VoxelDestructionTuning
var _cam: Camera3D
var _out: String = "user://destruction_lab"
var _record: bool = false
var _seconds: float = 12.0
var _t: float = 0.0
var _frame: int = 0
var _schedule: Array = []       # [time, centre, damage, push]
var _frame_ms: PackedFloat32Array = []
var _bay_slab_start: int = 0
var _cmds: Array = []           # stats of every applied command (host)
var _queue: Array = []          # host commands waiting to reach the client: [arrive_t, cmd]
var _snap_t: float = 0.0
var _seed: int = 100
var _label: Label
var _peak_pieces: int = 0
var _gallery_start: int = 0


func _initialize() -> void:
	for a: String in OS.get_cmdline_user_args():
		if a.begins_with("--"):
			var kv := a.substr(2).split("=", true, 1)
			_args[kv[0]] = kv[1] if kv.size() > 1 else "1"
	_out = _args.get("out", _out)
	_record = _args.has("record")
	_seconds = float(_args.get("seconds", "12"))
	DirAccess.make_dir_recursive_absolute(_out.path_join("frames"))
	_tuning = load("res://data/destruction/voxel_destruction.tres") if ResourceLoader.exists("res://data/destruction/voxel_destruction.tres") else VoxelDestructionTuning.new()
	_tuning = _tuning.duplicate()
	if _args.has("cell"):
		_tuning.cell_size = float(_args.cell)
	if _args.has("margin"):
		_tuning.design_margin = float(_args.margin)
	if _args.has("rounds"):
		_tuning.max_strain_rounds = int(_args.rounds)
	var hall_script: GDScript = load("res://scripts/map/mansion_hall.gd")
	_map = hall_script.new()
	var region: AABB = hall_script.get_script_constant_map()["EAST_GALLERY"]
	_map.set("voxel_regions", [region] as Array[AABB])
	root.add_child(_map)
	_setup.call_deferred()


func _setup() -> void:
	var t0: int = Time.get_ticks_usec()
	_host = _map.call("make_voxel_structure", 0, _tuning, true)
	var build_ms: float = (Time.get_ticks_usec() - t0) / 1000.0
	_host.applied.connect(func(s: Dictionary) -> void:
		_cmds.append(s)
		print("[lab] t=%.2f %s" % [_t, JSON.stringify(s)]))
	_host.carve_requested.connect(_host_carve)
	_host.crumble_requested.connect(_host_crumble)
	# The client copy: same grid, own physics world, never simulates.
	_client_vp = SubViewport.new()
	_client_vp.own_world_3d = true
	_client_vp.size = Vector2i(4, 4)
	_client_vp.render_target_update_mode = SubViewport.UPDATE_DISABLED
	root.add_child(_client_vp)
	_client = VoxelStructure.new()
	_client.simulate = false
	_client_vp.add_child(_client)
	var g := VoxelGrid.new(_host.grid.size, _host.grid.voxel_size, _host.grid.origin)
	g.data = _host._source.duplicate()
	g.anchor = _host._source_anchor.duplicate()
	g.materials = _host.grid.materials.duplicate()
	_client.build(g, _host.materials, _tuning)
	print("[lab] bay built in %.1f ms, %d solid voxels" % [build_ms, _host.grid.count_solid()])
	_cam = Camera3D.new()
	root.add_child(_cam)
	_cam.current = true
	var shot: Dictionary = CAMS.get(String(_args.get("cam", "hall")), CAMS.bay)
	_cam.fov = shot.fov
	_cam.look_at_from_position(shot.pos, shot.look, Vector3.UP)
	_build_schedule(String(_args.get("schedule", "column")))
	_gallery_start = _count_above(4.0)
	_bay_slab_start = _count_box(AABB(Vector3(9.0, 4.7, 0.5), Vector3(3.0, 0.3, 4.0)))
	var layer := CanvasLayer.new()
	root.add_child(layer)
	_label = Label.new()
	_label.position = Vector2(20, 16)
	_label.add_theme_font_size_override("font_size", 20)
	_label.add_theme_color_override("font_outline_color", Color.BLACK)
	_label.add_theme_constant_override("outline_size", 6)
	layer.add_child(_label)


## Hits as a fighter standing in the hall would land them on the column (hitting
## toward +x): a barrage of light hits chewing the hall side, then heavies that eat
## through, so the strain layer decides when it gives.
func _build_schedule(kind: String) -> void:
	var col := Vector3(9.4, 0, 2.5)
	var push := Vector3(1, 0, -0.15).normalized()
	var t: float = 1.0
	if kind == "chunks":
		# Review clip: one heavy (18) on the east wall, then a jab combo (6, 6, 10) beside it.
		_schedule.append([1.0, Vector3(12.02, 1.2, -0.9), 18.0, push])
		for k: int in 3:
			_schedule.append([5.0 + k * 0.3, Vector3(12.02, 1.2, 1.1), [6.0, 6.0, 10.0][k], push])
		return
	if kind == "column2":
		# Review clip: two clean heavies on the centre of the column at one height.
		_schedule.append([1.0, col + Vector3(-0.36, 1.2, 0.0), 18.0, push])
		_schedule.append([3.0, col + Vector3(-0.36, 1.2, 0.0), 18.0, push])
		return
	if kind == "wall":
		# Punch a doorway through the east wall into the garden (2 m wide, 2.4 m high),
		# from the hall side, row by row from the floor up.
		for row: int in 6:
			for cx: int in 5:
				for depth: float in [12.1, 12.45]:
					_schedule.append([t, Vector3(depth, 0.3 + row * 0.4, -0.8 + cx * 0.4), 35.0, push])
					t += 0.15
		return
	if kind == "all_columns":
		# Cut every column under the east gallery, one after another: only then does the
		# floor have nothing but the wall (and its own stiffness) to hang from.
		for cz: float in [2.5, -2.0, 7.0, -6.5]:
			var c := Vector3(9.4, 0, cz)
			# Knock a whole drum out (1.0 to 2.2 m), so the top can't settle back onto
			# the stump.
			for k: int in 15:
				_schedule.append([t, c + Vector3(-0.3 + (k % 3) * 0.3, 1.1 + (k / 3) * 0.28, (k % 2) * 0.2 - 0.1), 35.0, push])
				t += 0.4
			t += 3.0
		return
	if kind == "chip":
		for i: int in 12:
			_schedule.append([t, col + Vector3(-0.35, 1.0 + (i % 4) * 0.3, (i % 3 - 1) * 0.2), 9.0, push])
			t += 0.25
		return
	for i: int in 16:
		var y: float = 1.1 + (i % 4) * 0.12
		var z: float = (i % 3 - 1) * 0.18
		_schedule.append([t, col + Vector3(-0.36, y, z), 9.0, push])
		t += 0.09
	for k: int in 5:
		t += 0.55
		_schedule.append([t, col + Vector3(-0.3 + k * 0.12, 1.25, (k % 2) * 0.2 - 0.1), 35.0, push])
	if kind == "sag" or kind == "sag_more":
		# Finish the column off higher up, so nothing of it carries the bay.
		for k: int in 4:
			t += 0.55
			_schedule.append([t, col + Vector3(-0.3 + (k % 2) * 0.3, 1.65 + (k / 2) * 0.3, (k % 2) * 0.2 - 0.1), 35.0, push])
		# The bay now sags on its neighbours: heavies on what is left of the column
		# under the slab wear the bent links, until they give and it comes down.
		for k: int in 6:
			t += 2.2
			_schedule.append([t, col + Vector3(-0.32 + (k / 3) * 0.2, 3.4 + (k % 3) * 0.4, (k % 2) * 0.3 - 0.15), 35.0, push])
	if kind == "sag_more":
		# Then break the beam through on both sides of the lost column: the bay hangs on
		# the slab alone, and the load decides whether that holds.
		t += 2.0
		for side: float in [-1.1, 1.1]:
			for k: int in 6:
				t += 0.6
				_schedule.append([t, col + Vector3(-0.3 + (k % 3) * 0.35, 4.45 + (k / 3) * 0.25, side), 35.0, push])


## The most loaded links right now: where the structure would give next.
func _strain_top(n: int) -> Array:
	var s: VoxelStrain = _host.strain
	var all: Array = []
	for b: int in s.ccount * 3:
		if s.ratio[b] > 0.05:
			all.append([s.ratio[b], b])
	all.sort()
	all.reverse()
	var out: Array = []
	for e: Array in all.slice(0, n):
		var b: int = e[1]
		out.append("r=%.2f axis=%s at %s contact=%d boost=%.1f" % [e[0], "xyz"[b % 3], s.bond_point(b).snappedf(0.05), s.contact[b], s.boost[b]])
	return out


## Solid voxels per 25 cm of height inside the column's footprint (where it was cut).
func _column_profile() -> String:
	var g: VoxelGrid = _host.grid
	var out: PackedStringArray = []
	for band: int in 20:
		var n: int = 0
		for yy: int in 5:
			var y: int = band * 5 + yy
			for z: int in range(g.to_voxel(Vector3(0, 0, 2.15)).z, g.to_voxel(Vector3(0, 0, 2.85)).z):
				for x: int in range(g.to_voxel(Vector3(9.05, 0, 0)).x, g.to_voxel(Vector3(9.75, 0, 0)).x):
					if g.get_v(Vector3i(x, y, z)) != 0:
						n += 1
		out.append(str(n))
	return " ".join(out)


## Voxels in loose pieces whose centre is still above y: a floor that broke off but
## is resting on something (column tops on their stumps) rather than down.
func _loose_high(y: float) -> int:
	var n: int = 0
	for p: VoxelPiece in _host.pieces.values():
		if p.global_position.y > y:
			n += p.grid.count_solid()
	return n


func _awake() -> int:
	var n: int = 0
	for p: VoxelPiece in _host.pieces.values():
		if not p.freeze and not p.sleeping:
			n += 1
			_awake_shapes += p.get_shape_owners().size()
	return n


var _awake_shapes: int = 0


func _take_shapes() -> int:
	var n: int = _awake_shapes
	_awake_shapes = 0
	return n


## Solid voxels inside a box (world space).
func _count_box(box: AABB) -> int:
	var g: VoxelGrid = _host.grid
	var lo: Vector3i = g.to_voxel(box.position)
	var hi: Vector3i = g.to_voxel(box.end)
	var n: int = 0
	for z: int in range(maxi(lo.z, 0), mini(hi.z, g.size.z)):
		for y: int in range(maxi(lo.y, 0), mini(hi.y, g.size.y)):
			for x: int in range(maxi(lo.x, 0), mini(hi.x, g.size.x)):
				if g.get_v(Vector3i(x, y, z)) != 0:
					n += 1
	return n


func _count_above(y: float) -> int:
	var g: VoxelGrid = _host.grid
	var y0: int = int((y - g.origin.y) / g.voxel_size)
	var n: int = 0
	for i: int in g.data.size():
		if g.data[i] != 0 and (i / g.size.x) % g.size.y >= y0:
			n += 1
	return n


func _host_carve(center: Vector3, radius: float, push: Vector3, stress: float = 1.0) -> void:
	_send(_host.make_carve(center, radius, push, _next_seed(), stress))


func _host_crumble(piece_id: int) -> void:
	_send(_host.make_crumble(piece_id, _next_seed()))


func _next_seed() -> int:
	_seed += 1
	return _seed


## Host applies at once; the client gets it a little later, in order (reliable channel).
func _send(cmd: Array) -> void:
	_host.apply_command(cmd)
	_queue.append([_t + 0.05, cmd.duplicate(true)])


func _process(delta: float) -> bool:
	if _label == null:
		return false
	_t += delta
	_frame += 1
	if _frame > 2:
		_frame_ms.append(delta * 1000.0)
		if delta > 0.03:
			print("[lab] slow frame t=%.2f %.1f ms pieces %d physics %.1f ms process %.1f ms awake %d shapes %d %s" % [_t, delta * 1000.0, _host.pieces.size(),
					Performance.get_monitor(Performance.TIME_PHYSICS_PROCESS) * 1000.0, Performance.get_monitor(Performance.TIME_PROCESS) * 1000.0, _awake(), _take_shapes(), _host.frame_cost])
	while not _schedule.is_empty() and float(_schedule[0][0]) <= _t:
		var h: Array = _schedule.pop_front()
		var r: float = _host.radius_for_damage(h[2])
		if _host.touches(h[1], r):
			_send(_host.make_carve(h[1], r, h[3], _next_seed()))
	var creep: Array = _host.host_creep(delta)
	if not creep.is_empty():
		_send(creep)
	while not _queue.is_empty() and float(_queue[0][0]) <= _t:
		_client.apply_command(_queue.pop_front()[1], true)
	_snap_t += delta
	if _snap_t >= 1.0 / SNAP_HZ:
		_snap_t = 0.0
		_client.apply_snapshot(_t + 0.05, _host.snapshot())
	_client.follow_snapshots(_t, CLIENT_DELAY)
	_peak_pieces = maxi(_peak_pieces, _host.pieces.size())
	_label.text = "t %.2f s   frame %.1f ms   commands %d   pieces %d" % [_t, delta * 1000.0, _cmds.size(), _host.pieces.size()]
	if _record:
		_save_frame.call_deferred()
	if _t >= _seconds:
		_finish()
		return true
	return false


func _save_frame() -> void:
	await RenderingServer.frame_post_draw
	var img := root.get_viewport().get_texture().get_image()
	img.save_jpg(_out.path_join("frames/f%05d.jpg" % _frame), 0.9)


func _finish() -> void:
	var faces: int = 0
	for e: Dictionary in _host._chunks.values():
		var sh: Shape3D = (e.shape as CollisionShape3D).shape
		if sh is ConcavePolygonShape3D:
			faces += (sh as ConcavePolygonShape3D).get_faces().size() / 3
	print("[lab] chunk collision triangles %d" % faces)
	while not _queue.is_empty():
		_client.apply_command(_queue.pop_front()[1], true)
	_host.flush()
	_client.flush()
	var sorted := _frame_ms.duplicate()
	sorted.sort()
	var n: int = sorted.size()
	var sum: float = 0.0
	for v: float in sorted:
		sum += v
	var worst: Dictionary = {}
	var carve_ms := PackedFloat32Array()
	var commit_ms := PackedFloat32Array()
	for c: Dictionary in _cmds:
		if c.get("cmd") == "carve" and c.has("ms"):
			carve_ms.append(c.ms)
			commit_ms.append(float(c.get("commit_ms", 0.0)))
			if c.ms > float(worst.get("ms", 0.0)):
				worst = c
	carve_ms.sort()
	commit_ms.sort()
	var report := {
		"frames": n,
		"frame_ms_avg": snappedf(sum / maxf(n, 1), 0.01),
		"frame_ms_p95": snappedf(sorted[int(n * 0.95)] if n > 0 else 0.0, 0.01),
		"frame_ms_max": snappedf(sorted[n - 1] if n > 0 else 0.0, 0.01),
		"commands": _cmds.size(),
		"hit_latency_ms_median": snappedf(carve_ms[carve_ms.size() / 2] if carve_ms.size() > 0 else 0.0, 0.01),
		"hit_latency_ms_max": snappedf(carve_ms[carve_ms.size() - 1] if carve_ms.size() > 0 else 0.0, 0.01),
		"slowest_carve": worst,
		"commit_ms_max": snappedf(commit_ms[commit_ms.size() - 1] if commit_ms.size() > 0 else 0.0, 0.01),
		"threads": OS.get_processor_count(),
		"peak_pieces": _peak_pieces,
		"voxels_left": _host.grid.count_solid(),
		"gallery_voxels_left": _count_above(4.0),
		"bay_slab_left": _count_box(AABB(Vector3(9.0, 4.7, 0.5), Vector3(3.0, 0.3, 4.0))),
		"bay_slab_start": _bay_slab_start,
		"loose_voxels_high": _loose_high(3.5),
		"gallery_voxels_start": _gallery_start,
		"strain_top": _strain_top(8),
		"column_profile": _column_profile(),
		"host_checksum": _host.checksum(),
		"client_checksum": _client.checksum(),
		"match": _host.checksum() == _client.checksum(),
		"recording": _record,
		"renderer": RenderingServer.get_video_adapter_name(),
	}
	var f := FileAccess.open(_out.path_join("perf.json"), FileAccess.WRITE)
	f.store_string(JSON.stringify(report, "  "))
	print("[lab] ", JSON.stringify(report))
	quit()
