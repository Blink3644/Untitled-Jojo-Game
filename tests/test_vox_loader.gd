extends SceneTree
## Headless check of the .vox loader:
##   godot --headless --script res://tests/test_vox_loader.gd

var failures: int = 0


func check(cond: bool, what: String) -> void:
	if cond:
		print("PASS ", what)
	else:
		failures += 1
		print("FAIL ", what)


func _init() -> void:
	# There are no built-in characters; these checks run on pack models and skip without a pack.
	var ids := PackedStringArray()
	for want: String in ["josuke", "dio"]:
		if CharacterModel.list_models().has(want):
			ids.append(want)
	if ids.is_empty():
		print("SKIP no character-pack models here, loader checks need josuke/dio")
		print("vox loader tests: 0 failure(s)")
		quit(0)
		return
	var first: String = ids[0]
	for id: String in ids:
		var path: String = CharacterModel.resolve_path(id)
		check(path != "", "%s.vox is found" % id)
		var model: Dictionary = VoxLoader.read_vox(path)
		check(not model.is_empty(), "%s parses" % id)
		var mesh: ArrayMesh = VoxLoader.build_mesh(model, CharacterModel.model_voxel_size(path, 0.03))
		check(mesh != null and mesh.get_surface_count() == 1, "%s builds a mesh" % id)
		var aabb: AABB = mesh.get_aabb()
		check(aabb.position.y > -0.01 and aabb.position.y < 0.05, "%s stands on the floor (min y %.3f)" % [id, aabb.position.y])
		check(aabb.size.y > 1.6 and aabb.size.y < 2.8, "%s is person-sized (%.2f m tall)" % [id, aabb.size.y])
		print("  %s: %d voxels, %.2f x %.2f x %.2f m" % [id, (model["voxels"] as PackedByteArray).size() / 4, aabb.size.x, aabb.size.y, aabb.size.z])

	# Winding: every triangle's geometric normal must agree with Godot's own BoxMesh convention.
	var box_arrays: Array = BoxMesh.new().get_mesh_arrays()
	var godot_sign: float = _winding_sign(box_arrays)
	var ours: Array = VoxLoader.load_mesh(CharacterModel.resolve_path(first), 0.03).surface_get_arrays(0)
	check(godot_sign != 0.0 and is_equal_approx(_winding_sign(ours), godot_sign), "triangle winding matches Godot's BoxMesh")

	check(CharacterModel.resolve_path("no_such_model") == "", "missing model resolves to empty")
	check(VoxLoader.load_mesh("res://project.godot", 0.03) == null, "a non-vox file is rejected")
	check(CharacterModel.list_models().has(first), "list_models finds the pack models")
	DirAccess.make_dir_recursive_absolute(CharacterModel.USER_DIR)
	var head_file: String = CharacterModel.USER_DIR + "zz_test_head.vox"
	DirAccess.copy_absolute(CharacterModel.resolve_path(first), head_file)
	check(not CharacterModel.list_models().has("zz_test_head"), "list_models skips fine head files")
	DirAccess.remove_absolute(head_file)

	print("vox loader tests: %d failure(s)" % failures)
	quit(1 if failures > 0 else 0)


## +1 if every triangle's (b-a)x(c-a) points along its normal, -1 if all against, 0 if mixed.
func _winding_sign(arrays: Array) -> float:
	var v: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
	var n: PackedVector3Array = arrays[Mesh.ARRAY_NORMAL]
	var idx: PackedInt32Array = arrays[Mesh.ARRAY_INDEX]
	var pos: int = 0
	var neg: int = 0
	for t: int in idx.size() / 3:
		var a: int = idx[t * 3]
		var cross: Vector3 = (v[idx[t * 3 + 1]] - v[a]).cross(v[idx[t * 3 + 2]] - v[a])
		if cross.dot(n[a]) > 0.0:
			pos += 1
		else:
			neg += 1
	if neg == 0:
		return 1.0
	if pos == 0:
		return -1.0
	return 0.0
