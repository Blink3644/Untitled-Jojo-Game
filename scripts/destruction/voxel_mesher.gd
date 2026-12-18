class_name VoxelGreedyMesher
extends RefCounted
## Greedy mesher for VoxelGrid regions (adapted from the M1b tech test mesher).
##
## Merges same-byte faces into big quads and returns one surface per material, so the
## map's own voxel shaders draw them and a broken column looks like the static stone
## around it. Cracked voxels carry a darker vertex colour (the shader multiplies it in
## when the instance asks). Pure data in and out: safe on a worker thread.

const AXIS_NORMALS: Array[Vector3] = [Vector3.RIGHT, Vector3.UP, Vector3.BACK]
const CRACK_TINT := Color(0.55, 0.5, 0.47)


## Copies region [lo, lo + n) of the grid plus a one-voxel border (air outside the grid).
static func padded(grid: VoxelGrid, lo: Vector3i, n: Vector3i) -> PackedByteArray:
	var p := n + Vector3i(2, 2, 2)
	var out := PackedByteArray()
	out.resize(p.x * p.y * p.z)
	var o: Vector3i = lo - Vector3i.ONE
	var sxy: int = grid.size.x * grid.size.y
	for z: int in p.z:
		var wz: int = o.z + z
		if wz < 0 or wz >= grid.size.z:
			continue
		for y: int in p.y:
			var wy: int = o.y + y
			if wy < 0 or wy >= grid.size.y:
				continue
			var dst: int = y * p.x + z * p.x * p.y
			var src: int = wy * grid.size.x + wz * sxy + o.x
			for x: int in range(maxi(0, -o.x), mini(p.x, grid.size.x - o.x)):
				out[dst + x] = grid.data[src + x]
	return out


## The same padded region with every solid voxel as one byte. Meshing it gives the exact
## same solid surface as the drawn mesh, but faces of different stone, crack tint or fresh
## break merge into bigger quads: far fewer triangles for collision.
static func solid_only(pad: PackedByteArray) -> PackedByteArray:
	var out := PackedByteArray()
	out.resize(pad.size())
	for i: int in pad.size():
		if pad[i] != 0:
			out[i] = 1
	return out


## Meshes a padded region. offset = local position of the region's low corner.
## Returns {material_index (1..15): [verts, normals, colors, indices]}.
static func mesh(pad: PackedByteArray, n: Vector3i, voxel_size: float, offset: Vector3) -> Dictionary:
	var dims: Array[int] = [n.x, n.y, n.z]
	var px: int = n.x + 2
	var pxy: int = px * (n.y + 2)
	var strides: Array[int] = [1, px, pxy]
	# One flat list of quads (4 corners each) tagged with their byte; split per material
	# at the end. (Growing packed arrays held inside a Dictionary would copy every push.)
	var qv := PackedVector3Array()
	var qn := PackedVector3Array()
	var qb := PackedInt32Array()
	var mask := PackedInt32Array()
	for d: int in 3:
		var u: int = (d + 1) % 3
		var v: int = (d + 2) % 3
		var nd: int = dims[d]
		var nu: int = dims[u]
		var nv: int = dims[v]
		var sd: int = strides[d]
		var su: int = strides[u]
		var sv: int = strides[v]
		mask.resize(nu * nv)
		for slice: int in range(-1, nd):
			var k: int = 0
			var base_d: int = (slice + 1) * sd
			var any: bool = false
			for j: int in nv:
				var base_v: int = base_d + (j + 1) * sv + su
				for i: int in nu:
					var idx: int = base_v + i * su
					var a: int = pad[idx]
					var b: int = pad[idx + sd]
					var m: int = 0
					if a != 0:
						if b == 0 and slice >= 0:
							m = a
					elif b != 0 and slice < nd - 1:
						m = -b
					mask[k] = m
					if m != 0:
						any = true
					k += 1
			if not any:
				continue
			k = 0
			for j: int in nv:
				var i: int = 0
				while i < nu:
					var c: int = mask[k]
					if c == 0:
						i += 1
						k += 1
						continue
					var w: int = 1
					while i + w < nu and mask[k + w] == c:
						w += 1
					var h: int = 1
					var blocked: bool = false
					while j + h < nv:
						var row: int = k + h * nu
						for q: int in w:
							if mask[row + q] != c:
								blocked = true
								break
						if blocked:
							break
						h += 1
					for l: int in h:
						var row2: int = k + l * nu
						for q: int in w:
							mask[row2 + q] = 0
					var p := [0.0, 0.0, 0.0]
					p[d] = float(slice + 1)
					p[u] = float(i)
					p[v] = float(j)
					var du := [0.0, 0.0, 0.0]
					du[u] = float(w)
					var dv := [0.0, 0.0, 0.0]
					dv[v] = float(h)
					var c0 := Vector3(p[0], p[1], p[2]) * voxel_size + offset
					var vu := Vector3(du[0], du[1], du[2]) * voxel_size
					var vv := Vector3(dv[0], dv[1], dv[2]) * voxel_size
					qv.push_back(c0)
					qv.push_back(c0 + vu)
					qv.push_back(c0 + vu + vv)
					qv.push_back(c0 + vv)
					qn.push_back(AXIS_NORMALS[d] if c > 0 else -AXIS_NORMALS[d])
					qb.push_back(c)
					i += w
					k += w
	return _split(qv, qn, qb)


static func _split(qv: PackedVector3Array, qn: PackedVector3Array, qb: PackedInt32Array) -> Dictionary:
	var counts: Dictionary = {}
	for c: int in qb:
		var mat: int = absi(c) & VoxelGrid.MAT_MASK
		counts[mat] = int(counts.get(mat, 0)) + 1
	var out: Dictionary = {}
	for mat: int in counts:
		var n: int = counts[mat]
		var verts := PackedVector3Array()
		var normals := PackedVector3Array()
		var colors := PackedColorArray()
		var indices := PackedInt32Array()
		verts.resize(n * 4)
		normals.resize(n * 4)
		colors.resize(n * 4)
		indices.resize(n * 6)
		var q: int = 0
		for k: int in qb.size():
			var c: int = qb[k]
			var byte: int = absi(c)
			if (byte & VoxelGrid.MAT_MASK) != mat:
				continue
			# Alpha 0 flags a fresh break face (the shader lightens it).
			var col: Color = Color(1, 1, 1, 0) if byte & VoxelGrid.FRESH else (CRACK_TINT if byte & VoxelGrid.CRACKED else Color.WHITE)
			var f: int = q * 4
			for j: int in 4:
				verts[f + j] = qv[k * 4 + j]
				normals[f + j] = qn[k]
				colors[f + j] = col
			var ii: int = q * 6
			# Godot treats clockwise triangles as front faces.
			if c > 0:
				indices[ii] = f; indices[ii + 1] = f + 2; indices[ii + 2] = f + 1
				indices[ii + 3] = f; indices[ii + 4] = f + 3; indices[ii + 5] = f + 2
			else:
				indices[ii] = f; indices[ii + 1] = f + 1; indices[ii + 2] = f + 2
				indices[ii + 3] = f; indices[ii + 4] = f + 2; indices[ii + 5] = f + 3
			q += 1
		out[mat] = [verts, normals, colors, indices]
	return out


## Builds an ArrayMesh with one surface per material from mesh() output.
static func to_array_mesh(surfaces: Dictionary, grid: VoxelGrid, materials: Dictionary) -> ArrayMesh:
	var am := ArrayMesh.new()
	var keys: Array = surfaces.keys()
	keys.sort()
	for mat: int in keys:
		var s: Array = surfaces[mat]
		var arr: Array = []
		arr.resize(Mesh.ARRAY_MAX)
		arr[Mesh.ARRAY_VERTEX] = s[0]
		arr[Mesh.ARRAY_NORMAL] = s[1]
		arr[Mesh.ARRAY_COLOR] = s[2]
		arr[Mesh.ARRAY_INDEX] = s[3]
		am.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arr)
		var key: StringName = grid.materials[mat - 1]
		am.surface_set_material(am.get_surface_count() - 1, materials.get(key))
	return am


## Triangle soup of all surfaces, for a ConcavePolygonShape3D.
static func to_faces(surfaces: Dictionary) -> PackedVector3Array:
	var faces := PackedVector3Array()
	for mat: int in surfaces:
		var s: Array = surfaces[mat]
		var verts: PackedVector3Array = s[0]
		var indices: PackedInt32Array = s[3]
		for i: int in indices:
			faces.push_back(verts[i])
	return faces
