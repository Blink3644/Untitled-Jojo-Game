extends SceneTree
## Headless check of the .glb -> .vox converter:
##   godot --headless --script res://tests/test_glb_to_vox.gd
## Builds its own test model in code, so no model files are needed.

const Voxelizer := preload("res://scripts/art/glb_voxelizer.gd")
const Writer := preload("res://scripts/art/vox_writer.gd")
const Loader := preload("res://scripts/art/vox_loader.gd")

const TMP_GLB: String = "user://test_glb_to_vox/probe.glb"
const TMP_VOX: String = "user://test_glb_to_vox/probe.vox"
const CRIMSON: int = 3  # "A crimson" in ArtPalette
const INK: int = 14

var failures: int = 0


func check(cond: bool, what: String) -> void:
	if cond:
		print("PASS ", what)
	else:
		failures += 1
		print("FAIL ", what)


func _init() -> void:
	_test_convert()
	_test_arms_down()
	_test_floor_props()
	_test_fill_open_bottom()
	_test_specks()
	print("glb to vox tests: %d failure(s)" % failures)
	quit(1 if failures > 0 else 0)


## A 2 m crimson capsule with a black box "nose" on its front (+Z, glTF forward).
func _make_probe() -> Node3D:
	var root := Node3D.new()
	root.name = "Probe"
	var body := MeshInstance3D.new()
	body.name = "Body"
	var capsule := CapsuleMesh.new()
	capsule.height = 2.0
	capsule.radius = 0.3
	var red := StandardMaterial3D.new()
	red.albedo_color = Color("#b52d3f")
	capsule.material = red
	body.mesh = capsule
	body.position.y = 1.0
	root.add_child(body)
	var nose := MeshInstance3D.new()
	nose.name = "Nose"
	var box := BoxMesh.new()
	box.size = Vector3(0.12, 0.12, 0.12)
	var black := StandardMaterial3D.new()
	black.albedo_color = Color("#120c14")
	box.material = black
	nose.mesh = box
	nose.position = Vector3(0.0, 1.6, 0.33)
	root.add_child(nose)
	return root


func _test_convert() -> void:
	var probe: Node3D = _make_probe()
	var doc := GLTFDocument.new()
	var state := GLTFState.new()
	check(doc.append_from_scene(probe, state) == OK, "probe model exports to glTF")
	DirAccess.make_dir_recursive_absolute(TMP_GLB.get_base_dir())
	check(doc.write_to_filesystem(state, TMP_GLB) == OK, "probe .glb is written")
	probe.free()

	var model: Dictionary = Voxelizer.convert_file(TMP_GLB, {"height": 64, "palette": "gaslight", "fine_head": false})
	check(not model.has("error"), "probe converts (%s)" % model.get("error", "ok"))
	if model.has("error"):
		return
	var size: Vector3i = model["size"]
	var voxels: PackedByteArray = model["voxels"]
	check(size.z == 64, "model is 64 voxels tall (got %d)" % size.z)
	# 64 voxels per 2 m: the 0.6 m capsule is about 19 wide, the nose adds 3 at the front.
	check(size.y >= 18 and size.y <= 21 and size.x >= 20 and size.x <= 24, "footprint matches the probe (%d x %d)" % [size.x, size.y])

	var min_z: int = 255
	var counts: Dictionary = {}
	var nose_x: Array[int] = []
	for i: int in voxels.size() / 4:
		min_z = mini(min_z, voxels[i * 4 + 2])
		var ci: int = voxels[i * 4 + 3]
		counts[ci] = int(counts.get(ci, 0)) + 1
		if ci == INK:
			nose_x.append(voxels[i * 4])
	check(min_z == 0, "feet stand on z = 0")
	check(counts.keys().size() == 2 and counts.has(CRIMSON) and counts.has(INK), "colours snap to crimson and ink only (%s)" % [counts])
	var solid: int = voxels.size() / 4
	check(solid > int((model["stats"] as Dictionary)["surface_voxels"]), "inside is filled (%d solid voxels)" % solid)

	var hollow: Dictionary = Voxelizer.convert_file(TMP_GLB, {"fill": false, "palette": "gaslight", "height": 64, "fine_head": false})
	var shell: PackedByteArray = hollow["voxels"]
	check(shell.size() < voxels.size(), "--hollow keeps only the shell")
	nose_x.clear()
	for i: int in shell.size() / 4:
		if shell[i * 4 + 3] == INK:
			nose_x.append(shell[i * 4])
	check(not nose_x.is_empty() and nose_x.min() > size.x * 0.6, "the nose is on the +X side, the model's front in MagicaVoxel")

	var source: Dictionary = Voxelizer.convert_file(TMP_GLB, {"palette": "source", "colors": 4})
	var pal: PackedColorArray = source["palette"]
	check(pal.size() == 256 and _has_near(pal, Color("#b52d3f")), "source palette keeps the model's own red")

	check(Writer.write_vox(TMP_VOX, model) == OK, ".vox is written")
	var back: Dictionary = Loader.read_vox(TMP_VOX)
	check(not back.is_empty() and back["size"] == size and back["voxels"] == voxels, ".vox reads back identical")
	var mesh: ArrayMesh = Loader.build_mesh(back, 0.03)
	var aabb: AABB = mesh.get_aabb()
	check(absf(aabb.size.y - 1.92) < 0.05, "in game it is about 1.92 m tall (%.2f)" % aabb.size.y)
	# The nose must point along Godot's forward (-Z) once loaded.
	var nose_z: float = INF
	var arrays: Array = mesh.surface_get_arrays(0)
	var verts: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
	var cols: PackedColorArray = arrays[Mesh.ARRAY_COLOR]
	var body_min_z: float = INF
	for i: int in verts.size():
		if cols[i].is_equal_approx(back["palette"][INK - 1]):
			nose_z = minf(nose_z, verts[i].z)
		else:
			body_min_z = minf(body_min_z, verts[i].z)
	check(nose_z < body_min_z + 0.04, "in game the nose faces -Z (forward)")

	var side: String = TMP_VOX.get_basename() + ".json"
	var cm := preload("res://scripts/art/character_model.gd")
	check(is_equal_approx(cm.model_voxel_size(TMP_VOX, 0.03), 0.03), "no sidecar keeps the default voxel size")
	var f: FileAccess = FileAccess.open(side, FileAccess.WRITE)
	f.store_string("{\"voxel_size\": 0.015}")
	f.close()
	check(is_equal_approx(cm.model_voxel_size(TMP_VOX, 0.03), 0.015), "a sidecar .json sets the voxel size")
	DirAccess.remove_absolute(side)

	check(Voxelizer.convert_file("user://does_not_exist.glb").has("error"), "a missing file reports an error")
	_test_fine_head(mesh)
	_test_prop()
	DirAccess.remove_absolute(TMP_GLB)
	DirAccess.remove_absolute(TMP_VOX)


## T-pose skeleton: the arm swings down; with arms_down = 0 it stays put.
func _test_arms_down() -> void:
	var skel := Skeleton3D.new()
	var hips: int = _bone(skel, "Hips", -1, Vector3(0, 1.0, 0))
	var chest: int = _bone(skel, "Chest", hips, Vector3(0, 0.45, 0))
	_bone(skel, "Head", chest, Vector3(0, 0.3, 0))
	for side: float in [1.0, -1.0]:
		var clav: int = _bone(skel, "Clav%d" % side, chest, Vector3(0.06 * side, 0.0, 0))
		var arm: int = _bone(skel, "Arm%d" % side, clav, Vector3(0.14 * side, 0.0, 0))
		var fore: int = _bone(skel, "Fore%d" % side, arm, Vector3(0.28 * side, 0.0, 0))
		_bone(skel, "Hand%d" % side, fore, Vector3(0.26 * side, 0.0, 0))
	_bone(skel, "Foot", hips, Vector3(0, -1.0, 0))
	var notes := PackedStringArray()
	var posed: Array[Transform3D] = Voxelizer._posed_globals(skel, Transform3D.IDENTITY, {"arms_down": -1.0}, notes)
	var hand: int = skel.find_bone("Hand1")
	var arm_b: int = skel.find_bone("Arm1")
	var drop: Vector3 = posed[hand].origin - posed[arm_b].origin
	check(notes.size() == 2, "both T-pose arms are found (%s)" % [notes])
	check(drop.y < -0.45 and absf(drop.x) < 0.2, "the hand ends up below the shoulder (%s)" % drop)
	check(posed[skel.find_bone("Head")].origin.is_equal_approx(Vector3(0, 1.75, 0)), "the head doesn't move")
	var kept: Array[Transform3D] = Voxelizer._posed_globals(skel, Transform3D.IDENTITY, {"arms_down": 0.0}, PackedStringArray())
	check(kept[hand].origin.is_equal_approx(Vector3(0.74, 1.45, 0)), "arms_down 0 keeps the T-pose")
	skel.free()


## The fine head lines up with the body: together they fill the same box as the
## single-grid model, the body stops at the cut, and CharacterModel finds the head.
func _test_fine_head(whole: ArrayMesh) -> void:
	var model: Dictionary = Voxelizer.convert_file(TMP_GLB, {"height": 64, "palette": "gaslight"})
	check(model.has("head"), "a fine head is made by default")
	if not model.has("head"):
		return
	var size: Vector3i = model["size"]
	var cut: int = int(size.z * Voxelizer.HEAD_CUT)
	var top: int = 0
	var body: PackedByteArray = model["voxels"]
	for i: int in body.size() / 4:
		top = maxi(top, body[i * 4 + 2])
	check(top == cut - 1, "the body stops at the cut (top z %d, cut %d)" % [top, cut])
	var head: Dictionary = model["head"]
	check((head["size"] as Vector3i).z == size.z * 2 - cut * 2, "the head file covers the cut to the crown at twice the detail")
	var body_mesh: ArrayMesh = Loader.build_mesh(model, 0.03)
	var head_mesh: ArrayMesh = Loader.build_mesh(head, 0.015)
	var joined: AABB = body_mesh.get_aabb().merge(AABB(head_mesh.get_aabb().position + (head["offset"] as Vector3) * 0.03, head_mesh.get_aabb().size))
	var want: AABB = whole.get_aabb()
	check(joined.position.distance_to(want.position) < 0.035 and joined.end.distance_to(want.end) < 0.035,
		"body + head fill the same box as the one-grid model (%s vs %s)" % [joined, want])
	var hp: String = TMP_VOX.get_basename() + "_head.vox"
	Writer.write_vox(TMP_VOX, model)
	Writer.write_vox(hp, head)
	var side: String = TMP_VOX.get_basename() + ".json"
	var off: Vector3 = (head["offset"] as Vector3) * 0.03
	var f: FileAccess = FileAccess.open(side, FileAccess.WRITE)
	f.store_string(JSON.stringify({"head": {"file": hp.get_file(), "voxel_size": 0.015, "offset": [off.x, off.y, off.z]}}))
	f.close()
	var cm := preload("res://scripts/art/character_model.gd")
	var info: Dictionary = cm.model_head_info(TMP_VOX)
	check(not info.is_empty() and (info["offset"] as Vector3).is_equal_approx(off), "CharacterModel reads the head from the sidecar")
	check(cm.model_head_info("") .is_empty(), "no model, no head")
	DirAccess.remove_absolute(side)
	DirAccess.remove_absolute(hp)


## A spare piece lying on the floor beside the body goes; a shoe under it stays.
func _test_floor_props() -> void:
	var root: Node3D = _make_probe()
	for spot: Vector3 in [Vector3(0.9, 0.05, 0.0), Vector3(0.0, 0.05, 0.1)]:
		var piece := MeshInstance3D.new()
		var box := BoxMesh.new()
		box.size = Vector3(0.2, 0.1, 0.2)
		piece.mesh = box
		piece.position = spot
		root.add_child(piece)
	var tris: Dictionary = Voxelizer.collect_triangles(root)
	root.free()
	var before: int = (tris["pos"] as PackedVector3Array).size() / 3
	Voxelizer._drop_floor_props(tris)
	var after: int = (tris["pos"] as PackedVector3Array).size() / 3
	check(before - after == 12, "the loose floor piece is left out (%d -> %d triangles)" % [before, after])
	check((tris["tex"] as Array).size() == after, "per-triangle arrays stay in step")
	var far: float = 0.0
	for p: Vector3 in tris["pos"]:
		far = maxf(far, p.x)
	check(far < 0.5, "nothing is left out beside the body (x up to %.2f)" % far)


## Props keep their real size at a 128-tall character's voxel size, and get no head file.
func _test_prop() -> void:
	var prop: Dictionary = Voxelizer.convert_file(TMP_GLB, {"prop": true, "palette": "gaslight"})
	check(not prop.has("error"), "probe converts as a prop (%s)" % prop.get("error", "ok"))
	if prop.has("error"):
		return
	var size: Vector3i = prop["size"]
	check(absi(size.z - 134) <= 1, "a 2 m prop is 2 / 0.015 = 134 voxels tall (got %d)" % size.z)
	check(is_equal_approx(float(prop["voxel_size"]), 0.015), "a prop reports 0.015 m voxels")
	check(not prop.has("head"), "a prop gets no fine head")
	var small: Dictionary = Voxelizer.convert_file(TMP_GLB, {"prop": true, "metres": 1.0, "palette": "gaslight"})
	check(absi((small["size"] as Vector3i).z - 67) <= 1, "--metres 1 makes the longest side 1 m (%d voxels)" % (small["size"] as Vector3i).z)


## A coat open at the bottom fills solid; a notch open to the front stays open; a
## one-voxel pinhole in a wall is filled.
func _test_fill_open_bottom() -> void:
	var size := Vector3i(12, 12, 12)
	var grid := PackedByteArray()
	grid.resize(size.x * size.y * size.z)
	var at := func(x: int, y: int, z: int) -> int: return x + size.x * (y + size.y * z)
	# A tube: walls from z 2 to 9 around x,y 2..9, a lid at z 10, no bottom.
	for z: int in range(2, 11):
		for y: int in range(2, 10):
			for x: int in range(2, 10):
				var wall: bool = x == 2 or x == 9 or y == 2 or y == 9 or z == 10
				if wall:
					grid[at.call(x, y, z)] = 1
	grid[at.call(9, 5, 6)] = 0  # pinhole in the front wall
	Voxelizer._fill_interior(grid, size)
	check(grid[at.call(5, 5, 4)] != 0, "inside a coat open at the bottom is filled")
	check(grid[at.call(5, 5, 2)] != 0, "the filling reaches the hem")
	check(grid[at.call(9, 5, 6)] != 0, "a pinhole in the wall is filled")
	check(grid[at.call(5, 5, 1)] == 0, "nothing is added below the hem")
	# A U open to the front (+X): the gap stays open, so silhouettes keep their gaps.
	grid.fill(0)
	for z: int in range(2, 8):
		for y: int in range(2, 10):
			for x: int in range(2, 6):
				if x == 2 or y == 2 or y == 9 or z == 7:
					grid[at.call(x, y, z)] = 1
	Voxelizer._fill_interior(grid, size)
	check(grid[at.call(4, 5, 4)] == 0, "a gap open to the front stays open")


## A tiny loose speck goes; a bigger loose piece (an earring) stays.
func _test_specks() -> void:
	var v := PackedByteArray()
	for z: int in 6:
		for y: int in 6:
			for x: int in 6:
				v.append_array([x, y, z, 1])
	v.append_array([10, 10, 10, 2])  # speck
	for z: int in 3:
		for y: int in 3:
			v.append_array([20, y, z, 3])  # 9-voxel piece
	var model: Dictionary = {"voxels": v}
	var dropped: int = Voxelizer._drop_specks(model, 8)
	check(dropped == 1 and (model["voxels"] as PackedByteArray).size() / 4 == 216 + 9, "a 1-voxel speck goes, a 9-voxel piece stays (dropped %d)" % dropped)


func _bone(skel: Skeleton3D, bone_name: String, parent: int, offset: Vector3) -> int:
	skel.add_bone(bone_name)
	var b: int = skel.get_bone_count() - 1
	if parent >= 0:
		skel.set_bone_parent(b, parent)
	skel.set_bone_rest(b, Transform3D(Basis.IDENTITY, offset))
	return b


func _has_near(pal: PackedColorArray, c: Color) -> bool:
	for p: Color in pal:
		if absf(p.r - c.r) + absf(p.g - c.g) + absf(p.b - c.b) < 0.12:
			return true
	return false
