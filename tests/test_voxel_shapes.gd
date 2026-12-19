extends SceneTree
## Destruction on things other than a column-and-slab bay: walls and ceilings. Each case
## builds a small piece of building in code, hits it like a fight would, and checks the
## result is what a real one would do, with two copies agreeing:
##   godot --headless --script res://tests/test_voxel_shapes.gd

var failures: int = 0
var _seed: int = 1


func check(cond: bool, what: String) -> void:
	if cond:
		print("PASS ", what)
	else:
		failures += 1
		print("FAIL ", what)


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	_test_wall_hole()
	_test_wall_cut_off()
	_test_room_loses_wall()
	_test_room_wall_cut_off()
	_test_ceiling_hole()
	_test_ceiling_ring()
	print("voxel shapes: %d failure(s)" % failures)
	quit(1 if failures > 0 else 0)


func _grid() -> VoxelGrid:
	var g := VoxelGrid.new(Vector3i(96, 72, 64), 0.05, Vector3.ZERO)
	g.fill_box(AABB(Vector3(0, 0, 0), Vector3(4.8, 0.2, 3.2)), &"stone", true)        # floor
	return g


func _make(g: VoxelGrid) -> VoxelStructure:
	var tuning := VoxelDestructionTuning.new()
	# This suite tests the strain layer with the old whole-ball carve (cracks off);
	# hit damage itself is tested in test_voxel_damage.gd.
	tuning.crush_fraction = 1.0
	tuning.stress_per_damage = 0.0
	var s := VoxelStructure.new()
	s.threaded = false
	root.add_child(s)
	s.build(g, {}, tuning)
	return s


## Solid voxels inside a box (world metres).
func _count(s: VoxelStructure, box: AABB) -> int:
	var g: VoxelGrid = s.grid
	var lo: Vector3i = g.to_voxel(box.position).clamp(Vector3i.ZERO, g.size - Vector3i.ONE)
	var hi: Vector3i = g.to_voxel(box.end).clamp(Vector3i.ZERO, g.size - Vector3i.ONE)
	var n: int = 0
	for z: int in range(lo.z, hi.z):
		for y: int in range(lo.y, hi.y):
			for x: int in range(lo.x, hi.x):
				if g.data[g.index(x, y, z)] & VoxelGrid.MAT_MASK != 0:
					n += 1
	return n


## Hits every spot that still has something there, on both copies.
func _hits(a: VoxelStructure, b: VoxelStructure, spots: Array, radius: float = 0.3) -> int:
	var n: int = 0
	for at: Vector3 in spots:
		if not a.touches(at, radius):
			continue
		var cmd: Array = a.make_carve(at, radius, Vector3.FORWARD, _seed)
		_seed += 1
		a.apply_command(cmd, true)
		b.apply_command(cmd, true)
		n += 1
		if OS.has_environment("SHAPES_DEBUG"):
			print("    hit %s: stage %d yielded %d pieces %d" % [at, a.sag_stage, a.strain.yielded_bonds().size(), a.pieces.size()])
	# Then 20 s with no hits: whatever sags keeps cracking under its load (creep).
	var steps: int = 0
	for k: int in 200:
		var c: Array = a.host_creep(0.1)
		if not c.is_empty():
			a.apply_command(c, true)
			b.apply_command(c, true)
			steps += 1
	if OS.has_environment("SHAPES_DEBUG") and steps > 0:
		print("    creep %d steps: stage %d pieces %d" % [steps, a.sag_stage, a.pieces.size()])
	return n


func _done(a: VoxelStructure, b: VoxelStructure, name: String) -> void:
	check(a.checksum() == b.checksum(), "%s: both copies agree" % name)
	print("  %s: pieces %d, sag stage %d, yielded %d" % [name, a.pieces.size(), a.sag_stage, a.strain.yielded_bonds().size()])
	a.queue_free()
	b.queue_free()


## A wall 4.8 m long, 3 m high, 0.3 m thick.
func _wall() -> VoxelGrid:
	var g := _grid()
	g.fill_box(AABB(Vector3(0, 0.2, 1.4), Vector3(4.8, 3.0, 0.3)), &"stone")
	return g


## A doorway-sized hole punched through the bottom of the middle of a wall: the wall
## above carries over it on both sides (like a lintel), so it stays up.
func _test_wall_hole() -> void:
	var a := _make(_wall())
	var b := _make(_wall())
	var above := AABB(Vector3(1.8, 2.4, 1.4), Vector3(1.2, 0.8, 0.3))
	var before: int = _count(a, above)
	var spots: Array = []
	for y: float in [0.5, 0.9, 1.3, 1.7]:
		for x: float in [2.1, 2.4, 2.7]:
			spots.append(Vector3(x, y, 1.55))
	_hits(a, b, spots)
	var hole: int = _count(a, AABB(Vector3(2.0, 0.3, 1.4), Vector3(0.8, 1.5, 0.3)))
	check(hole < 400, "wall hole: the doorway is open (%d voxels left in it)" % hole)
	check(_count(a, above) >= before * 0.9, "wall hole: the wall above it stays up (%d of %d)" % [_count(a, above), before])
	check(_count(a, AABB(Vector3(0, 0.2, 1.4), Vector3(1.2, 3.0, 0.3))) > 5000, "wall hole: the ends of the wall stand")
	_done(a, b, "wall hole")


## A wall cut through along its whole base has nothing holding it up: it comes down.
func _test_wall_cut_off() -> void:
	var a := _make(_wall())
	var b := _make(_wall())
	var spots: Array = []
	for x: float in range(0, 17):
		spots.append(Vector3(0.15 + x * 0.3, 0.45, 1.55))
	_hits(a, b, spots)
	var up: int = _count(a, AABB(Vector3(0, 1.0, 1.4), Vector3(4.8, 2.2, 0.3)))
	check(up < 2000, "wall cut off: it falls (%d voxels left standing)" % up)
	check(not a.pieces.is_empty(), "wall cut off: as pieces (%d)" % a.pieces.size())
	_done(a, b, "wall cut off")


## A room: four stone walls and a timber ceiling, as in the mansion.
func _room() -> VoxelGrid:
	var g := _grid()
	g.fill_box(AABB(Vector3(0.2, 0.2, 0.2), Vector3(4.4, 2.8, 0.3)), &"stone")    # back
	g.fill_box(AABB(Vector3(0.2, 0.2, 2.7), Vector3(4.4, 2.8, 0.3)), &"stone")    # front
	g.fill_box(AABB(Vector3(0.2, 0.2, 0.2), Vector3(0.3, 2.8, 2.8)), &"stone")    # left
	g.fill_box(AABB(Vector3(4.3, 0.2, 0.2), Vector3(0.3, 2.8, 2.8)), &"stone")    # right
	g.fill_box(AABB(Vector3(0.2, 3.0, 0.2), Vector3(4.4, 0.3, 2.8)), &"wood")     # ceiling (timber)
	return g


func _ceiling(s: VoxelStructure) -> int:
	return _count(s, AABB(Vector3(0.2, 3.0, 0.2), Vector3(4.4, 0.3, 2.8)))


## Knock a big hole through one long wall (2 m wide, up to 2.3 m high): the wall's top
## strip and ends still stand, and the ceiling still rests on the walls, so it holds.
func _test_room_loses_wall() -> void:
	var a := _make(_room())
	var b := _make(_room())
	var c0: int = _ceiling(a)
	var spots: Array = []
	for y: float in [0.5, 1.0, 1.5, 2.0]:
		for x: float in range(0, 8):
			spots.append(Vector3(1.4 + x * 0.3, y, 2.85))
	_hits(a, b, spots)
	var hole: int = _count(a, AABB(Vector3(1.5, 0.3, 2.7), Vector3(1.8, 1.8, 0.3)))
	check(hole < 1500, "room, big hole in a wall: the hole is open (%d left)" % hole)
	check(_ceiling(a) >= c0 * 0.85, "room, big hole in a wall: the ceiling stays up (%d of %d)" % [_ceiling(a), c0])
	_done(a, b, "room big hole")


## Cut a whole long wall through at the base, between its corners: it arches between
## them or comes down, but the ceiling still rests on the other three walls.
func _test_room_wall_cut_off() -> void:
	var a := _make(_room())
	var b := _make(_room())
	var c0: int = _ceiling(a)
	var spots: Array = []
	# Between the corners: the side walls stay whole.
	for x: float in range(0, 12):
		spots.append(Vector3(0.85 + x * 0.3, 0.5, 2.85))
	_hits(a, b, spots)
	# A stone wall cut along its base between sound corners stands as an arch between
	# them (or comes down, if the corners give): either is fine, the ceiling must stay.
	var wall: int = _count(a, AABB(Vector3(0.8, 0.9, 2.7), Vector3(3.2, 1.8, 0.3)))
	print("  room wall cut off: %d wall voxels still up" % wall)
	check(_ceiling(a) >= c0 * 0.5, "room, wall cut at the base: most of the ceiling stays (%d of %d)" % [_ceiling(a), c0])
	_done(a, b, "room wall cut off")


## A hole knocked in the middle of the ceiling from below: the hole goes, the rest stays.
func _test_ceiling_hole() -> void:
	var a := _make(_room())
	var b := _make(_room())
	var c0: int = _ceiling(a)
	_hits(a, b, [Vector3(2.4, 2.95, 1.6), Vector3(2.1, 2.95, 1.6), Vector3(2.7, 2.95, 1.6)], 0.35)
	var hole: int = _count(a, AABB(Vector3(2.2, 3.0, 1.4), Vector3(0.4, 0.3, 0.4)))
	check(hole < 200, "ceiling hole: there is a hole (%d left in it)" % hole)
	check(_ceiling(a) >= c0 * 0.9, "ceiling hole: the rest of the ceiling stays (%d of %d)" % [_ceiling(a), c0])
	_done(a, b, "ceiling hole")


## Hits all round a patch of the ceiling cut it free: that patch falls, the rest stays.
func _test_ceiling_ring() -> void:
	var a := _make(_room())
	var b := _make(_room())
	var c0: int = _ceiling(a)
	var spots: Array = []
	for k: int in 16:
		var ang: float = TAU * k / 16.0
		spots.append(Vector3(2.4 + cos(ang) * 0.8, 3.15, 1.6 + sin(ang) * 0.8))
	_hits(a, b, spots, 0.2)
	var patch: int = _count(a, AABB(Vector3(2.1, 3.0, 1.3), Vector3(0.6, 0.3, 0.6)))
	check(patch < 300, "ceiling ring: the cut-out patch falls (%d left)" % patch)
	check(_ceiling(a) >= c0 * 0.6, "ceiling ring: the rest stays (%d of %d)" % [_ceiling(a), c0])
	_done(a, b, "ceiling ring")
