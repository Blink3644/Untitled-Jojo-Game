extends SceneTree
## Checks that VoxelStrain's local update() gives the same costs, loads and stresses as
## tracing the whole structure from scratch, through a run of carves that snap links
## and cut parts off:
##   godot --headless --script res://tests/test_voxel_strain.gd
## Builds a small hall bay in code (floor, four columns, a slab, a cantilever).

var failures: int = 0


func check(cond: bool, what: String) -> void:
	if cond:
		print("PASS ", what)
	else:
		failures += 1
		print("FAIL ", what)


func _init() -> void:
	for lever: float in [0.0, 1.75]:
		_run(lever)
	print("voxel strain: %d failure(s)" % failures)
	quit(1 if failures > 0 else 0)


func _bay() -> VoxelGrid:
	var g := VoxelGrid.new(Vector3i(96, 72, 64), 0.05, Vector3.ZERO)
	g.fill_box(AABB(Vector3(0, 0, 0), Vector3(4.8, 0.2, 3.2)), &"stone", true)        # floor
	for c: Vector3 in [Vector3(0.4, 0, 0.4), Vector3(3.6, 0, 0.4), Vector3(0.4, 0, 2.4), Vector3(3.6, 0, 2.4)]:
		g.fill_box(AABB(c, Vector3(0.4, 3.0, 0.4)), &"stone")                          # columns
	g.fill_box(AABB(Vector3(0.2, 3.0, 0.2), Vector3(4.4, 0.3, 2.8)), &"stone")          # slab
	g.fill_box(AABB(Vector3(4.6, 3.0, 1.0), Vector3(0.2, 0.15, 1.2)), &"wood")          # cantilever
	g.fill_box(AABB(Vector3(0.2, 3.3, 0.2), Vector3(4.4, 0.6, 0.1)), &"wood")           # railing wall
	return g


func _run(lever: float) -> void:
	var tuning := VoxelDestructionTuning.new()
	tuning.lever_per_metre = lever
	var g: VoxelGrid = _bay()
	var s := VoxelStrain.new(g, tuning)
	s.calibrate(tuning.design_margin)
	var hits: Array = [
		[Vector3(0.6, 1.2, 0.6), 0.25], [Vector3(0.45, 1.3, 0.6), 0.3], [Vector3(0.75, 1.1, 0.6), 0.3],
		[Vector3(0.6, 1.2, 0.45), 0.35], [Vector3(0.6, 1.2, 0.75), 0.35], [Vector3(2.4, 3.1, 1.4), 0.4],
		[Vector3(3.8, 0.8, 0.6), 0.4], [Vector3(3.8, 0.9, 0.6), 0.42], [Vector3(4.65, 3.05, 1.6), 0.2],
	]
	var total_us: int = 0
	var snapped_total: int = 0
	var seed: int = 1
	for h: Array in hits:
		var res: Dictionary = g.carve(h[0], h[1], 0.35, 0.1, seed, {})
		seed += 1
		var t0: int = Time.get_ticks_usec()
		s.refresh(res.lo, res.hi)
		var snapped: Array = s.solve()
		total_us += Time.get_ticks_usec() - t0
		snapped_total += snapped.size()
		# Remove what was cut off, like VoxelStructure does, then let it settle again.
		var lost: PackedInt32Array = s.take_disconnected()
		if not lost.is_empty():
			var idx := PackedInt32Array()
			for ci: int in lost:
				var c0: Vector3i = s.cell_coords(ci) * s.cs
				for z: int in range(c0.z, mini(c0.z + s.cs, g.size.z)):
					for y: int in range(c0.y, mini(c0.y + s.cs, g.size.y)):
						for x: int in range(c0.x, mini(c0.x + s.cs, g.size.x)):
							var i: int = g.index(x, y, z)
							if g.data[i] != 0:
								idx.push_back(i)
			g.take(idx)
			var t1: int = Time.get_ticks_usec()
			s.refresh_cells(Vector3i.ZERO, s.cdim - Vector3i.ONE)
			s.solve()
			total_us += Time.get_ticks_usec() - t1
		_compare(s, g, tuning, "lever %.2f after hit at %s" % [lever, h[0]])
	print("lever %.2f: %d hits, %d snapped, local strain %.1f ms total" % [lever, hits.size(), snapped_total, total_us / 1000.0])
	check(snapped_total > 0, "lever %.2f: the hits snapped something (test covers snapping)" % lever)


## A fresh strain on the same voxels with the same strengths and snapped links, traced
## from scratch, must agree with the incrementally updated one.
func _compare(s: VoxelStrain, g: VoxelGrid, tuning: VoxelDestructionTuning, label: String) -> void:
	var r := VoxelStrain.new(g, tuning)
	r.boost = s.boost.duplicate()
	r.boost_t = s.boost_t.duplicate()
	# History the solver keeps (contact as built, wear, section depth from built fill).
	r._contact0 = s._contact0.duplicate()
	r._solid0 = s._solid0.duplicate()
	r.wear = s.wear.duplicate()
	r._update_sections(0, r.cdim.x - 1, 0, r.cdim.z - 1)
	r.broken = s.broken.duplicate()
	r.full_trace()
	var cost_bad: int = 0
	var load_bad: int = 0
	var ratio_bad: int = 0
	var worst: String = ""
	for ci: int in s.ccount:
		if r.solid[ci] == 0:
			continue
		if s.icost[ci] != r.icost[ci]:
			cost_bad += 1
			continue
		if absf(s.load[ci] - r.load[ci]) > 1e-3 * maxf(1.0, absf(r.load[ci])):
			load_bad += 1
			if worst.is_empty():
				worst = "cell %s load %.3f vs %.3f" % [s.cell_coords(ci), s.load[ci], r.load[ci]]
	var exact_ratio: bool = tuning.lever_per_metre == 0.0
	for b: int in s.ccount * 3:
		var tol: float = 1e-3 if exact_ratio else 0.35 * maxf(r.ratio[b], 0.05)
		if absf(s.ratio[b] - r.ratio[b]) > tol:
			ratio_bad += 1
	check(cost_bad == 0, "%s: costs match a full trace (%d differ)" % [label, cost_bad])
	check(load_bad == 0, "%s: loads match a full trace (%d differ) %s" % [label, load_bad, worst])
	check(ratio_bad == 0, "%s: stresses match a full trace (%d differ)" % [label, ratio_bad])
