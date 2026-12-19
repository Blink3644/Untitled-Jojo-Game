extends SceneTree
## Hit damage: crush, organic cracks, chunks of the wall's own stone breaking out, cracks
## weakening the strain, and the debris garnish. Builds small walls and columns in code:
##   godot --headless --script res://tests/test_voxel_damage.gd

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
	_test_chips_capped()
	_test_crush_small()
	_test_cracks_organic()
	_test_cracks_join()
	_test_many_hits_one_spot()
	print("voxel damage: %d failure(s)" % failures)
	quit(1 if failures > 0 else 0)


func _make(g: VoxelGrid, mats: Dictionary = {}, tuning: VoxelDestructionTuning = null) -> VoxelStructure:
	var s := VoxelStructure.new()
	s.threaded = false
	root.add_child(s)
	s.build(g, mats, tuning if tuning else VoxelDestructionTuning.new())
	return s


## A 1 m stone wall on an anchored floor.
func _thick_wall() -> VoxelGrid:
	var g := VoxelGrid.new(Vector3i(64, 64, 32), 0.05, Vector3.ZERO)
	g.fill_box(AABB(Vector3(0, 0, 0), Vector3(3.2, 0.2, 1.6)), &"stone", true)
	g.fill_box(AABB(Vector3(0, 0.2, 0.3), Vector3(3.2, 2.8, 1.0)), &"stone")
	return g


func _debris(s: VoxelStructure) -> Array:
	var out: Array = []
	for c: Node in s.get_children():
		if c is VoxelDebris:
			out.append(c)
	return out


## One 35-damage hit throws at most 8 chips, drawn with the stone's own material.
func _test_chips_capped() -> void:
	var stone := ShaderMaterial.new()
	stone.shader = load("res://scripts/map/voxel_surface.gdshader")
	var s := _make(_thick_wall(), {&"stone": stone})
	var at := Vector3(1.6, 1.4, 0.3)
	s.apply_command(s.make_carve(at, s.radius_for_damage(35.0), Vector3.BACK, _seed), false)
	var ds: Array = _debris(s)
	var most: int = 0
	var same_look: bool = not ds.is_empty()
	for d: VoxelDebris in ds:
		most = maxi(most, d.multimesh.instance_count)
		same_look = same_look and d.material_override == stone
	check(not ds.is_empty() and most <= 8, "chips: one hit throws at most 8 chips per cloud (%d clouds, most %d)" % [ds.size(), most])
	check(same_look, "chips: drawn with the stone's own material")
	s.queue_free()


## Solid voxels inside a box (world metres).
func _count(g: VoxelGrid, box: AABB) -> int:
	var lo: Vector3i = g.to_voxel(box.position).clamp(Vector3i.ZERO, g.size)
	var hi: Vector3i = g.to_voxel(box.end).clamp(Vector3i.ZERO, g.size)
	var n: int = 0
	for z: int in range(lo.z, hi.z):
		for y: int in range(lo.y, hi.y):
			for x: int in range(lo.x, hi.x):
				if g.data[g.index(x, y, z)] != 0:
					n += 1
	return n


## A hit removes only a small crushed core: at most 15% of what the old carve took.
func _test_crush_small() -> void:
	var t := VoxelDestructionTuning.new()
	var at := Vector3(1.6, 1.4, 0.3)
	var r: float = minf(t.carve_base + 35.0 * t.carve_per_damage, t.carve_max)
	var g0 := _thick_wall()
	var before: int = (g0.carve(at, r, t.carve_jag, t.crack_band, _seed, t.toughness).indices as PackedInt32Array).size()
	var s := _make(_thick_wall(), {}, t)
	var got: Array = []
	s.applied.connect(func(st: Dictionary) -> void: got.append(st))
	s.apply_command(s.make_carve(at, r, Vector3.BACK, _seed), true)
	var crushed: int = int(got[0].removed) if not got.is_empty() else -1
	var opened: int = int(got[0].get("opened", 0)) if not got.is_empty() else 0
	check(crushed >= 0 and crushed <= before * 0.15, "crush: a 35 hit crushes %d voxels (old carve %d, max 15%%)" % [crushed, before])
	check(opened > 0, "crush: and opens cracks around it (%d voxels)" % opened)
	s.queue_free()


## Flat crack patches: opened voxels whose in-plane neighbours (across axis a) are mostly
## opened too. Returns per voxel the axes it is flat across (bit mask).
func _flat_axes(g: VoxelGrid, set: Dictionary, v: Vector3i) -> int:
	var mask: int = 0
	for a: int in 3:
		var n: int = 0
		for b: int in 3:
			if b == a:
				continue
			for sgn: int in [-1, 1]:
				var w := v
				w[b] += sgn
				if g.inside(w) and set.has(g.index(w.x, w.y, w.z)):
					n += 1
		if n >= 3:
			mask |= 1 << a
	return mask


func _hit_grid(g: VoxelGrid, t: VoxelDestructionTuning, at: Vector3, damage: float) -> PackedInt32Array:
	var r: float = minf(t.carve_base + damage * t.carve_per_damage, t.carve_max)
	g.carve(at, r * t.crush_fraction, t.carve_jag, t.crack_band, _seed, t.toughness)
	_seed += 1
	return g.crack(at, damage, t.crack_params(), t.toughness).opened


## Cracks follow the organic pattern, not the 40 cm strain cells, and spread in 3D.
func _test_cracks_organic() -> void:
	var t := VoxelDestructionTuning.new()
	var g := _thick_wall()
	g.crack_seed = 7
	var set: Dictionary = {}
	for k: int in 6:
		for i: int in _hit_grid(g, t, Vector3(0.9 + (k % 3) * 0.7, 1.0 + (k / 3) * 0.8, 0.3), 35.0):
			set[i] = true
	var cs: int = t.cells_for(g.voxel_size)
	# Flat bits of crack that sit on a 40 cm strain-cell face plane. By chance that is
	# 2 of every 8 slices (25%); cracks cut along the cell grid would be near 100%.
	var flat: int = 0
	var on_plane: int = 0
	var lo := g.size
	var hi := Vector3i(-1, -1, -1)
	for i: int in set:
		var v: Vector3i = g.coords(i)
		lo = lo.min(v)
		hi = hi.max(v)
		var mask: int = _flat_axes(g, set, v)
		for a: int in 3:
			if mask & (1 << a):
				flat += 1
				if v[a] % cs == 0 or v[a] % cs == cs - 1:
					on_plane += 1
	var n: int = set.size()
	var ext: Vector3i = hi - lo + Vector3i.ONE
	var wide: int = int(ext.x >= 3) + int(ext.y >= 3) + int(ext.z >= 3)
	check(n > 0 and on_plane <= flat * 0.32, "cracks organic: %d of %d flat crack bits sit on a cell face (chance 25%%, max 32%%)" % [on_plane, flat])
	check(wide >= 2, "cracks organic: they spread in at least two axes (extent %s)" % ext)


## Two hits 0.5 m apart open more of the stone between them than either alone.
func _test_cracks_join() -> void:
	var t := VoxelDestructionTuning.new()
	var a := Vector3(1.35, 1.4, 0.3)
	var b := Vector3(1.85, 1.4, 0.3)
	var mid := AABB(Vector3(1.35, 1.1, 0.3), Vector3(0.5, 0.6, 1.0))
	var counts: Array = []
	for hits: Array in [[a], [b], [a, b]]:
		var g := _thick_wall()
		g.crack_seed = 3
		var full: int = _count(g, mid)
		for at: Vector3 in hits:
			_hit_grid(g, t, at, 18.0)
		counts.append(full - _count(g, mid))
	check(counts[2] > maxi(counts[0], counts[1]), "cracks join: between two hits %d voxels open (each alone %d, %d)" % [counts[2], counts[0], counts[1]])


## 20 hits on one spot: the damage stays around it (a hole, not the whole wall gone).
func _test_many_hits_one_spot() -> void:
	var t := VoxelDestructionTuning.new()
	var g := VoxelGrid.new(Vector3i(160, 64, 32), 0.05, Vector3.ZERO)
	g.fill_box(AABB(Vector3(0, 0, 0), Vector3(8.0, 0.2, 1.6)), &"stone", true)
	g.fill_box(AABB(Vector3(0, 0.2, 0.3), Vector3(8.0, 2.8, 1.0)), &"stone")
	var s := _make(g, {}, t)
	var at := Vector3(4.0, 1.4, 0.3)
	var keep: float = t.stress_reach + t.crack_cell
	var far := AABB(Vector3(0.0, 0.2, 0.3), Vector3(4.0 - keep, 2.8, 1.0))
	var f0: int = _count(s.grid, far)
	var crushed: int = 0
	s.applied.connect(func(st: Dictionary) -> void: crushed += int(st.get("removed", 0)))
	for k: int in 20:
		s.apply_command(s.make_carve(at, s.radius_for_damage(35.0), Vector3.BACK, _seed + k), true)
	var f1: int = _count(s.grid, far)
	var r: float = s.radius_for_damage(35.0) * t.crush_fraction
	var one: float = 4.0 / 3.0 * PI * pow(r * (1.0 + t.carve_jag) / 0.05, 3.0)
	check(crushed <= one * 1.5, "many hits: 20 hits crush %d voxels (one crater is about %d)" % [crushed, int(one)])
	check(f1 >= f0 * 0.98, "many hits: stone past stress reach + a cell stays (%d of %d)" % [f1, f0])
	s.queue_free()
