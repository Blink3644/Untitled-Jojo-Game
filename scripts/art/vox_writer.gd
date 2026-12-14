class_name VoxWriter
extends RefCounted
## Writes a MagicaVoxel .vox (version 150) from the model dictionary VoxLoader.read_vox
## returns: {"size": Vector3i, "voxels": PackedByteArray of (x, y, z, colour index),
## "palette": PackedColorArray of 256 colours, entry i is colour index i + 1}.

const MAX_SIDE: int = 256


## Returns OK or an error code. The folder is created if it is missing.
static func write_vox(path: String, model: Dictionary) -> Error:
	var size: Vector3i = model["size"]
	if size.x < 1 or size.y < 1 or size.z < 1 or size.x > MAX_SIDE or size.y > MAX_SIDE or size.z > MAX_SIDE:
		push_error("VoxWriter: size %s is outside 1..%d" % [size, MAX_SIDE])
		return ERR_PARAMETER_RANGE_ERROR
	var voxels: PackedByteArray = model["voxels"]
	var palette: PackedColorArray = model["palette"]

	var size_chunk := PackedByteArray()
	size_chunk.resize(12)
	size_chunk.encode_u32(0, size.x)
	size_chunk.encode_u32(4, size.y)
	size_chunk.encode_u32(8, size.z)

	var xyzi := PackedByteArray()
	xyzi.resize(4)
	xyzi.encode_u32(0, voxels.size() / 4)
	xyzi.append_array(voxels)

	var rgba := PackedByteArray()
	rgba.resize(1024)
	for i: int in 256:
		var c: Color = palette[i] if i < palette.size() else Color.BLACK
		rgba[i * 4] = c.r8
		rgba[i * 4 + 1] = c.g8
		rgba[i * 4 + 2] = c.b8
		rgba[i * 4 + 3] = 255

	var children := PackedByteArray()
	children.append_array(_chunk("SIZE", size_chunk))
	children.append_array(_chunk("XYZI", xyzi))
	children.append_array(_chunk("RGBA", rgba))

	var dir: String = path.get_base_dir()
	if dir != "" and not DirAccess.dir_exists_absolute(dir):
		var err: Error = DirAccess.make_dir_recursive_absolute(dir)
		if err != OK:
			return err
	var f: FileAccess = FileAccess.open(path, FileAccess.WRITE)
	if f == null:
		return FileAccess.get_open_error()
	f.store_buffer("VOX ".to_ascii_buffer())
	f.store_32(150)
	f.store_buffer("MAIN".to_ascii_buffer())
	f.store_32(0)
	f.store_32(children.size())
	f.store_buffer(children)
	f.close()
	return OK


static func _chunk(id: String, content: PackedByteArray) -> PackedByteArray:
	var out: PackedByteArray = id.to_ascii_buffer()
	var header := PackedByteArray()
	header.resize(8)
	header.encode_u32(0, content.size())
	header.encode_u32(4, 0)
	out.append_array(header)
	out.append_array(content)
	return out
