class_name VoxelStrain
extends RefCounted
## Layer 1, building integrity ("strain"), on a coarse grid of cells (tuning.cell_size).
##
## Every cell's weight is traced down to the static world along the cheapest path:
## straight down is cheap, sideways is dear (bending), hanging from above is in between.
## A link (bond) between two cells can carry contact x strength, where contact is the
## number of solid voxel pairs touching across the cells' shared face. A link that
## carries more than that snaps. Snapping re-routes the load, which can snap more links,
## so a column chewed thin gives way and the beam above it then has to carry its bay
## sideways.
##
## Local updates: carving only ever removes material, so a cell's cost to the world can
## only go up and its links only weaken. After a change, update() re-derives costs for
## just the cells whose cheapest path went through the change (dynamic shortest paths,
## Ramalingam-Reps style), then recomputes loads only in the change's neighbourhood and
## the cone below it down to the world. Cells outside that set provably keep their load,
## so the result equals a full trace (up to float rounding) at a fraction of the cost.
## Everything is deterministic integer/float maths on the grid in a fixed order, so every
## peer gets the same result from the same carves.

const INF_COST: int = 0x3FFFFFFF

var grid: VoxelGrid
var tuning: VoxelDestructionTuning
var cs: int = 4
var cdim: Vector3i
var ccount: int = 0
## Per cell: weight, summed strength of its voxels, solid voxel count, anchored flag.
var mass := PackedFloat32Array()
var strength_sum := PackedFloat32Array()
var arch_sum := PackedFloat32Array()   # per cell: the highest arch_share among its voxels
var bendm_sum := PackedFloat32Array()  # per cell: sum of its voxels' bend_reserve
var solid := PackedInt32Array()
var anchored := PackedByteArray()
## Per cell and +axis (index cell * 3 + axis): solid voxel pairs across the face to the
## next cell, and whether the bond has snapped (1) for good.
var contact := PackedInt32Array()
var broken := PackedByteArray()
## Per bond: extra strength from calibrate(), so the structure as built holds its own
## weight with a margin (like a real building is designed to).
var boost := PackedFloat32Array()
## The same for links that hang a load (tension), calibrated on their own: stone and
## mortar hold in tension only what the design hangs from them, so a column cut through
## drops instead of hanging from the slab on strength meant for carrying it.
var boost_t := PackedFloat32Array()
## Current trace: cost to reach the world (quarter units, INF_COST = cut off), load
## carried, cells walked sideways since the last vertical support (lever arm), and the
## stress ratio per bond (load / capacity, > 1 snaps).
var icost := PackedInt32Array()
var load := PackedFloat32Array()
var run := PackedInt32Array()
var wall_hung := PackedByteArray()  # per cell: its sideways run starts at a wall (not a beam or column)
var ratio := PackedFloat32Array()
## Cells cut off from the world since the last take_disconnected().
var disconnected := PackedInt32Array()
## Stats of the last update(): cells re-costed, cells re-loaded.
var last_recost: int = 0
var last_reload: int = 0
## Totals of the last solve(): rounds, cells re-costed and re-loaded, time.
var solve_stats: Dictionary = {}

var _lever_step: float = 0.0          # lever growth per sideways cell
var _detour_cap: int = 6
var _ec := PackedInt32Array()          # cost of load moving in direction k (0..5)
var _bend := PackedFloat32Array()      # stress factor per direction (sideways: base)
var _sx: int = 0
var _sxy: int = 0
var _dirty := PackedInt32Array()       # cells changed since the last update
var _dirty_mark := PackedByteArray()
var _over := PackedInt32Array()        # bonds set over 1.0 by the last update
## Layer 2 (gradual), yielding: while yield_enabled, a link pushed past its strength only
## because weight moved onto it (it isn't next to where the hit changed the structure)
## yields instead of snapping. It keeps carrying its load, cracked and bent, until
## release_yield(). VoxelStructure decides when (its sag stages).
var yield_enabled: bool = false
var yielded := PackedByteArray()       # per bond: 1 = bent past its strength, still holding
var last_yielded := PackedInt32Array() # bonds that yielded in the last solve(), in order
## per bond: how worn a yielded link is (0..1+). Each hit while it is bent wears it by how
## far past its strength it is; at 1 it can't bend any more and snaps if still overloaded.
var wear := PackedFloat32Array()
## per cell: how deep the solid section it sits in is, in cells (the run of mostly full
## cells straight up and down through it, capped). A sideways link in a deep section,
## like the wall over a doorway, bends far less than one in a thin slab.
var section := PackedByteArray()
## per bond: its contact as built. A link that has lost contact since costs load more to
## go through (see _ecb), so weight finds its way around a hole instead of piling onto
## what is left at its edge. Contact only ever drops, so costs only ever rise.
var _contact0 := PackedInt32Array()
var _solid0 := PackedInt32Array()      # per cell: solid voxels as built
var ratio0 := PackedFloat32Array()     # per bond: its stress as built (after calibrate)
var _direct := PackedInt32Array()      # per cell: stamp of the last solve's changed cells
var _direct_n: int = 0
var _density := PackedFloat32Array()   # by material id
var _strength := PackedFloat32Array()
var _arch := PackedFloat32Array()
var _bendm := PackedFloat32Array()
## Scratch, sized once: stamps instead of clearing per update.
var _stamp := PackedInt32Array()
var _stamp_n: int = 0
var _inv := PackedByteArray()
## Lookup tables (no maths or calls in the hot loops): neighbour and bond per cell and
## direction (-1 off the grid), bond open (contact and not snapped), bond capacity.
var _nbr := PackedInt32Array()
var _bnd := PackedInt32Array()
var _open := PackedByteArray()
var _cap := PackedFloat32Array()
var _cap_t := PackedFloat32Array()
var _tens := PackedByteArray()          # 1 where the last trace hung a load (tension)


func _init(p_grid: VoxelGrid, p_tuning: VoxelDestructionTuning) -> void:
	grid = p_grid
	tuning = p_tuning
	cs = tuning.cells_for(grid.voxel_size)
	cdim = Vector3i(ceili(grid.size.x / float(cs)), ceili(grid.size.y / float(cs)), ceili(grid.size.z / float(cs)))
	ccount = cdim.x * cdim.y * cdim.z
	_sx = cdim.x
	_sxy = cdim.x * cdim.y
	mass.resize(ccount)
	strength_sum.resize(ccount)
	arch_sum.resize(ccount)
	bendm_sum.resize(ccount)
	solid.resize(ccount)
	anchored.resize(ccount)
	contact.resize(ccount * 3)
	broken.resize(ccount * 3)
	yielded.resize(ccount * 3)
	wear.resize(ccount * 3)
	section.resize(ccount)
	section.fill(1)
	_direct.resize(ccount)
	boost.resize(ccount * 3)
	boost.fill(1.0)
	boost_t.resize(ccount * 3)
	boost_t.fill(1.0)
	_tens.resize(ccount * 3)
	icost.resize(ccount)
	icost.fill(INF_COST)
	load.resize(ccount)
	run.resize(ccount)
	wall_hung.resize(ccount)
	ratio.resize(ccount * 3)
	_dirty_mark.resize(ccount)
	_stamp.resize(ccount)
	_inv.resize(ccount)
	_density.resize(16)
	_strength.resize(16)
	_density.fill(1.0)
	_strength.fill(3.0)
	_arch.resize(16)
	_arch.fill(0.0)
	_bendm.resize(16)
	_bendm.fill(1.0)
	for m: int in grid.materials.size():
		var key: StringName = grid.materials[m]
		_density[m + 1] = float(tuning.density.get(key, 1.0))
		_strength[m + 1] = float(tuning.bond_strength.get(key, 3.0))
		_arch[m + 1] = float(tuning.arch_share.get(key, 0.0))
		_bendm[m + 1] = float(tuning.bend_reserve.get(key, 1.0))
	_nbr.resize(ccount * 6)
	_bnd.resize(ccount * 6)
	_open.resize(ccount * 3)
	_cap.resize(ccount * 3)
	_cap_t.resize(ccount * 3)
	for ci: int in ccount:
		var x: int = ci % _sx
		var y: int = (ci / _sx) % cdim.y
		var z: int = ci / _sxy
		var nb: Array[int] = [
			ci + 1 if x + 1 < cdim.x else -1, ci - 1 if x > 0 else -1,
			ci + _sx if y + 1 < cdim.y else -1, ci - _sx if y > 0 else -1,
			ci + _sxy if z + 1 < cdim.z else -1, ci - _sxy if z > 0 else -1]
		for k: int in 6:
			_nbr[ci * 6 + k] = nb[k]
			_bnd[ci * 6 + k] = ((ci if (k & 1) == 0 else nb[k]) * 3 + (k >> 1)) if nb[k] >= 0 else -1
	_detour_cap = maxi(1, tuning.detour_cap)
	_lever_step = tuning.lever_per_metre * cs * grid.voxel_size
	_ec.resize(6)
	_bend.resize(6)
	for k: int in 6:
		var c: float = tuning.sideways_factor
		if k == 3:
			c = 1.0
		elif k == 2:
			c = tuning.sideways_factor * tuning.hang_factor
		_ec[k] = maxi(1, roundi(c * 4.0))
		_bend[k] = tuning.bend_factor
	_bend[3] = 1.0
	_bend[2] = tuning.tension_factor
	refresh(Vector3i.ZERO, grid.size - Vector3i.ONE)
	_contact0 = contact.duplicate()
	_solid0 = solid.duplicate()
	_update_sections(0, cdim.x - 1, 0, cdim.z - 1)
	_dirty.clear()
	_dirty_mark.fill(0)


func cell_index(c: Vector3i) -> int:
	return c.x + c.y * cdim.x + c.z * cdim.x * cdim.y


func cell_coords(i: int) -> Vector3i:
	return Vector3i(i % cdim.x, (i / cdim.x) % cdim.y, i / (cdim.x * cdim.y))


func cell_of_voxel(v: Vector3i) -> int:
	return cell_index(Vector3i(v.x / cs, v.y / cs, v.z / cs))


func reaches_world(ci: int) -> bool:
	return icost[ci] < INF_COST


## World-space centre of a cell's shared face with its +axis neighbour.
func bond_point(bond: int) -> Vector3:
	var c: Vector3i = cell_coords(bond / 3)
	var axis: int = bond % 3
	var p := (Vector3(c) + Vector3(0.5, 0.5, 0.5)) * cs
	p[axis] += cs * 0.5
	return grid.origin + p * grid.voxel_size


## Recounts cells and contacts for voxels in [lo, hi] (after a carve or a removal) and
## remembers which cells changed for the next update().
func refresh(lo: Vector3i, hi: Vector3i) -> void:
	var clo := Vector3i(maxi(lo.x / cs - 1, 0), maxi(lo.y / cs - 1, 0), maxi(lo.z / cs - 1, 0))
	var chi := Vector3i(mini(hi.x / cs + 1, cdim.x - 1), mini(hi.y / cs + 1, cdim.y - 1), mini(hi.z / cs + 1, cdim.z - 1))
	for cz: int in range(clo.z, chi.z + 1):
		for cy: int in range(clo.y, chi.y + 1):
			for cx: int in range(clo.x, chi.x + 1):
				_count_cell(cx, cy, cz)
	_update_sections(clo.x, chi.x, clo.z, chi.z)


## Only these cells are re-counted: [lo, hi] in cell coordinates (no border).
func refresh_cells(clo: Vector3i, chi: Vector3i) -> void:
	clo = clo.clamp(Vector3i.ZERO, cdim - Vector3i.ONE)
	chi = chi.clamp(Vector3i.ZERO, cdim - Vector3i.ONE)
	for cz: int in range(clo.z, chi.z + 1):
		for cy: int in range(clo.y, chi.y + 1):
			for cx: int in range(clo.x, chi.x + 1):
				_count_cell(cx, cy, cz)
	_update_sections(clo.x, chi.x, clo.z, chi.z)


## Recounts the given cells and their neighbours (a loose part was taken out).
func refresh_list(cells: PackedInt32Array) -> void:
	_stamp_n += 1
	var st: int = _stamp_n
	for ci: int in cells:
		for k: int in 7:
			var n: int = ci if k == 6 else _nbr[ci * 6 + k]
			if n >= 0 and _stamp[n] != st:
				_stamp[n] = st
				_count_cell(n % _sx, (n / _sx) % cdim.y, n / _sxy)
	var cols: Dictionary = {}
	for ci: int in cells:
		cols[Vector2i(ci % _sx, ci / _sxy)] = true
	for c: Vector2i in cols.keys():
		_update_sections(maxi(c.x - 1, 0), mini(c.x + 1, cdim.x - 1), maxi(c.y - 1, 0), mini(c.y + 1, cdim.z - 1))


## Re-measures the section depth of every cell in these columns of cells (x, z ranges)
## and marks the cells whose depth changed, so their sideways links get new strengths.
func _update_sections(x0: int, x1: int, z0: int, z1: int) -> void:
	var cap: int = clampi(tuning.section_cap, 1, 255)
	for cz: int in range(z0, z1 + 1):
		for cx: int in range(x0, x1 + 1):
			var cy: int = 0
			while cy < cdim.y:
				var ci: int = cx + cy * _sx + cz * _sxy
				if not _full(ci):
					_set_section(ci, 1)
					cy += 1
					continue
				var top: int = cy
				while top + 1 < cdim.y and _full(cx + (top + 1) * _sx + cz * _sxy):
					top += 1
				var d: int = mini(top - cy + 1, cap)
				for y: int in range(cy, top + 1):
					_set_section(cx + y * _sx + cz * _sxy, d)
				cy = top + 1


## Still holds at least section_fill of what it held as built (a wall slice that only
## ever filled a quarter of its cells counts while most of that quarter is there).
func _full(ci: int) -> bool:
	if solid[ci] == 0:
		return false
	var built: int = _solid0[ci] if ci < _solid0.size() else solid[ci]
	return solid[ci] >= maxi(1, roundi(built * tuning.section_fill)) and built * 8 >= cs * cs * cs


func _set_section(ci: int, d: int) -> void:
	if section[ci] != d:
		section[ci] = d
		_mark_dirty(ci)
		for k: int in [0, 1, 4, 5]:
			var n: int = _nbr[ci * 6 + k]
			if n >= 0:
				_mark_dirty(n)


func _mark_dirty(ci: int) -> void:
	if _dirty_mark[ci] == 0:
		_dirty_mark[ci] = 1
		_dirty.push_back(ci)


func _count_cell(cx: int, cy: int, cz: int) -> void:
	var ci: int = cx + cy * _sx + cz * _sxy
	var m: float = 0.0
	var st: float = 0.0
	var ar: float = 0.0
	var bm: float = 0.0
	var n: int = 0
	var anc: int = 0
	var con0: int = 0
	var con1: int = 0
	var con2: int = 0
	var x0: int = cx * cs
	var y0: int = cy * cs
	var z0: int = cz * cs
	var gs: Vector3i = grid.size
	var x1: int = mini(x0 + cs, gs.x)
	var y1: int = mini(y0 + cs, gs.y)
	var z1: int = mini(z0 + cs, gs.z)
	var gx: int = gs.x
	var gxy: int = gx * gs.y
	var data: PackedByteArray = grid.data
	var anchor: PackedByteArray = grid.anchor
	# Cracked stone holds less (it weighs the same): damage builds up, so a battered
	# column or wall bows and fails gradually instead of only when cut through.
	var weak: float = tuning.cracked_strength
	for z: int in range(z0, z1):
		for y: int in range(y0, y1):
			var row: int = y * gx + z * gxy
			for x: int in range(x0, x1):
				var i: int = row + x
				var b: int = data[i]
				if b == 0:
					continue
				var mat: int = b & VoxelGrid.MAT_MASK
				n += 1
				m += _density[mat]
				if b & VoxelGrid.HIT_CRACKED:
					st += _strength[mat] * weak
					bm += _bendm[mat] * weak
				else:
					st += _strength[mat]
					bm += _bendm[mat]
				ar = maxf(ar, _arch[mat])
				if anchor[i]:
					anc = 1
				# Contacts across this cell's +x, +y, +z faces.
				if x == x1 - 1 and x + 1 < gx and data[i + 1] != 0:
					con0 += 1
				if y == y1 - 1 and y + 1 < gs.y and data[i + gx] != 0:
					con1 += 1
				if z == z1 - 1 and z + 1 < gs.z and data[i + gxy] != 0:
					con2 += 1
	var changed: bool = solid[ci] != n or anchored[ci] != anc or mass[ci] != m or strength_sum[ci] != st
	mass[ci] = m
	strength_sum[ci] = st
	arch_sum[ci] = ar
	bendm_sum[ci] = bm
	solid[ci] = n
	anchored[ci] = anc
	var cons: Array[int] = [con0, con1, con2]
	for a: int in 3:
		if contact[ci * 3 + a] != cons[a]:
			contact[ci * 3 + a] = cons[a]
			# Both cells across the face changed.
			var nb: int = ci + (1 if a == 0 else (_sx if a == 1 else _sxy))
			if nb < ccount:
				_mark_dirty(nb)
			changed = true
	if changed:
		_mark_dirty(ci)


## Bond strength: contact x the weaker side's average voxel strength.
func capacity(bond: int) -> float:
	var a: int = bond / 3
	var axis: int = bond % 3
	var b: int = a + (1 if axis == 0 else (_sx if axis == 1 else _sxy))
	var sa: float = strength_sum[a] / maxf(solid[a], 1)
	var sb: float = strength_sum[b] / maxf(solid[b], 1)
	var deep: float = 1.0
	if axis != 1:
		deep = pow(float(mini(section[a], section[b])), tuning.section_power)
	var cracked: float = 1.0 - tuning.wear_weakens * minf(wear[bond], 1.0) if bond < wear.size() else 1.0
	return contact[bond] * minf(sa, sb) * boost[bond] * deep * cracked


func capacity_tension(bond: int) -> float:
	return capacity(bond) / boost[bond] * boost_t[bond]


## Makes the intact structure stand, like a real building designed for its own weight:
## links get stronger until none carries more than `margin` of what it can hold.
## Strength is smoothed over neighbouring links (a max over `spread` cells each way), so
## a whole column layer is as strong as its most loaded link and damage has to eat a
## real share of the section before it gives. Call once after building, before any
## carve. Returns the highest ratio found before.
func calibrate(margin: float, spread: int = 2) -> float:
	full_trace()
	var worst: float = 0.0
	var need := PackedFloat32Array()
	need.resize(ccount * 3)
	var need_t := PackedFloat32Array()
	need_t.resize(ccount * 3)
	# Stone is far stronger squeezed than bent: links carrying weight straight down get
	# a bigger reserve (compression_margin), so a wall or column takes the weight of a
	# hole beside it; bending and hanging links keep the thin design margin.
	var squeeze: float = minf(margin, tuning.compression_margin)
	for b: int in ccount * 3:
		worst = maxf(worst, ratio[b])
		var m: float = squeeze if b % 3 == 1 else margin
		if b % 3 != 1:
			# Timber is built with more to spare in bending (bend_reserve): a wooden floor
			# takes a fair extra load before it starts to bow.
			var a: int = b / 3
			var o: int = a + (1 if b % 3 == 0 else _sxy)
			if o < ccount and solid[a] > 0 and solid[o] > 0:
				m /= maxf(1.0, minf(bendm_sum[a] / solid[a], bendm_sum[o] / solid[o]))
		need[b] = 1.0 if _tens[b] else maxf(1.0, ratio[b] / m)
		need_t[b] = maxf(1.0, ratio[b] / margin) if _tens[b] else 1.0
	boost = _max_filter(need, spread)
	boost_t = _max_filter(need_t, spread)
	# Stone that carries a wall above it carries itself across a gap as an arch, which
	# is squeezing too: sideways links in a deep section get the material's arch_share
	# of the strength of the links carrying weight down through either cell. A shallow
	# section (a slab, a beam) has to bend instead and gets less, none one cell deep;
	# wood never arches (its share is 0), it bends. Without this a wall, which carries
	# nothing sideways as built, could not span the smallest hole.
	for ci: int in ccount:
		if solid[ci] == 0:
			continue
		var v: float = boost[ci * 3 + 1]
		if ci >= _sx:
			v = maxf(v, boost[(ci - _sx) * 3 + 1])
		for k: int in [0, 1, 4, 5]:
			var bnd: int = _bnd[ci * 6 + k]
			if bnd < 0:
				continue
			var n: int = _nbr[ci * 6 + k]
			if solid[n] == 0:
				continue
			# Any stone in a cell carries the arch through it (cells are 40 cm, so a wall's
			# top and the ceiling on it share a row).
			var mat_share: float = minf(arch_sum[ci], arch_sum[n])
			var d: int = mini(section[ci], section[n])
			var arch: float = clampf(float(d - 1) / maxf(float(tuning.arch_depth - 1), 1.0), 0.0, 1.0)
			var floor_b: float = v * mat_share * arch
			if boost[bnd] < floor_b:
				boost[bnd] = floor_b
	full_trace()   # ratios with the new strengths
	ratio0 = ratio.duplicate()
	return worst


## Is this cell part of a wall (not a beam or a column)? Deep non-timber section, and
## the cell under it runs on both sides along x or z (a column is too narrow).
func _is_wall(m: int) -> bool:
	if is_timber(m) or section[m] < tuning.arch_depth:
		return false
	var b: int = m - _sx if m >= _sx and solid[m - _sx] > 0 else m
	for step: int in [1, _sxy]:
		var l: int = b - step
		var r: int = b + step
		if l >= 0 and r < ccount and solid[l] > 0 and solid[r] > 0 and not is_timber(l) and not is_timber(r):
			return true
	return false


## Is this cell timber (most of its voxels bend, see bend_reserve)?
func is_timber(ci: int) -> bool:
	return solid[ci] > 0 and bendm_sum[ci] > solid[ci] * 1.5


## Separable max filter of a per-bond array, per bond axis: along x, then y, then z.
func _max_filter(need: PackedFloat32Array, spread: int) -> PackedFloat32Array:
	var strides: Array[int] = [1, cdim.x, cdim.x * cdim.y]
	for d: int in 3:
		var out := need.duplicate()
		var st: int = strides[d]
		for ci: int in ccount:
			var cd: int = (ci % _sx) if d == 0 else ((ci / _sx) % cdim.y if d == 1 else ci / _sxy)
			var lo: int = maxi(-spread, -cd)
			var hi: int = mini(spread, cdim[d] - 1 - cd)
			for axis: int in 3:
				var m: float = need[ci * 3 + axis]
				for o: int in range(lo, hi + 1):
					m = maxf(m, need[(ci + o * st) * 3 + axis])
				out[ci * 3 + axis] = m
		need = out
	return need


## Runs the load trace and snaps overloaded bonds, round after round until nothing more
## snaps. Only the cells touched since the last call are re-traced. Returns the bonds
## that snapped: [[bond, ratio, round], ...] in a fixed order.
func solve() -> Array:
	var snapped: Array = []
	solve_stats = {"rounds": 0, "recost": 0, "reload": 0, "us": 0}
	last_yielded.clear()
	var carry := PackedInt32Array()   # overloaded links left for a later round
	for rnd: int in maxi(1, tuning.max_strain_rounds):
		var t0: int = Time.get_ticks_usec()
		update()
		solve_stats.rounds += 1
		solve_stats.recost += last_recost
		solve_stats.reload += last_reload
		solve_stats.us += Time.get_ticks_usec() - t0
		for b: int in carry:
			if broken[b] == 0 and ratio[b] > 1.0:
				_over.push_back(b)
		carry.clear()
		if _over.is_empty():
			break
		_over.sort()
		# Links that bend (yield) do so now; of the rest, the worst-overloaded go first and
		# the others only snap if they are still overloaded once the load has moved off
		# those (a wall hanging from a ceiling tears at its weak top joint, it does not
		# rip the ceiling down with it).
		var cand := PackedInt32Array()
		var worst: float = 0.0
		var last: int = -1
		for b: int in _over:
			if b == last or broken[b] != 0 or ratio[b] <= 1.0:
				continue
			last = b
			var a: int = b / 3
			var axis: int = b % 3
			var other: int = a + (1 if axis == 0 else (_sx if axis == 1 else _sxy))
			if yield_enabled and wear[b] < 1.0 and _direct[a] != _direct_n and _direct[other] != _direct_n:
				if yielded[b] == 0:
					yielded[b] = 1
					last_yielded.push_back(b)
				continue
			cand.push_back(b)
			worst = maxf(worst, ratio[b])
		var first: float = maxf(1.0, worst * tuning.snap_worst_share)
		var n_snapped: int = 0
		for b: int in cand:
			if ratio[b] < first:
				carry.push_back(b)
				continue
			var a: int = b / 3
			var axis: int = b % 3
			var other: int = a + (1 if axis == 0 else (_sx if axis == 1 else _sxy))
			snapped.append([b, ratio[b], rnd])
			n_snapped += 1
			broken[b] = 1
			yielded[b] = 0
			_open[b] = 0
			_mark_dirty(a)
			_mark_dirty(other)
		if n_snapped == 0:
			break
	return snapped


## Call when a hit has changed the grid (after refresh(), before the first solve() for
## it): links within `rings` cells of what it changed are where the hit tears the
## structure, and snap. Whatever the snapping overloads further away, in this and later
## solves for the same hit, is weight moving onto it, and yields while yield_enabled.
func begin_hit(rings: int = 1) -> void:
	_direct_n += 1
	var front := PackedInt32Array()
	for ci: int in _dirty:
		if _direct[ci] != _direct_n:
			_direct[ci] = _direct_n
			front.push_back(ci)
	for ring: int in maxi(0, rings):
		var next := PackedInt32Array()
		for ci: int in front:
			for k: int in 6:
				var n: int = _nbr[ci * 6 + k]
				if n >= 0 and _direct[n] != _direct_n:
					_direct[n] = _direct_n
					next.push_back(n)
		front = next


## A hit shakes what is bent: each of these links (the ones bending, see
## stressed_bonds) cracks further by rate x how far its load is past `floor` of its
## strength. Cracking weakens a link (wear_weakens of its strength at 1), and a link worn
## through can't bend any more: it snaps if it is still overloaded. Changed links are
## marked dirty so the next solve() re-checks them. Returns how many wore through.
func wear_bent(bonds: PackedInt32Array, rate: float, floor: float) -> int:
	var through: int = 0
	if rate <= 0.0:
		return 0
	for b: int in bonds:
		if broken[b] != 0:
			continue
		var add: float = maxf(ratio[b] - floor, 0.0) * rate * reach_factor(b)
		if add <= 0.0:
			continue
		var before: float = wear[b]
		wear[b] = before + add
		if before < 1.0 and wear[b] >= 1.0:
			through += 1
		var a: int = b / 3
		var axis: int = b % 3
		_mark_dirty(a)
		_mark_dirty(a + (1 if axis == 0 else (_sx if axis == 1 else _sxy)))
	return through


## How much faster a link cracks for hanging out past hang_reach from a wall that holds
## it up: (distance / hang_reach)^2, at least 1. Joists in wall pockets carry weight
## but not a long overhang; a beam over columns can, so those don't count.
func reach_factor(bond: int) -> float:
	if tuning.hang_reach <= 0.0:
		return 1.0
	var a: int = bond / 3
	var axis: int = bond % 3
	var o: int = a + (1 if axis == 0 else (_sx if axis == 1 else _sxy))
	if o >= ccount:
		return 1.0
	if wall_hung[a] == 0 and wall_hung[o] == 0:
		return 1.0
	var d: float = mini(run[a], run[o]) * cs * grid.voxel_size / tuning.hang_reach
	return maxf(1.0, d * d)


## Snaps these links outright (a crack runs through them).
func break_bonds(bonds: PackedInt32Array) -> void:
	for b: int in bonds:
		if broken[b] != 0:
			continue
		broken[b] = 1
		yielded[b] = 0
		_open[b] = 0
		var a: int = b / 3
		var axis: int = b % 3
		_mark_dirty(a)
		_mark_dirty(a + (1 if axis == 0 else (_sx if axis == 1 else _sxy)))


## Cracks these links through at once (the part gave way however little it was
## loaded): they keep wear_weakens less strength and can no longer bend.
func wear_through(bonds: PackedInt32Array) -> void:
	for b: int in bonds:
		if broken[b] == 0:
			wear[b] = maxf(wear[b], 1.0)
			var a: int = b / 3
			var axis: int = b % 3
			_mark_dirty(a)
			_mark_dirty(a + (1 if axis == 0 else (_sx if axis == 1 else _sxy)))


## Links that bend visibly, in order: every yielded one, and every sideways one loaded at
## least `floor` of its strength and `rise` times what it carried as built (weight that
## moved onto it, so it deflects). skip_direct leaves out links next to the current hit (stress
## around a fresh hole is not a part bending).
func stressed_bonds(rise: float, floor: float, skip_direct: bool) -> PackedInt32Array:
	var out := PackedInt32Array()
	var has0: bool = ratio0.size() == ratio.size()
	for b: int in ratio.size():
		if broken[b] != 0:
			continue
		if yielded[b] != 0:
			out.push_back(b)
			continue
		if b % 3 == 1 or _open[b] == 0:
			continue
		var r: float = ratio[b]
		if r < floor or r < (ratio0[b] if has0 else 0.0) * rise:
			continue
		if skip_direct:
			var a: int = b / 3
			var o: int = a + (1 if b % 3 == 0 else _sxy)
			if _direct[a] == _direct_n or _direct[o] == _direct_n:
				continue
		out.push_back(b)
	return out


## Every yielded link, in order.
func yielded_bonds() -> PackedInt32Array:
	var out := PackedInt32Array()
	for b: int in yielded.size():
		if yielded[b] != 0:
			out.push_back(b)
	return out


## The yielded links stop holding on: the next solve() (with yield_enabled off) snaps the
## ones still overloaded, which brings down what they held.
func release_yield() -> void:
	for b: int in yielded.size():
		if yielded[b] != 0:
			yielded[b] = 0
			var a: int = b / 3
			var axis: int = b % 3
			_mark_dirty(a)
			_mark_dirty(a + (1 if axis == 0 else (_sx if axis == 1 else _sxy)))


## These yielded links stop holding on and crack through (so they can't bend again):
## the next solve() snaps the ones still overloaded. Other yielded links keep holding.
func release_yield_list(bonds: PackedInt32Array) -> void:
	for b: int in bonds:
		if yielded[b] != 0:
			yielded[b] = 0
	wear_through(bonds)


## Cells cut off since the last call, in a fixed order (and forgets them).
func take_disconnected() -> PackedInt32Array:
	var out: PackedInt32Array = disconnected
	disconnected = PackedInt32Array()
	out.sort()
	return out


## Re-derives open/capacity for the bonds of the given cells.
func _refresh_bonds(cells: PackedInt32Array) -> void:
	for ci: int in cells:
		for k: int in 6:
			var b: int = _bnd[ci * 6 + k]
			if b >= 0:
				_open[b] = 1 if contact[b] > 0 and broken[b] == 0 else 0
				_cap[b] = capacity(b) if _open[b] else 0.0
				_cap_t[b] = capacity_tension(b) if _open[b] else 0.0


func _refresh_all_bonds() -> void:
	for b: int in ccount * 3:
		var a: int = b / 3
		var axis: int = b % 3
		var other: int = a + (1 if axis == 0 else (_sx if axis == 1 else _sxy))
		if other >= ccount or contact[b] == 0 or broken[b] != 0:
			_open[b] = 0
			_cap[b] = 0.0
			_cap_t[b] = 0.0
		else:
			_open[b] = 1
			_cap[b] = capacity(b)
			_cap_t[b] = capacity_tension(b)


## What it costs load to step across bond in direction k: the plain step cost, times how
## much of its built contact the link has lost (capped at detour_cap).
func _ecb(bond: int, k: int) -> int:
	var c: int = contact[bond]
	var c0: int = _contact0[bond] if bond < _contact0.size() else c
	if c <= 0 or c >= c0:
		return _ec[k]
	return _ec[k] * clampi(roundi(float(c0) / c), 1, _detour_cap)


# ------------------------------------------------------------------ neighbours
# Direction k: 0 +x, 1 -x, 2 +y, 3 -y (down), 4 +z, 5 -z. k ^ 1 is the opposite.

func _nb(ci: int, k: int) -> int:
	match k:
		0:
			return ci + 1 if ci % _sx + 1 < cdim.x else -1
		1:
			return ci - 1 if ci % _sx > 0 else -1
		2:
			return ci + _sx if (ci / _sx) % cdim.y + 1 < cdim.y else -1
		3:
			return ci - _sx if (ci / _sx) % cdim.y > 0 else -1
		4:
			return ci + _sxy if ci / _sxy + 1 < cdim.z else -1
		_:
			return ci - _sxy if ci / _sxy > 0 else -1


func _bond_of(ci: int, ni: int, k: int) -> int:
	return (ci if (k & 1) == 0 else ni) * 3 + (k >> 1)


## Live link from ci to its neighbour ni across bond.
func _alive(ni: int, bond: int) -> bool:
	return solid[ni] > 0 and contact[bond] > 0 and broken[bond] == 0


# ------------------------------------------------------------------ full trace

## Traces every cell from scratch (build time, and the reference the tests compare
## update() against).
func full_trace() -> void:
	_refresh_all_bonds()
	ratio.fill(0.0)
	icost.fill(INF_COST)
	run.fill(0)
	wall_hung.fill(0)
	var heap := PackedInt64Array()
	for ci: int in ccount:
		if solid[ci] > 0 and anchored[ci]:
			icost[ci] = 0
			heap.push_back(ci)
	_dijkstra(heap, false)
	# Loads, highest cost first.
	var keys := PackedInt64Array()
	for ci: int in ccount:
		load[ci] = mass[ci]
		if solid[ci] > 0 and icost[ci] < INF_COST:
			keys.push_back((icost[ci] << 32) | ci)
	keys.sort()
	for key: int in keys:
		run[int(key & 0xFFFFFFFF)] = _canonical_run(int(key & 0xFFFFFFFF))
	for oi: int in range(keys.size() - 1, -1, -1):
		_send_load(int(keys[oi] & 0xFFFFFFFF), false)
	_over.clear()
	disconnected.clear()
	_dirty.clear()
	_dirty_mark.fill(0)


## Dijkstra over cells from the seeds in `heap` (keys = cost << 32 | cell, a binary
## min-heap is rebuilt from them). only_inv: relax only into cells marked in _inv
## (repairing an invalidated set); otherwise into any cell with a higher cost.
func _dijkstra(seeds: PackedInt64Array, only_inv: bool) -> void:
	var heap := PackedInt64Array()
	for c: int in seeds:
		_heap_push(heap, (icost[c] << 32) | c)
	while not heap.is_empty():
		var top: int = _heap_pop(heap)
		var ci: int = top & 0xFFFFFFFF
		var d: int = top >> 32
		if d != icost[ci]:
			continue
		for k: int in 6:
			var ni: int = _nbr[ci * 6 + k]
			if ni < 0:
				continue
			if only_inv and _inv[ni] == 0:
				continue
			var bond: int = _bnd[ci * 6 + k]
			if not (_open[bond] != 0):
				continue
			# ni's load flows to ci: direction k ^ 1.
			var nc: int = d + _ecb(bond, k ^ 1)
			if nc < icost[ni]:
				icost[ni] = nc
				_heap_push(heap, (nc << 32) | ni)


static func _heap_push(h: PackedInt64Array, v: int) -> void:
	h.push_back(v)
	var i: int = h.size() - 1
	while i > 0:
		var p: int = (i - 1) >> 1
		if h[p] <= v:
			break
		h[i] = h[p]
		i = p
	h[i] = v


static func _heap_pop(h: PackedInt64Array) -> int:
	var top: int = h[0]
	var last: int = h[h.size() - 1]
	h.resize(h.size() - 1)
	var n: int = h.size()
	if n == 0:
		return top
	var i: int = 0
	while true:
		var l: int = i * 2 + 1
		if l >= n:
			break
		var r: int = l + 1
		var c: int = l if r >= n or h[l] <= h[r] else r
		if h[c] >= last:
			break
		h[i] = h[c]
		i = c
	h[i] = last
	return top


## Sum of out-weights of cell s (to lower-cost live neighbours); 0 if it sends nothing.
func _out_wsum(s: int) -> float:
	var cs_: int = icost[s]
	if cs_ >= INF_COST or anchored[s] or solid[s] == 0:
		return 0.0
	var w: float = 0.0
	for k: int in 6:
		var ni: int = _nbr[s * 6 + k]
		if ni < 0:
			continue
		var bond: int = _bnd[s * 6 + k]
		if (_open[bond] != 0) and icost[ni] < cs_:
			w += float(contact[bond]) / _ec[k]
	return w


## Shares cell ci's load among its lower-cost neighbours (by contact, preferring down),
## sets the ratio of every bond ci sends through, and zeroes bonds nothing flows
## through. track: remember bonds pushed over 1.
func _send_load(ci: int, track: bool) -> void:
	var c: int = icost[ci]
	var wsum: float = _out_wsum(ci)
	var l: float = load[ci]
	var lever: float = 1.0 + _lever_step * run[ci]
	for k: int in 6:
		var ni: int = _nbr[ci * 6 + k]
		if ni < 0:
			continue
		var bond: int = _bnd[ci * 6 + k]
		var alive: bool = (_open[bond] != 0) and solid[ci] > 0
		var nc: int = icost[ni]
		if alive and nc > c and nc < INF_COST:
			continue   # uphill: that neighbour sends through this bond, it sets it
		if not alive or nc >= c or wsum <= 0.0:
			ratio[bond] = 0.0
			continue
		var share: float = l * (float(contact[bond]) / _ec[k]) / wsum
		load[ni] += share
		var r: float
		if k == 2:
			r = share * _bend[2] / maxf(_cap_t[bond], 0.001)
			_tens[bond] = 1
		else:
			r = share * (_bend[k] if k == 3 else _bend[k] * lever) / maxf(_cap[bond], 0.001)
			_tens[bond] = 0
		ratio[bond] = r
		if track and r > 1.0:
			_over.push_back(bond)


# ------------------------------------------------------------------ local update

## Re-traces only what the cells changed since the last call can affect.
func update() -> void:
	_over.clear()
	last_recost = 0
	last_reload = 0
	if _dirty.is_empty():
		return
	var dirty: PackedInt32Array = _dirty
	_dirty = PackedInt32Array()
	for ci: int in dirty:
		_dirty_mark[ci] = 0
	_refresh_bonds(dirty)
	# 1. Costs. Invalidate, in increasing old cost, every cell that lost all of its
	# cheapest supports; its dependents above are then checked too.
	var cand := PackedInt64Array()
	_stamp_n += 1
	var st: int = _stamp_n
	for ci: int in dirty:
		if icost[ci] < INF_COST:
			_heap_push(cand, (icost[ci] << 32) | ci)
			_stamp[ci] = st
	var inv := PackedInt32Array()
	while not cand.is_empty():
		var x: int = _heap_pop(cand) & 0xFFFFFFFF
		var cx: int = icost[x]
		var ok: bool = false
		if solid[x] > 0:
			if anchored[x]:
				ok = cx == 0
			else:
				for k: int in 6:
					var m: int = _nbr[x * 6 + k]
					if m < 0 or _inv[m] != 0:
						continue
					var bond: int = _bnd[x * 6 + k]
					if (_open[bond] != 0) and icost[m] + _ecb(bond, k) == cx:
						ok = true
						break
		if ok:
			continue
		_inv[x] = 1
		inv.push_back(x)
		for k: int in 6:
			var n: int = _nbr[x * 6 + k]
			if n < 0 or _stamp[n] == st or icost[n] >= INF_COST:
				continue
			var bond: int = _bnd[x * 6 + k]
			# n leaned on x if its cost came through x (n's load flows in k ^ 1).
			if contact[bond] > 0 and icost[n] == cx + _ecb(bond, k ^ 1):
				_stamp[n] = st
				_heap_push(cand, (icost[n] << 32) | n)
	# Repair the invalidated cells from their still-valid neighbours.
	var seeds := PackedInt64Array()
	for x: int in inv:
		icost[x] = INF_COST
	for x: int in inv:
		if solid[x] == 0:
			continue
		if anchored[x]:
			icost[x] = 0
			seeds.push_back(x)
			continue
		var best: int = INF_COST
		for k: int in 6:
			var m: int = _nbr[x * 6 + k]
			if m < 0 or _inv[m] != 0 or icost[m] >= INF_COST:
				continue
			var bond: int = _bnd[x * 6 + k]
			if not (_open[bond] != 0):
				continue
			var c: int = icost[m] + _ecb(bond, k)
			if c < best:
				best = c
		if best < INF_COST:
			icost[x] = best
			seeds.push_back(x)
	_dijkstra(seeds, true)
	for x: int in inv:
		_inv[x] = 0
		if solid[x] > 0 and icost[x] >= INF_COST:
			disconnected.push_back(x)
	last_recost = inv.size()
	var run_changed: PackedInt32Array = _update_runs(dirty, inv)
	# 2. Loads. Cells whose out-shares can change: the changed and re-costed cells and
	# their neighbours (F). Their old receivers are F's neighbours. Everything below
	# those (the cone down to the world) gets a new load; nothing else does.
	_stamp_n += 1
	st = _stamp_n
	var uset := PackedInt32Array()
	for ci: int in dirty:
		if _stamp[ci] != st:
			_stamp[ci] = st
			uset.push_back(ci)
	for ci: int in inv:
		if _stamp[ci] != st:
			_stamp[ci] = st
			uset.push_back(ci)
	for ring: int in 2:
		var n0: int = uset.size()
		for j: int in n0:
			var ci: int = uset[j]
			for k: int in 6:
				var n: int = _nbr[ci * 6 + k]
				if n >= 0 and _stamp[n] != st:
					_stamp[n] = st
					uset.push_back(n)
	# Downhill closure.
	var j: int = 0
	while j < uset.size():
		var ci: int = uset[j]
		j += 1
		var c: int = icost[ci]
		if c >= INF_COST or solid[ci] == 0 or anchored[ci]:
			continue
		for k: int in 6:
			var n: int = _nbr[ci * 6 + k]
			if n < 0 or _stamp[n] == st:
				continue
			if icost[n] < c and (_open[_bnd[ci * 6 + k]] != 0):
				_stamp[n] = st
				uset.push_back(n)
	last_reload = uset.size()
	# Recompute their loads exactly: own weight, plus what unchanged senders outside the
	# set pass in, plus (highest cost first) what senders inside pass down.
	var keys := PackedInt64Array()
	keys.resize(uset.size())
	for q: int in uset.size():
		var ci: int = uset[q]
		load[ci] = mass[ci]
		keys[q] = (mini(icost[ci], INF_COST) << 32) | ci
	for ci: int in uset:
		var c: int = icost[ci]
		if c >= INF_COST or solid[ci] == 0:
			continue
		for k: int in 6:
			var s: int = _nbr[ci * 6 + k]
			if s < 0 or _stamp[s] == st:
				continue
			var cs_: int = icost[s]
			if cs_ <= c or cs_ >= INF_COST:
				continue
			var bond: int = _bnd[ci * 6 + k]
			if not (_open[bond] != 0):
				continue
			var wsum: float = _out_wsum(s)
			if wsum > 0.0:
				load[ci] += load[s] * (float(contact[bond]) / _ec[k ^ 1]) / wsum
	keys.sort()
	for oi: int in range(keys.size() - 1, -1, -1):
		_send_load(int(keys[oi] & 0xFFFFFFFF), true)
	# Cells outside the set whose lever arm changed: same load, new bending stress.
	for ci: int in run_changed:
		if _stamp[ci] != st:
			_restress(ci)


## Lever arm of a cell, independent of visit order: the shortest sideways run over all
## of its cheapest supports (0 if one of them is straight below... or above).
## Also sets wall_hung[x]: the run started where load went sideways into a wall (deep
## non-timber section) or into the fixed world, so the part hangs off a wall.
func _canonical_run(x: int) -> int:
	var cx: int = icost[x]
	if cx == 0 or cx >= INF_COST:
		wall_hung[x] = 1 if cx == 0 else 0
		return 0
	var best: int = 0x7FFFFFFF
	var hung: int = 0
	for k: int in 6:
		var m: int = _nbr[x * 6 + k]
		if m < 0:
			continue
		var bond: int = _bnd[x * 6 + k]
		if (_open[bond] != 0) and icost[m] + _ecb(bond, k) == cx:
			var r: int = run[m] + 1 if (k >> 1) != 1 else 0
			var h: int = 0
			if (k >> 1) != 1:
				h = wall_hung[m]
				if run[m] == 0 and _is_wall(m):
					h = 1
			if r < best or (r == best and h > hung):
				best = r
				hung = h
	wall_hung[x] = hung
	return best if best != 0x7FFFFFFF else 0


## Re-derives lever arms from the changed and re-costed cells up through everything
## that leans on them. Returns the cells whose lever arm changed.
func _update_runs(dirty: PackedInt32Array, inv: PackedInt32Array) -> PackedInt32Array:
	_stamp_n += 1
	var st: int = _stamp_n
	var heap := PackedInt64Array()
	for list: PackedInt32Array in [dirty, inv]:
		for ci: int in list:
			for k: int in 7:
				var n: int = ci if k == 6 else _nbr[ci * 6 + k]
				if n >= 0 and _stamp[n] != st and icost[n] < INF_COST:
					_stamp[n] = st
					_heap_push(heap, (icost[n] << 32) | n)
	var changed := PackedInt32Array()
	while not heap.is_empty():
		var x: int = _heap_pop(heap) & 0xFFFFFFFF
		var r: int = _canonical_run(x)
		if r == run[x]:
			continue
		run[x] = r
		changed.push_back(x)
		var cx: int = icost[x]
		for k: int in 6:
			var n: int = _nbr[x * 6 + k]
			if n < 0 or _stamp[n] == st or icost[n] >= INF_COST:
				continue
			if icost[n] == cx + _ecb(_bnd[x * 6 + k], k ^ 1) and (_open[_bnd[x * 6 + k]] != 0):
				_stamp[n] = st
				_heap_push(heap, (icost[n] << 32) | n)
	return changed


## Recomputes the stress on the links a cell sends through, its load unchanged.
func _restress(ci: int) -> void:
	var c: int = icost[ci]
	var wsum: float = _out_wsum(ci)
	if wsum <= 0.0:
		return
	var lever: float = 1.0 + _lever_step * run[ci]
	for k: int in 6:
		if k == 2 or k == 3:
			continue
		var ni: int = _nbr[ci * 6 + k]
		if ni < 0:
			continue
		var bond: int = _bnd[ci * 6 + k]
		if not (_open[bond] != 0) or icost[ni] >= c:
			continue
		var share: float = load[ci] * (float(contact[bond]) / _ec[k]) / wsum
		var r: float = share * _bend[k] * lever / maxf(_cap[bond], 0.001)
		ratio[bond] = r
		if r > 1.0:
			_over.push_back(bond)


## True when crossing from voxel v to its +/- neighbour along axis crosses a snapped
## bond (used by the voxel flood fill).
func crosses_broken(v: Vector3i, axis: int, plus: bool) -> bool:
	var w: Vector3i = v
	w[axis] += 1 if plus else -1
	var lo: int = mini(v[axis], w[axis])
	if (lo + 1) % cs != 0:
		return false   # same cell along this axis
	var cv := Vector3i(v.x / cs, v.y / cs, v.z / cs)
	if not plus:
		cv[axis] -= 1
	return broken[cell_index(cv) * 3 + axis] == 1
