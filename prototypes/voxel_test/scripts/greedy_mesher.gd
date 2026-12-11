class_name GreedyMesher
extends RefCounted
## Greedy mesher for a dense voxel grid, written in plain GDScript.
##
## Input is a *padded* grid: dims are (sx+2, sy+2, sz+2) and the one-voxel border holds the
## neighbours, so faces on a chunk edge are culled correctly. Voxel id 0 is air; any other id
## indexes the palette. Faces are merged into the largest rectangles of one id (greedy meshing).
## Pure data in, pure data out, so it is safe to run on a WorkerThreadPool thread.

const AXIS_NORMALS: Array[Vector3] = [Vector3.RIGHT, Vector3.UP, Vector3.BACK]


## Returns [verts, normals, colors, indices] ready for Mesh.ARRAY_* slots, or [] if empty.
static func mesh_padded(padded: PackedByteArray, size: Vector3i, palette: PackedColorArray, voxel_size: float, origin: Vector3 = Vector3.ZERO) -> Array:
	var dims: Array[int] = [size.x, size.y, size.z]
	var px: int = size.x + 2
	var pxy: int = px * (size.y + 2)
	var strides: Array[int] = [1, px, pxy]

	var verts := PackedVector3Array()
	var normals := PackedVector3Array()
	var colors := PackedColorArray()
	var indices := PackedInt32Array()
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
		var n_pos: Vector3 = AXIS_NORMALS[d]
		var n_neg: Vector3 = -n_pos
		# Faces lie on the plane between layer `slice` and `slice + 1`.
		for slice: int in range(-1, nd):
			var n: int = 0
			var base_d: int = (slice + 1) * sd
			var any: bool = false
			for j: int in nv:
				var base_v: int = base_d + (j + 1) * sv + su
				for i: int in nu:
					var idx: int = base_v + i * su
					var a: int = padded[idx]
					var b: int = padded[idx + sd]
					var m: int = 0
					if a != 0:
						if b == 0 and slice >= 0:
							m = a
					elif b != 0 and slice < nd - 1:
						m = -b
					mask[n] = m
					if m != 0:
						any = true
					n += 1
			if not any:
				continue
			# Greedy merge of the mask into rectangles.
			n = 0
			for j: int in nv:
				var i: int = 0
				while i < nu:
					var c: int = mask[n]
					if c == 0:
						i += 1
						n += 1
						continue
					var w: int = 1
					while i + w < nu and mask[n + w] == c:
						w += 1
					var h: int = 1
					var blocked: bool = false
					while j + h < nv:
						var row: int = n + h * nu
						for k: int in w:
							if mask[row + k] != c:
								blocked = true
								break
						if blocked:
							break
						h += 1
					for l: int in h:
						var row2: int = n + l * nu
						for k: int in w:
							mask[row2 + k] = 0
					# Emit the quad.
					var p := [0.0, 0.0, 0.0]
					p[d] = float(slice + 1)
					p[u] = float(i)
					p[v] = float(j)
					var du := [0.0, 0.0, 0.0]
					du[u] = float(w)
					var dv := [0.0, 0.0, 0.0]
					dv[v] = float(h)
					var c0 := Vector3(p[0], p[1], p[2]) * voxel_size + origin
					var vu := Vector3(du[0], du[1], du[2]) * voxel_size
					var vv := Vector3(dv[0], dv[1], dv[2]) * voxel_size
					var first: int = verts.size()
					verts.push_back(c0)
					verts.push_back(c0 + vu)
					verts.push_back(c0 + vu + vv)
					verts.push_back(c0 + vv)
					var col: Color = palette[absi(c)]
					var nrm: Vector3 = n_pos if c > 0 else n_neg
					for _k: int in 4:
						normals.push_back(nrm)
						colors.push_back(col)
					# Godot treats clockwise triangles as front faces.
					if c > 0:
						indices.append_array([first, first + 2, first + 1, first, first + 3, first + 2])
					else:
						indices.append_array([first, first + 1, first + 2, first, first + 2, first + 3])
					i += w
					n += w
	if indices.is_empty():
		return []
	return [verts, normals, colors, indices]


## Pads an unpadded grid with air, for meshing standalone models such as body parts.
static func pad_grid(grid: PackedByteArray, size: Vector3i) -> PackedByteArray:
	var px: int = size.x + 2
	var py: int = size.y + 2
	var out := PackedByteArray()
	out.resize(px * py * (size.z + 2))
	for z: int in size.z:
		for y: int in size.y:
			var src: int = y * size.x + z * size.x * size.y
			var dst: int = 1 + (y + 1) * px + (z + 1) * px * py
			for x: int in size.x:
				out[dst + x] = grid[src + x]
	return out


static func arrays_to_mesh(arrays: Array, material: Material) -> ArrayMesh:
	var mesh := ArrayMesh.new()
	if arrays.is_empty():
		return mesh
	var surface: Array = []
	surface.resize(Mesh.ARRAY_MAX)
	surface[Mesh.ARRAY_VERTEX] = arrays[0]
	surface[Mesh.ARRAY_NORMAL] = arrays[1]
	surface[Mesh.ARRAY_COLOR] = arrays[2]
	surface[Mesh.ARRAY_INDEX] = arrays[3]
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, surface)
	mesh.surface_set_material(0, material)
	return mesh


## Triangle soup for ConcavePolygonShape3D.
static func arrays_to_faces(arrays: Array) -> PackedVector3Array:
	var faces := PackedVector3Array()
	if arrays.is_empty():
		return faces
	var verts: PackedVector3Array = arrays[0]
	var indices: PackedInt32Array = arrays[3]
	faces.resize(indices.size())
	for k: int in indices.size():
		faces[k] = verts[indices[k]]
	return faces


static func make_material() -> StandardMaterial3D:
	var mat := StandardMaterial3D.new()
	mat.vertex_color_use_as_albedo = true
	mat.roughness = 0.9
	return mat
