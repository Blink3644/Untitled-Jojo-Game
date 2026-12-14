extends SceneTree
## Compares the GDScript greedy mesher against Voxel Tools' C++ VoxelMesherCubes on the same
## chunks. Needs a Godot build that includes Voxel Tools (module or GDExtension); with a stock
## build it only runs the GDScript side.
##
## Run: godot --headless --path . -s tests/mesher_compare.gd -- [--voxel-size=0.05] [--chunk-size=16]

const CHANNEL_COLOR: int = 2      # VoxelBuffer.CHANNEL_COLOR
const COLOR_MESHER_PALETTE: int = 1


func _initialize() -> void:
	var args := {}
	for a: String in OS.get_cmdline_user_args():
		var kv: PackedStringArray = a.trim_prefix("--").split("=", true, 1)
		args[kv[0]] = kv[1] if kv.size() > 1 else ""
	var s: VoxelTestSettings = (load("res://data/voxel_test_settings.tres") as VoxelTestSettings).duplicate()
	s.voxel_size = String(args.get("voxel-size", "0.1")).to_float()
	s.chunk_size = String(args.get("chunk-size", "16")).to_int()
	s.remesh_on_threads = false
	var w := VoxelWorld.new()
	root.add_child(w)
	w.setup(s)
	var have_vt: bool = ClassDB.class_exists(&"VoxelMesherCubes")
	var cs: int = s.chunk_size
	var p: int = cs + 2

	var vt_mesher: Object = null
	if have_vt:
		vt_mesher = ClassDB.instantiate(&"VoxelMesherCubes")
		var pal: Object = ClassDB.instantiate(&"VoxelColorPalette")
		var cols := PackedColorArray(w.palette)
		cols[0] = Color(0, 0, 0, 0)
		pal.set(&"colors", cols)
		vt_mesher.set(&"palette", pal)
		vt_mesher.set(&"color_mode", COLOR_MESHER_PALETTE)
		vt_mesher.set(&"greedy_meshing_enabled", true)

	var gd_us: int = 0
	var vt_us: int = 0
	var convert_us: int = 0
	var gd_tris: int = 0
	var vt_tris: int = 0
	var n_chunks: int = 0
	var gd_coll_us: int = 0
	var vt_coll_us: int = 0
	var paddeds: Array[PackedByteArray] = []
	for cz: int in w.chunk_counts.z:
		for cy: int in w.chunk_counts.y:
			for cx: int in w.chunk_counts.x:
				paddeds.push_back(w._extract_padded(Vector3i(cx, cy, cz)))
	for padded: PackedByteArray in paddeds:
		n_chunks += 1
		var t0: int = Time.get_ticks_usec()
		var arrays: Array = GreedyMesher.mesh_padded(padded, Vector3i(cs, cs, cs), w.palette, s.voxel_size)
		gd_us += Time.get_ticks_usec() - t0
		if not arrays.is_empty():
			gd_tris += (arrays[3] as PackedInt32Array).size() / 3
			var mesh: ArrayMesh = GreedyMesher.arrays_to_mesh(arrays, w.material)
			var tc: int = Time.get_ticks_usec()
			mesh.create_trimesh_shape()
			gd_coll_us += Time.get_ticks_usec() - tc
		if have_vt:
			var t1: int = Time.get_ticks_usec()
			# Voxel Tools stores voxels Y-fastest (index = y + x*sy + z*sx*sy).
			var zxy := PackedByteArray()
			zxy.resize(padded.size())
			var k: int = 0
			for z: int in p:
				for x: int in p:
					var base: int = x + z * p * p
					for y: int in p:
						zxy[k] = padded[base + y * p]
						k += 1
			var buf: Object = ClassDB.instantiate(&"VoxelBuffer")
			buf.call(&"create", p, p, p)
			buf.call(&"set_channel_from_byte_array", CHANNEL_COLOR, zxy)
			var t2: int = Time.get_ticks_usec()
			convert_us += t2 - t1
			var vmesh: Mesh = vt_mesher.call(&"build_mesh", buf, [w.material], {})
			vt_us += Time.get_ticks_usec() - t2
			if vmesh != null and vmesh.get_surface_count() > 0:
				for si: int in vmesh.get_surface_count():
					var idx: PackedInt32Array = vmesh.surface_get_arrays(si)[Mesh.ARRAY_INDEX]
					vt_tris += idx.size() / 3
				var tc2: int = Time.get_ticks_usec()
				vmesh.create_trimesh_shape()
				vt_coll_us += Time.get_ticks_usec() - tc2
	var result := {
		"godot": Engine.get_version_info().string,
		"voxel_size": s.voxel_size,
		"chunk_size": cs,
		"chunks": n_chunks,
		"room_voxels": w.size,
		"gdscript": {"mesh_ms": gd_us / 1000.0, "per_chunk_ms": gd_us / 1000.0 / n_chunks, "triangles": gd_tris, "collision_ms": gd_coll_us / 1000.0},
	}
	if have_vt:
		result["voxel_tools"] = {"mesh_ms": vt_us / 1000.0, "per_chunk_ms": vt_us / 1000.0 / n_chunks, "triangles": vt_tris, "convert_ms": convert_us / 1000.0, "collision_ms": vt_coll_us / 1000.0}
		result["speedup"] = snappedf(float(gd_us) / maxf(vt_us, 1.0), 0.1)
	print("COMPARE ", JSON.stringify(result))
	quit()
