extends SceneTree
## Sag stages (VoxelStructure layer 2): a slab that loses one of its columns bows and
## cracks instead of falling, hits on the sagging slab bow it deeper and then bring it
## down, and two copies fed the same commands agree at every step:
##   godot --headless --script res://tests/test_voxel_sag.gd
## Builds a small bay in code: floor, four columns, a slab.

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
	_test_stages()
	_test_wear()
	_test_creep()
	_test_creep_holds()
	_test_off()
	print("voxel sag: %d failure(s)" % failures)
	quit(1 if failures > 0 else 0)


func _bay() -> VoxelGrid:
	var g := VoxelGrid.new(Vector3i(96, 72, 64), 0.05, Vector3.ZERO)
	g.fill_box(AABB(Vector3(0, 0, 0), Vector3(4.8, 0.2, 3.2)), &"stone", true)        # floor
	for c: Vector3 in [Vector3(0.4, 0, 0.4), Vector3(3.6, 0, 0.4), Vector3(0.4, 0, 2.4), Vector3(3.6, 0, 2.4)]:
		g.fill_box(AABB(c, Vector3(0.4, 3.0, 0.4)), &"stone")                          # columns
	g.fill_box(AABB(Vector3(0.2, 3.0, 0.2), Vector3(4.4, 0.3, 2.8)), &"stone")          # slab
	return g


func _make(tuning: VoxelDestructionTuning) -> VoxelStructure:
	var s := VoxelStructure.new()
	s.threaded = false
	root.add_child(s)
	s.build(_bay(), {}, tuning)
	return s


## Solid voxels at or above y (the slab).
func _slab(s: VoxelStructure) -> int:
	var g: VoxelGrid = s.grid
	var y0: int = int(3.0 / g.voxel_size)
	var n: int = 0
	for i: int in g.data.size():
		if g.data[i] & VoxelGrid.MAT_MASK != 0 and (i / g.size.x) % g.size.y >= y0:
			n += 1
	return n


## Heavy hits through the column at (0.6, *, 0.6), low down, until nothing is left of it
## at that height. Returns the commands, so a second copy can replay them.
func _cut_column(s: VoxelStructure) -> Array:
	var cmds: Array = []
	for k: int in 10:
		if s.sag_stage > 0:
			break
		for z: float in [0.45, 0.6, 0.75]:
			if s.sag_stage > 0:
				break
			var at := Vector3(0.6, 1.2 + (k % 2) * 0.1, z)
			if s.touches(at, 0.3):
				var cmd: Array = s.make_carve(at, 0.3, Vector3.RIGHT, _seed)
				_seed += 1
				s.apply_command(cmd, true)
				cmds.append(cmd)
	return cmds


func _hit(s: VoxelStructure, at: Vector3) -> Array:
	var cmd: Array = s.make_carve(at, 0.3, Vector3.DOWN, _seed)
	_seed += 1
	s.apply_command(cmd, true)
	return cmd


func _test_stages() -> void:
	var tuning := VoxelDestructionTuning.new()
	# This suite tests the strain layer with the old whole-ball carve (cracks off);
	# hit damage itself is tested in test_voxel_damage.gd.
	tuning.crush_fraction = 1.0
	tuning.stress_per_damage = 0.0
	tuning.sag_hit_cap = 2
	tuning.creep_rate = 0.0
	tuning.sag_min_links = 4
	var a: VoxelStructure = _make(tuning)
	var b: VoxelStructure = _make(tuning)
	var slab0: int = _slab(a)
	for cmd: Array in _cut_column(a):
		b.apply_command(cmd, true)
	check(a.sag_stage == 1, "losing a column starts a sag (stage %d)" % a.sag_stage)
	check(_slab(a) >= slab0 - 50, "the slab is still up after losing a column (%d of %d voxels)" % [_slab(a), slab0])
	check(a.strain.yielded_bonds().size() >= 4, "links over the lost column yield (%d)" % a.strain.yielded_bonds().size())
	var cracked: int = 0
	for v: int in a.grid.data:
		if v & VoxelGrid.CRACKED != 0:
			cracked += 1
	check(cracked > 0, "yielded links crack voxels (%d)" % cracked)
	check(a.checksum() == b.checksum() and b.sag_stage == a.sag_stage, "both copies agree after the column goes")
	# A hit on the sagging slab, over the lost column: one stage deeper, still up.
	b.apply_command(_hit(a, Vector3(0.6, 3.2, 0.6)), true)
	check(a.sag_stage == 2, "a hit on the sagging slab bows it deeper (stage %d)" % a.sag_stage)
	# The hole itself and the corner it cuts off over the column go; the rest holds.
	check(_slab(a) >= slab0 * 0.7, "the slab is still up at stage 2 (%d of %d voxels)" % [_slab(a), slab0])
	check(a.checksum() == b.checksum(), "both copies agree at stage 2")
	# More hits on it: it cracks through and comes down within the hit cap.
	var spots: Array = [Vector3(0.9, 3.2, 0.9), Vector3(1.2, 3.2, 0.8), Vector3(0.8, 3.2, 1.2), Vector3(1.3, 3.2, 1.3)]
	var n: int = 0
	for at: Vector3 in spots:
		if a.sag_stage == 0:
			break
		b.apply_command(_hit(a, at), true)
		n += 1
		print("  hit %d: stage %d slab %d pieces %d" % [n, a.sag_stage, _slab(a), a.pieces.size()])
	check(a.sag_stage == 0, "more hits bring it down (stage %d after %d)" % [a.sag_stage, n])
	check(not a.pieces.is_empty(), "the slab comes loose as pieces (%d)" % a.pieces.size())
	var hinged: int = 0
	for p: VoxelPiece in a.pieces.values():
		if p.hinge != null:
			hinged += 1
	check(hinged >= 2, "it breaks in half over the lost column, each half hinged at a support (%d hinged)" % hinged)
	check(_slab(a) < slab0 - 1000, "the slab fell (%d of %d voxels left)" % [_slab(a), slab0])
	check(a.checksum() == b.checksum(), "both copies agree after it falls")
	a.repair()
	check(a.sag_stage == 0 and a.strain.yielded_bonds().is_empty(), "repair clears the sag")
	a.queue_free()
	b.queue_free()


## Hits on the sagging slab wear (crack) its bending links a little more each time,
## which weakens them, and the bow follows the wear; it stays up while it wears.
func _test_wear() -> void:
	var tuning := VoxelDestructionTuning.new()
	# This suite tests the strain layer with the old whole-ball carve (cracks off);
	# hit damage itself is tested in test_voxel_damage.gd.
	tuning.crush_fraction = 1.0
	tuning.stress_per_damage = 0.0
	tuning.sag_min_links = 4
	tuning.sag_hit_cap = 12
	tuning.creep_rate = 0.0
	var a: VoxelStructure = _make(tuning)
	var b: VoxelStructure = _make(tuning)
	for cmd: Array in _cut_column(a):
		b.apply_command(cmd, true)
	check(a.sag_stage == 1, "wear: losing a column starts a sag")
	var last: float = 0.0
	var rising: int = 0
	var hits: int = 0
	for at: Vector3 in [Vector3(0.6, 3.2, 0.6), Vector3(0.9, 3.2, 0.9), Vector3(1.2, 3.2, 0.6)]:
		if not a.touches(at, 0.3) or a.sag_stage == 0:
			continue
		b.apply_command(_hit(a, at), true)
		hits += 1
		var total: float = 0.0
		for w: float in a.strain.wear:
			total += w
		print("  wear hit %d: stage %d wear %.2f total %.2f" % [hits, a.sag_stage, a._sag_wear, total])
		if total > last:
			rising += 1
		last = total
	check(rising >= 1, "wear: hits on it crack the bending links further (%d of %d hits)" % [rising, hits])
	check(a.sag_stage > 1, "wear: it is still bowing, not down (stage %d)" % a.sag_stage)
	check(a.checksum() == b.checksum(), "wear: both copies agree")
	a.queue_free()
	b.queue_free()


## The load alone brings a bad sag down: no more hits, just time (creep steps from the
## host, replayed on the client).
func _test_creep() -> void:
	var tuning := VoxelDestructionTuning.new()
	# This suite tests the strain layer with the old whole-ball carve (cracks off);
	# hit damage itself is tested in test_voxel_damage.gd.
	tuning.crush_fraction = 1.0
	tuning.stress_per_damage = 0.0
	tuning.sag_min_links = 4
	var a: VoxelStructure = _make(tuning)
	var b: VoxelStructure = _make(tuning)
	var slab0: int = _slab(a)
	for cmd: Array in _cut_column(a):
		b.apply_command(cmd, true)
	check(a.sag_stage == 1, "creep: losing a column starts a sag")
	var steps: int = 0
	var t: float = 0.0
	while a.sag_stage > 0 and _slab(a) >= slab0 - 1000 and t < 60.0:
		t += 0.1
		var cmd: Array = a.host_creep(0.1)
		if cmd.is_empty():
			continue
		a.apply_command(cmd, true)
		b.apply_command(cmd, true)
		steps += 1
		if OS.has_environment("CREEP_DEBUG"): print("   t=%.1f stage %d slab %d pieces %d wear %.2f bonds %d" % [t, a.sag_stage, _slab(a), a.pieces.size(), a._sag_wear, a._sag_bonds.size()])
	print("  creep: down after %.1f s (%d steps), slab %d of %d, pieces %d" % [t, steps, _slab(a), slab0, a.pieces.size()])
	check(steps >= 3, "creep: it holds a while before it goes (%d steps)" % steps)
	check(_slab(a) < slab0 - 1000, "creep: the load brings it down with no more hits (%.1f s)" % t)
	var hinged: int = 0
	for p: VoxelPiece in a.pieces.values():
		if p.hinge != null:
			hinged += 1
	check(hinged >= 2, "creep: it cracks in half, each half hinged at a support (%d hinged)" % hinged)
	check(a.checksum() == b.checksum(), "creep: both copies agree")
	a.queue_free()
	b.queue_free()


## Below creep_floor the load never cracks it further: it holds for good.
func _test_creep_holds() -> void:
	var tuning := VoxelDestructionTuning.new()
	# This suite tests the strain layer with the old whole-ball carve (cracks off);
	# hit damage itself is tested in test_voxel_damage.gd.
	tuning.crush_fraction = 1.0
	tuning.stress_per_damage = 0.0
	tuning.sag_min_links = 4
	tuning.creep_floor = 50.0
	var a: VoxelStructure = _make(tuning)
	_cut_column(a)
	var sent: int = 0
	for k: int in 200:
		var cmd: Array = a.host_creep(0.1)
		if not cmd.is_empty():
			a.apply_command(cmd, true)
			sent += 1
	check(a.sag_stage == 1 and sent == 0, "creep: a light load holds for good (stage %d, %d steps)" % [a.sag_stage, sent])
	a.queue_free()


## sag_enabled off: no sagging, the old behaviour.
func _test_off() -> void:
	var tuning := VoxelDestructionTuning.new()
	# This suite tests the strain layer with the old whole-ball carve (cracks off);
	# hit damage itself is tested in test_voxel_damage.gd.
	tuning.crush_fraction = 1.0
	tuning.stress_per_damage = 0.0
	tuning.sag_enabled = false
	var a: VoxelStructure = _make(tuning)
	_cut_column(a)
	check(a.sag_stage == 0 and a.strain.yielded_bonds().is_empty(), "sag off never sags")
	a.queue_free()
