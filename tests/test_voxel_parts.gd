extends SceneTree
## Headless check of the animation part split (VoxelParts) and of CharacterModel
## building its rig from part files:
##   godot --headless --script res://tests/test_voxel_parts.gd
## Builds a blocky stand-in figure in code: no model files are needed.

const Parts := preload("res://scripts/art/voxel_parts.gd")
const Writer := preload("res://scripts/art/vox_writer.gd")
const DIR: String = "user://test_voxel_parts/"

var failures: int = 0


func check(cond: bool, what: String) -> void:
	if cond:
		print("PASS ", what)
	else:
		failures += 1
		print("FAIL ", what)


func _init() -> void:
	var model: Dictionary = _figure()
	var r: Dictionary = Parts.split(model)
	var parts: Dictionary = r["parts"]
	var pivots: Dictionary = r["pivots"]
	for name: String in Parts.PART_NAMES:
		check(pivots.has(name) and not (parts[name] as PackedByteArray).is_empty(), "%s is found (%s)" % [name, r["notes"]])
	if failures > 0:
		_finish()
		return
	# Character's left is MagicaVoxel +Y: the arm at y 22..25 is arm_l.
	check(_all(parts["arm_l"], func(x: int, y: int, z: int) -> bool: return y >= 13), "arm_l is on the +Y side")
	check(_all(parts["arm_r"], func(x: int, y: int, z: int) -> bool: return y < 13), "arm_r is on the -Y side")
	check(_all(parts["leg_l"], func(x: int, y: int, z: int) -> bool: return z < 66), "legs stay below the hips (plus the hip joint ball)")
	check(_count_at(parts["arm_l"], Vector3i(5, 23, 50)) == 1, "the hand is part of the arm")
	check(_count_at(parts["torso"], Vector3i(5, 13, 70)) == 1, "the chest is torso")
	check(_count_at(parts["leg_r"], Vector3i(5, 8, 2)) == 1, "the right foot is leg_r")
	var sp: Vector3 = pivots["arm_l"]
	check(sp.z > 92.0 and sp.z < 104.0 and sp.y > 21.0 and sp.y < 27.0, "shoulder pivot sits in the top of the arm (%s)" % sp)
	var hp: Vector3 = pivots["leg_l"]
	check(hp.z > 50.0 and hp.z < 64.0 and hp.y > 13.0, "hip pivot sits over the left thigh (%s)" % hp)
	# Every voxel of the figure is in exactly one part, except joint-ball copies.
	var owner: Dictionary = {}
	var copies: int = 0
	for name: String in Parts.PART_NAMES:
		var v: PackedByteArray = parts[name]
		for i: int in v.size() / 4:
			var q := Vector3i(v[i * 4], v[i * 4 + 1], v[i * 4 + 2])
			if owner.has(q):
				copies += 1
			owner[q] = true
	check(owner.size() == (model["voxels"] as PackedByteArray).size() / 4, "the parts cover the whole figure")
	check(copies > 0, "limbs carry joint-ball copies (%d)" % copies)
	_test_rig(model)
	_finish()


func _finish() -> void:
	print("voxel parts tests: %d failure(s)" % failures)
	quit(1 if failures > 0 else 0)


## A block figure 128 tall, symmetric about y = 13: legs (y 6..11 and 14..19, z 0..55),
## torso (y 5..20, z 56..109), head (y 8..17, z 110..127), arms hanging free beside the
## torso (y 0..3 and 22..25, z 50..103) joined to it by a shoulder band (z 98..103).
func _figure() -> Dictionary:
	var size := Vector3i(12, 26, 128)
	var v := PackedByteArray()
	for z: int in size.z:
		for y: int in size.y:
			for x: int in range(1, 11):
				var leg: bool = z < 56 and ((y >= 6 and y <= 11) or (y >= 14 and y <= 19))
				var torso: bool = z >= 56 and z < 110 and y >= 5 and y <= 20
				var head: bool = z >= 110 and y >= 8 and y <= 17 and x >= 2 and x <= 9
				var arm: bool = z >= 50 and z < 104 and x >= 3 and x <= 8 and ((y >= 0 and y <= 3) or (y >= 22 and y <= 25))
				# Shoulders join the arms to the torso at the top.
				var shoulder: bool = z >= 98 and z < 104 and y >= 0 and y <= 25 and x >= 3 and x <= 8
				if leg or torso or head or arm or shoulder:
					v.append_array([x, y, z, 1])
	return {"size": size, "voxels": v, "palette": _palette()}


func _palette() -> PackedColorArray:
	var p := PackedColorArray()
	p.resize(256)
	p.fill(Color.GRAY)
	return p


func _all(v: PackedByteArray, f: Callable) -> bool:
	for i: int in v.size() / 4:
		if not f.call(v[i * 4], v[i * 4 + 1], v[i * 4 + 2]):
			return false
	return true


func _count_at(v: PackedByteArray, q: Vector3i) -> int:
	var n: int = 0
	for i: int in v.size() / 4:
		if v[i * 4] == q.x and v[i * 4 + 1] == q.y and v[i * 4 + 2] == q.z:
			n += 1
	return n


## Writes the figure as the converter would (body, parts, sidecar), then checks that
## CharacterModel builds the rig and that at rest it matches the whole model.
func _test_rig(model: Dictionary) -> void:
	var voxelizer := preload("res://scripts/art/glb_voxelizer.gd")
	model["stats"] = {"notes": PackedStringArray()}
	voxelizer.add_parts(model)
	DirAccess.make_dir_recursive_absolute(DIR + "fig_parts")
	check(Writer.write_vox(DIR + "fig.vox", model) == OK, "figure is written")
	var vsize: float = 0.015
	var meta: Dictionary = {"voxel_size": vsize, "parts": {}}
	for name: String in model["parts"]:
		var e: Dictionary = model["parts"][name]
		Writer.write_vox(DIR + "fig_parts/%s.vox" % name, {"size": model["size"], "voxels": e["voxels"], "palette": model["palette"]})
		var p: Vector3 = (e["pivot"] as Vector3) * vsize
		meta["parts"][name] = {"file": "fig_parts/%s.vox" % name, "pivot": [p.x, p.y, p.z]}
	var f: FileAccess = FileAccess.open(DIR + "fig.json", FileAccess.WRITE)
	f.store_string(JSON.stringify(meta))
	f.close()

	var cm := CharacterModel.new()
	cm.voxel_size = vsize
	cm.model_id = "unused"
	cm.loaded_path = DIR + "fig.vox"
	check(cm._load_parts(DIR + "fig.vox"), "CharacterModel loads the parts")
	for part: String in CharacterModel.PART_NODES:
		check(cm.get_part(part) != null, "rig has %s" % CharacterModel.PART_NODES[part])
	var arm: Node3D = cm.get_part("arm_l")
	check(arm != null and arm.get_parent() == cm.get_part("torso"), "arms hang off the torso")
	# At rest every part mesh sits where the whole model's mesh is: the mesh offset
	# undoes the joint position.
	var whole: AABB = VoxLoader.load_mesh(DIR + "fig.vox", vsize).get_aabb()
	var merged := AABB()
	var first: bool = true
	for node: Node3D in cm.parts.values():
		var m: MeshInstance3D = node.get_node("Mesh")
		var box: AABB = (_global(m) * m.mesh.get_aabb())
		merged = box if first else merged.merge(box)
		first = false
	check(merged.position.is_equal_approx(whole.position) and merged.size.is_equal_approx(whole.size), "at rest the parts line up with the whole model (%s vs %s)" % [merged, whole])
	# Swinging the left arm forward moves the hand, not the shoulder.
	var hand_before: Vector3 = _global(arm) * Vector3(0, -0.6, 0)
	arm.rotation.x = PI * 0.5  # +X turns a hanging arm forward (-Z)
	var hand_after: Vector3 = _global(arm) * Vector3(0, -0.6, 0)
	check(hand_after.z < hand_before.z - 0.3, "a raised arm reaches forward (-Z)")
	cm.free()
	for file: String in DirAccess.get_files_at(DIR + "fig_parts"):
		DirAccess.remove_absolute(DIR + "fig_parts/" + file)
	DirAccess.remove_absolute(DIR + "fig_parts")
	DirAccess.remove_absolute(DIR + "fig.vox")
	DirAccess.remove_absolute(DIR + "fig.json")


## Transform from a node to the CharacterModel (they aren't in a tree here).
func _global(n: Node3D) -> Transform3D:
	var t: Transform3D = n.transform
	var p: Node = n.get_parent()
	while p is Node3D and not (p is CharacterModel):
		t = (p as Node3D).transform * t
		p = p.get_parent()
	return t
