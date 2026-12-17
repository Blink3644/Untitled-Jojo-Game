class_name VoxelStrain
extends RefCounted
## Layer 1, building integrity ("strain"), on a coarse grid of cells (4^3 voxels).
##
## Every cell's weight is traced down to the static world along the cheapest path:
## straight down is cheap, sideways is dear (bending), hanging from above is in between.
## A link (bond) between two cells can carry contact x strength, where contact is the
## number of solid voxel pairs touching across the cells' shared face. A link that
## carries more than that snaps. Snapping re-routes the load, which can snap more links,
## so a column chewed thin gives way and the beam above it then has to carry its bay
## sideways. Everything here is deterministic integer/float maths on the grid, so every
## peer gets the same result from the same carves.

const NO_BOND: int = -1

var grid: VoxelGrid
var tuning: VoxelDestructionTuning
var cs: int = 4
var cdim: Vector3i
var ccount: int = 0
## Per cell: weight, summed strength of its voxels, solid voxel count, anchored flag.
var mass := PackedFloat32Array()
var strength_sum := PackedFloat32Array()
var solid := PackedInt32Array()
var anchored := PackedByteArray()
## Per cell and +axis (index cell * 3 + axis): solid voxel pairs across the face to the
## next cell, and whether the bond has snapped (1) for good.
var contact := PackedInt32Array()
var broken := PackedByteArray()
## Last trace: cost to reach the world, and stress ratio per bond.
var cost := PackedFloat32Array()
var ratio := PackedFloat32Array()

var _density: Dictionary = {}
var _strength: Dictionary = {}


func _init(p_grid: VoxelGrid, p_tuning: VoxelDestructionTuning) -> void:
	grid = p_grid
	tuning = p_tuning
	cs = maxi(1, tuning.cell_voxels)
	cdim = Vector3i(ceili(grid.size.x / float(cs)), ceili(grid.size.y / float(cs)), ceili(grid.size.z / float(cs)))
	ccount = cdim.x * cdim.y * cdim.z
	mass.resize(ccount)
	strength_sum.resize(ccount)
	solid.resize(ccount)
	anchored.resize(ccount)
	contact.resize(ccount * 3)
	broken.resize(ccount * 3)
	cost.resize(ccount)
	ratio.resize(ccount * 3)
	for m: int in grid.materials.size():
		var key: StringName = grid.materials[m]
		_density[m + 1] = float(tuning.density.get(key, 1.0))
		_strength[m + 1] = float(tuning.bond_strength.get(key, 3.0))
	refresh(Vector3i.ZERO, grid.size - Vector3i.ONE)


func cell_index(c: Vector3i) -> int:
	return c.x + c.y * cdim.x + c.z * cdim.x * cdim.y


func cell_coords(i: int) -> Vector3i:
	return Vector3i(i % cdim.x, (i / cdim.x) % cdim.y, i / (cdim.x * cdim.y))


func cell_of_voxel(v: Vector3i) -> int:
	return cell_index(Vector3i(v.x / cs, v.y / cs, v.z / cs))


## World-space centre of a cell's shared face with its +axis neighbour.
func bond_point(bond: int) -> Vector3:
	var c: Vector3i = cell_coords(bond / 3)
	var axis: int = bond % 3
	var p := (Vector3(c) + Vector3(0.5, 0.5, 0.5)) * cs
	p[axis] += cs * 0.5
	return grid.origin + p * grid.voxel_size


## Recounts cells and contacts for voxels in [lo, hi] (after a carve or a removal).
func refresh(lo: Vector3i, hi: Vector3i) -> void:
	var clo := Vector3i(maxi(lo.x / cs - 1, 0), maxi(lo.y / cs - 1, 0), maxi(lo.z / cs - 1, 0))
	var chi := Vector3i(mini(hi.x / cs + 1, cdim.x - 1), mini(hi.y / cs + 1, cdim.y - 1), mini(hi.z / cs + 1, cdim.z - 1))
	for cz: int in range(clo.z, chi.z + 1):
		for cy: int in range(clo.y, chi.y + 1):
			for cx: int in range(clo.x, chi.x + 1):
				_count_cell(Vector3i(cx, cy, cz))


func _count_cell(c: Vector3i) -> void:
	var ci: int = cell_index(c)
	var m: float = 0.0
	var st: float = 0.0
	var n: int = 0
	var anc: int = 0
	var con := [0, 0, 0]
	var v0: Vector3i = c * cs
	var v1: Vector3i = (v0 + Vector3i.ONE * cs).min(grid.size)
	var sx: int = grid.size.x
	var sxy: int = sx * grid.size.y
	for z: int in range(v0.z, v1.z):
		for y: int in range(v0.y, v1.y):
			var row: int = y * sx + z * sxy
			for x: int in range(v0.x, v1.x):
				var i: int = row + x
				var b: int = grid.data[i]
				if b == 0:
					continue
				var mat: int = b & VoxelGrid.MAT_MASK
				n += 1
				m += float(_density.get(mat, 1.0))
				st += float(_strength.get(mat, 3.0))
				if grid.anchor[i]:
					anc = 1
				# Contacts across this cell's +x, +y, +z faces.
				if x == v1.x - 1 and x + 1 < sx and grid.data[i + 1] != 0:
					con[0] += 1
				if y == v1.y - 1 and y + 1 < grid.size.y and grid.data[i + sx] != 0:
					con[1] += 1
				if z == v1.z - 1 and z + 1 < grid.size.z and grid.data[i + sxy] != 0:
					con[2] += 1
	mass[ci] = m
	strength_sum[ci] = st
	solid[ci] = n
	anchored[ci] = anc
	for a: int in 3:
		contact[ci * 3 + a] = con[a]


## Bond strength: contact x the weaker side's average voxel strength.
func capacity(bond: int, other: int) -> float:
	var a: int = bond / 3
	var sa: float = strength_sum[a] / maxf(solid[a], 1)
	var sb: float = strength_sum[other] / maxf(solid[other], 1)
	return contact[bond] * minf(sa, sb)


## Runs the load trace and snaps overloaded bonds, round after round until nothing more
## snaps. Returns the bonds that snapped: [[bond, ratio, round], ...] in a fixed order.
func solve() -> Array:
	var snapped: Array = []
	for rnd: int in maxi(1, tuning.max_strain_rounds):
		_trace()
		var this_round: Array = []
		for b: int in ccount * 3:
			if ratio[b] > 1.0:
				this_round.append([b, ratio[b], rnd])
		if this_round.is_empty():
			break
		for e: Array in this_round:
			broken[e[0]] = 1
		snapped.append_array(this_round)
	return snapped


## Neighbour of cell ci through bond direction k (0..5: +x,-x,+y,-y,+z,-z), and the bond
## index joining them, or [-1, -1].
func _neighbour(ci: int, c: Vector3i, k: int) -> Vector2i:
	var axis: int = k >> 1
	var plus: bool = (k & 1) == 0
	var nc: Vector3i = c
	nc[axis] += 1 if plus else -1
	if nc[axis] < 0 or nc[axis] >= cdim[axis]:
		return Vector2i(-1, -1)
	var ni: int = cell_index(nc)
	var bond: int = ci * 3 + axis if plus else ni * 3 + axis
	return Vector2i(ni, bond)


func _bond_alive(bond: int) -> bool:
	return contact[bond] > 0 and broken[bond] == 0


## Cost of load moving from a cell to the neighbour in direction k: down 1, sideways
## sideways_factor, up (hanging) halfway between.
func _edge_cost(k: int) -> float:
	if k == 3:
		return 1.0
	if k == 2:
		return (1.0 + tuning.sideways_factor) * 0.5
	return tuning.sideways_factor


func _trace() -> void:
	ratio.fill(0.0)
	cost.fill(INF)
	# Dijkstra from the anchored cells, over live bonds, by the cost of load flowing
	# from a cell to the world. Reverse edges: reaching n from c means n's load goes to c.
	var heap: Array = []   # [cost, cell] min-heap
	for ci: int in ccount:
		if solid[ci] > 0 and anchored[ci]:
			cost[ci] = 0.0
			_heap_push(heap, [0.0, ci])
	while not heap.is_empty():
		var e: Array = _heap_pop(heap)
		var ci: int = e[1]
		if float(e[0]) > cost[ci]:
			continue
		var c: Vector3i = cell_coords(ci)
		for k: int in 6:
			var nb: Vector2i = _neighbour(ci, c, k)
			if nb.x < 0 or solid[nb.x] == 0 or not _bond_alive(nb.y):
				continue
			# Load flows from nb to ci, i.e. in the direction opposite to k.
			var nc: float = cost[ci] + _edge_cost(k ^ 1)
			if nc < cost[nb.x] - 1e-6:
				cost[nb.x] = nc
				_heap_push(heap, [nc, nb.x])
	# Pass loads downhill, highest cost first. Ties break by cell index (deterministic).
	var order: Array = []
	for ci: int in ccount:
		if solid[ci] > 0 and cost[ci] < INF:
			order.append(ci)
	order.sort_custom(func(a: int, b: int) -> bool: return cost[a] > cost[b] or (cost[a] == cost[b] and a < b))
	var load := PackedFloat32Array()
	load.resize(ccount)
	for ci: int in order:
		load[ci] += mass[ci]
		if anchored[ci]:
			continue
		var c: Vector3i = cell_coords(ci)
		var targets: Array = []
		var wsum: float = 0.0
		for k: int in 6:
			var nb: Vector2i = _neighbour(ci, c, k)
			if nb.x < 0 or solid[nb.x] == 0 or not _bond_alive(nb.y):
				continue
			if cost[nb.x] + _edge_cost(k) > cost[ci] + 1e-4:
				continue   # not on a cheapest path to the world
			var w: float = float(contact[nb.y]) / _edge_cost(k)
			targets.append([nb.x, nb.y, k, w])
			wsum += w
		if wsum <= 0.0:
			continue
		for t: Array in targets:
			var share: float = load[ci] * float(t[3]) / wsum
			load[t[0]] += share
			var bend: float = 1.0 if (int(t[2]) >> 1) == 1 else tuning.sideways_factor
			var cap: float = capacity(t[1], t[0])
			ratio[t[1]] = maxf(ratio[t[1]], share * bend / maxf(cap, 0.001))


func _heap_push(h: Array, e: Array) -> void:
	h.append(e)
	var i: int = h.size() - 1
	while i > 0:
		var p: int = (i - 1) >> 1
		if _less(h[p], h[i]):
			break
		var t: Array = h[p]
		h[p] = h[i]
		h[i] = t
		i = p


func _heap_pop(h: Array) -> Array:
	var top: Array = h[0]
	var last: Array = h.pop_back()
	if not h.is_empty():
		h[0] = last
		var i: int = 0
		while true:
			var l: int = i * 2 + 1
			var r: int = l + 1
			var m: int = i
			if l < h.size() and _less(h[l], h[m]):
				m = l
			if r < h.size() and _less(h[r], h[m]):
				m = r
			if m == i:
				break
			var t: Array = h[m]
			h[m] = h[i]
			h[i] = t
			i = m
	return top


static func _less(a: Array, b: Array) -> bool:
	return float(a[0]) < float(b[0]) or (float(a[0]) == float(b[0]) and int(a[1]) < int(b[1]))


## True when crossing from voxel index i to its +/- neighbour along axis crosses a
## snapped bond (used by the voxel flood fill).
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
