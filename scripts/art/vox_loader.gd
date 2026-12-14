class_name VoxLoader
extends RefCounted
## Loads a MagicaVoxel .vox file at runtime and builds a vertex-coloured ArrayMesh.
##
## No import step and no add-on: drop a .vox file in place and it loads.
## Only the first model in the file is used. MagicaVoxel is Z-up; Godot is Y-up,
## so (x, y, z) in MagicaVoxel becomes (-y, z, -x) here. A model that faces +X in
## MagicaVoxel therefore faces -Z (Godot's forward) in game.
## The mesh origin is the centre of the model's footprint at floor level.

const FORMAT_VERSION: int = 150

## Face directions in MagicaVoxel space, with the 4 corners of each face
## (offsets from the voxel's min corner), counter-clockwise seen from outside.
const FACES: Array = [
	[Vector3i(1, 0, 0), [Vector3(1, 0, 0), Vector3(1, 1, 0), Vector3(1, 1, 1), Vector3(1, 0, 1)]],
	[Vector3i(-1, 0, 0), [Vector3(0, 0, 0), Vector3(0, 0, 1), Vector3(0, 1, 1), Vector3(0, 1, 0)]],
	[Vector3i(0, 1, 0), [Vector3(0, 1, 0), Vector3(0, 1, 1), Vector3(1, 1, 1), Vector3(1, 1, 0)]],
	[Vector3i(0, -1, 0), [Vector3(0, 0, 0), Vector3(1, 0, 0), Vector3(1, 0, 1), Vector3(0, 0, 1)]],
	[Vector3i(0, 0, 1), [Vector3(0, 0, 1), Vector3(1, 0, 1), Vector3(1, 1, 1), Vector3(0, 1, 1)]],
	[Vector3i(0, 0, -1), [Vector3(0, 0, 0), Vector3(0, 1, 0), Vector3(1, 1, 0), Vector3(1, 0, 0)]],
]


## Parsed model: {"size": Vector3i, "voxels": PackedByteArray (x, y, z, colour index per voxel),
## "palette": PackedColorArray (256 entries, entry i is colour index i + 1)}. Empty on failure.
static func read_vox(path: String) -> Dictionary:
	var f: FileAccess = FileAccess.open(path, FileAccess.READ)
	if f == null:
		push_warning("VoxLoader: cannot open %s" % path)
		return {}
	if f.get_buffer(4).get_string_from_ascii() != "VOX ":
		push_warning("VoxLoader: %s is not a .vox file" % path)
		return {}
	f.get_32()  # version; 150 and 200 share the chunks we read
	if f.get_buffer(4).get_string_from_ascii() != "MAIN":
		push_warning("VoxLoader: %s has no MAIN chunk" % path)
		return {}
	var main_content: int = f.get_32()
	var main_children: int = f.get_32()
	f.seek(f.get_position() + main_content)
	var end: int = f.get_position() + main_children
	var size := Vector3i.ZERO
	var voxels := PackedByteArray()
	var palette := PackedColorArray()
	var got_model: bool = false
	while f.get_position() + 12 <= end:
		var id: String = f.get_buffer(4).get_string_from_ascii()
		var n: int = f.get_32()
		var m: int = f.get_32()
		var next: int = f.get_position() + n + m
		if id == "SIZE" and not got_model:
			size = Vector3i(f.get_32(), f.get_32(), f.get_32())
		elif id == "XYZI" and not got_model:
			var count: int = f.get_32()
			voxels = f.get_buffer(count * 4)
			got_model = true
		elif id == "RGBA":
			var raw: PackedByteArray = f.get_buffer(1024)
			palette.resize(256)
			for i: int in 256:
				palette[i] = Color8(raw[i * 4], raw[i * 4 + 1], raw[i * 4 + 2], raw[i * 4 + 3])
		f.seek(next)
	if not got_model:
		push_warning("VoxLoader: %s holds no voxels" % path)
		return {}
	if palette.is_empty():
		palette.resize(256)
		palette.fill(Color(0.7, 0.7, 0.7))
	return {"size": size, "voxels": voxels, "palette": palette}


## Builds a mesh with only the faces that touch empty space. voxel_size is metres per voxel.
static func build_mesh(model: Dictionary, voxel_size: float) -> ArrayMesh:
	var size: Vector3i = model["size"]
	var voxels: PackedByteArray = model["voxels"]
	var palette: PackedColorArray = model["palette"]
	var grid := PackedByteArray()
	grid.resize(size.x * size.y * size.z)
	var count: int = voxels.size() / 4
	for i: int in count:
		grid[_index(size, voxels[i * 4], voxels[i * 4 + 1], voxels[i * 4 + 2])] = voxels[i * 4 + 3]

	var verts := PackedVector3Array()
	var normals := PackedVector3Array()
	var colors := PackedColorArray()
	var indices := PackedInt32Array()
	var centre := Vector3(size.x * 0.5, size.y * 0.5, 0.0)
	for i: int in count:
		var p := Vector3i(voxels[i * 4], voxels[i * 4 + 1], voxels[i * 4 + 2])
		var col: Color = palette[voxels[i * 4 + 3] - 1]
		for face: Array in FACES:
			var d: Vector3i = face[0]
			var q: Vector3i = p + d
			if _inside(size, q) and grid[_index(size, q.x, q.y, q.z)] != 0:
				continue
			var base: int = verts.size()
			var corners: Array = face[1]
			for c: Vector3 in corners:
				verts.append(_to_godot(Vector3(p) + c - centre) * voxel_size)
				normals.append(_to_godot(Vector3(d)))
				colors.append(col)
			# Godot treats clockwise triangles as front faces, so reverse the CCW quad.
			indices.append_array([base, base + 2, base + 1, base, base + 3, base + 2])

	var arrays: Array = []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = verts
	arrays[Mesh.ARRAY_NORMAL] = normals
	arrays[Mesh.ARRAY_COLOR] = colors
	arrays[Mesh.ARRAY_INDEX] = indices
	var mesh := ArrayMesh.new()
	if verts.is_empty():
		return mesh
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
	var mat := StandardMaterial3D.new()
	mat.vertex_color_use_as_albedo = true
	mat.vertex_color_is_srgb = true
	mesh.surface_set_material(0, mat)
	return mesh


static func load_mesh(path: String, voxel_size: float) -> ArrayMesh:
	var model: Dictionary = read_vox(path)
	if model.is_empty():
		return null
	return build_mesh(model, voxel_size)


static func _to_godot(v: Vector3) -> Vector3:
	return Vector3(-v.y, v.z, -v.x)


static func _inside(size: Vector3i, q: Vector3i) -> bool:
	return q.x >= 0 and q.y >= 0 and q.z >= 0 and q.x < size.x and q.y < size.y and q.z < size.z


static func _index(size: Vector3i, x: int, y: int, z: int) -> int:
	return x + size.x * (y + size.y * z)
