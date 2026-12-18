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
	check(_count_at(parts["hand_l"], Vector3i(5, 23, 50)) == 1, "the fingertips are hand_l")
	check(_count_at(parts["forearm_l"], Vector3i(5, 23, 70)) == 1, "mid forearm is forearm_l")
	check(_count_at(parts["arm_l"], Vector3i(5, 23, 92)) == 1, "the upper arm is arm_l")
	check(_count_at(parts["torso"], Vector3i(5, 13, 90)) == 1, "the chest is torso")
	check(_count_at(parts["hips"], Vector3i(5, 13, 60)) == 1, "the pelvis is hips")
	check(_count_at(parts["foot_r"], Vector3i(5, 8, 2)) == 1, "the right foot is foot_r")
	check(_count_at(parts["shin_r"], Vector3i(5, 8, 20)) == 1, "the right shin is shin_r")
	check(_count_at(parts["leg_r"], Vector3i(5, 8, 45)) == 1, "the right thigh is leg_r")
	# Arm from the shoulder joint (z ~101) to the fingertips (z 50): elbow about 0.42 of
	# the way down, wrist about 0.76. Knee about halfway up to the hip joint.
	check(_between(pivots["forearm_l"].z, 74.0, 86.0), "elbow pivot sits partway down the arm (%s)" % pivots["forearm_l"])
	check(_between(pivots["hand_l"].z, 56.0, 68.0), "wrist pivot sits above the hand (%s)" % pivots["hand_l"])
	check(_between(pivots["shin_l"].z, 27.0, 37.0), "knee pivot sits halfway up the leg (%s)" % pivots["shin_l"])
	check(_between(pivots["foot_l"].z, 3.0, 11.0), "ankle pivot sits just above the sole (%s)" % pivots["foot_l"])
	check(_between(pivots["torso"].z, 62.0, 76.0), "the chest bends at the waist (%s)" % pivots["torso"])
	check(Parts.PARENT["hand_l"] == "forearm_l" and Parts.PARENT["foot_r"] == "shin_r" and Parts.PARENT["torso"] == "hips", "parts chain like bones")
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
	# Joint balls copy only the parent's hidden voxels: the hand's ball is forearm.
	var fore: Dictionary = {}
	var fv: PackedByteArray = parts["forearm_l"]
	for i: int in fv.size() / 4:
		fore[Vector3i(fv[i * 4], fv[i * 4 + 1], fv[i * 4 + 2])] = true
	var hv: PackedByteArray = parts["hand_l"]
	var foreign: int = 0
	for i: int in hv.size() / 4:
		var q := Vector3i(hv[i * 4], hv[i * 4 + 1], hv[i * 4 + 2])
		if q.z >= int(pivots["hand_l"].z) + 1 and not fore.has(q):
			foreign += 1
	check(foreign == 0, "the hand's joint ball holds only forearm voxels (%d others)" % foreign)
	var loose: PackedStringArray = []
	for name: String in parts:
		if (parts[name] as PackedByteArray).size() > 0 and _pieces(parts[name]) > 1:
			loose.append(name)
	check(loose.is_empty(), "every part is one piece, joint ball included (%s)" % ", ".join(loose))
	_test_detached_ball()
	_test_high_shoulder()
	_test_long_shoe()
	_test_claim_side_bits()
	_test_fist(parts["hand_l"])
	_test_rig(model)
	_finish()


func _finish() -> void:
	print("voxel parts tests: %d failure(s)" % failures)
	quit(1 if failures > 0 else 0)


## A block figure 128 tall, symmetric about y = 13: legs (y 6..11 and 14..19, z 0..55),
## torso (y 5..20, z 56..109), head (y 8..17, z 110..127), arms hanging free beside the
## torso (y 0..3 and 22..25, z 50..103) joined to it by a shoulder band (z 98..103).
## shoe: how far the feet reach forward (+X) past the body, in voxels, below the ankle.
func _figure(shoe: int = 0) -> Dictionary:
	var size := Vector3i(12 + shoe, 26, 128)
	var v := PackedByteArray()
	for z: int in size.z:
		for y: int in size.y:
			for x: int in range(1, 11 + shoe):
				var leg: bool = z < 56 and ((y >= 6 and y <= 11) or (y >= 14 and y <= 19)) and (x < 11 or z < 9)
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


## Thin arms under broad, high shoulders (like Josuke): the arm comes loose from the body
## far below the top of the shoulder. The whole shoulder must still go with the arm and
## the pivot sit near its top, or the arm swings from below the shoulder.
func _test_high_shoulder() -> void:
	var size := Vector3i(12, 26, 128)
	var v := PackedByteArray()
	for z: int in size.z:
		for y: int in size.y:
			for x: int in range(1, 11):
				var leg: bool = z < 56 and ((y >= 6 and y <= 11) or (y >= 14 and y <= 19))
				var torso: bool = z >= 56 and z < 110 and y >= 5 and y <= 20
				var head: bool = z >= 110 and y >= 8 and y <= 17 and x >= 2 and x <= 9
				var arm: bool = z >= 50 and z < 110 and x >= 4 and x <= 7 and ((y >= 0 and y <= 3) or (y >= 22 and y <= 25))
				var shoulder: bool = z >= 86 and z < 110 and y >= 0 and y <= 25 and x >= 3 and x <= 8
				if leg or torso or head or arm or shoulder:
					v.append_array([x, y, z, 1])
	var r: Dictionary = Parts.split({"size": size, "voxels": v, "palette": _palette()}, 110)
	var sp: Vector3 = r["pivots"].get("arm_r", Vector3.ZERO)
	check(_count_at(r["parts"].get("arm_r", PackedByteArray()), Vector3i(5, 1, 109)) == 1, "the top of a high shoulder goes with the arm")
	check(_count_at(r["parts"].get("torso", PackedByteArray()), Vector3i(5, 1, 109)) == 0, "the top of a high shoulder is not left on the torso")
	check(sp.z > 104.0 and sp.z < 109.0, "the shoulder pivot sits just under the top of the shoulder (%s)" % sp)

## A long shoe (toe to heel far wider than the shin) must not size the ankle's joint
## ball: that ball's copy of the shin's inside would reach far up the leg and swing out
## of it when the ankle bends.
func _test_long_shoe() -> void:
	var model: Dictionary = _figure(14)
	var r: Dictionary = Parts.split(model)
	var foot: PackedByteArray = (r["parts"] as Dictionary).get("foot_r", PackedByteArray())
	var ankle: Vector3 = (r["pivots"] as Dictionary).get("foot_r", Vector3.ZERO)
	var top: int = 0
	for i: int in foot.size() / 4:
		top = maxi(top, foot[i * 4 + 2])
	check(not foot.is_empty() and top <= int(ankle.z) + 7, "a long shoe's ankle filler stays near the ankle (top z %d, ankle z %.1f)" % [top, ankle.z])


## A ball copy that doesn't touch its part is left out (it would float when the part
## turns).
func _test_detached_ball() -> void:
	var size := Vector3i(8, 8, 8)
	var label := PackedByteArray()
	label.resize(512)
	label[1 + 8 * 1 + 64 * 1] = 9  # one hand voxel at (1, 1, 1)
	var ball := PackedByteArray([2, 2, 2, 5, 3, 3, 3, 5, 6, 6, 6, 5])
	var kept: PackedByteArray = Parts._attached(ball, label, 9, size)
	check(kept.size() == 8, "ball copies chained to the part stay, a loose one goes (%d kept)" % (kept.size() / 4))


func _pieces(v: PackedByteArray) -> int:
	var at: Dictionary = {}
	for i: int in v.size() / 4:
		at[Vector3i(v[i * 4], v[i * 4 + 1], v[i * 4 + 2])] = true
	var seen: Dictionary = {}
	var count: int = 0
	for start: Vector3i in at:
		if seen.has(start):
			continue
		count += 1
		var queue: Array[Vector3i] = [start]
		seen[start] = true
		while not queue.is_empty():
			var q: Vector3i = queue.pop_back()
			for dz: int in range(-1, 2):
				for dy: int in range(-1, 2):
					for dx: int in range(-1, 2):
						var n: Vector3i = q + Vector3i(dx, dy, dz)
						if at.has(n) and not seen.has(n):
							seen[n] = true
							queue.append(n)
	return count


func _between(v: float, lo: float, hi: float) -> bool:
	return v >= lo and v <= hi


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
	var meta: Dictionary = {"voxel_size": vsize, "parts": Parts.write_parts(DIR + "fig.vox", model, vsize)}
	check(String((meta["parts"]["hand_l"] as Dictionary).get("fist", "")) != "", "a fist file is written for each hand")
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
	var fist: Node3D = cm.get_part("hand_r").get_node_or_null("Fist")
	check(fist != null and not fist.visible and cm.get_part("hand_r").get_node("Mesh").visible, "each hand carries a hidden fist beside its open mesh")
	var arm: Node3D = cm.get_part("arm_l")
	check(arm != null and arm.get_parent() == cm.get_part("torso"), "arms hang off the torso")
	check(cm.get_part("hand_l").get_parent() == cm.get_part("forearm_l"), "hands hang off the forearms")
	check(cm.get_part("leg_r").get_parent() == cm.get_part("hips") and cm.get_part("torso").get_parent() == cm.get_part("hips"), "legs and chest hang off the hips")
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
	# Bending the elbow carries the hand with the forearm.
	arm.rotation.x = 0.0
	var hand: Node3D = cm.get_part("hand_l")
	var wrist_before: Vector3 = _global(hand).origin
	cm.get_part("forearm_l").rotation.x = PI * 0.5
	check(_global(hand).origin.z < wrist_before.z - 0.15, "a bent elbow lifts the hand forward")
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


## A cuff or glove edge that stays unlabelled beside the arm (cut off from the body in
## its slice, joined to it only by a thin bridge higher up) goes to the arm, so it
## doesn't hang in the air when the arm lifts. The body and a loose bit that doesn't
## touch the arm stay put.
func _test_claim_side_bits() -> void:
	var size := Vector3i(6, 20, 4)
	var n: int = size.x * size.y * size.z
	var grid := PackedByteArray()
	grid.resize(n)
	var label := PackedByteArray()
	label.resize(n)
	var at := func(x: int, y: int, z: int) -> int: return x + size.x * y + size.x * size.y * z
	for z: int in 4:
		for x: int in 6:
			for y: int in range(8, 13):
				grid[at.call(x, y, z)] = 1  # body, crosses mid_y 10
		for x: int in range(1, 4):
			for y: int in range(1, 4):
				grid[at.call(x, y, z)] = 1
				label[at.call(x, y, z)] = Parts.ARM_R  # the arm
		for y: int in range(1, 5):
			grid[at.call(4, y, z)] = 1  # strip on the back of the arm
		grid[at.call(0, 5, z)] = 1  # a loose bit not touching the arm
	var claimed: int = Parts._claim_side_bits(grid, size, label, Parts.ARM_R, -1, 10.0, 0, 3)
	check(claimed == 16, "the strip beside the arm is claimed (%d)" % claimed)
	check(label[at.call(4, 4, 2)] == Parts.ARM_R, "a strip cell is the arm's")
	check(label[at.call(0, 5, 2)] == 0, "a bit not touching the arm stays")
	check(label[at.call(3, 10, 2)] == 0, "the body stays")


## A fist keeps the hand's wrist end and closes the fingers into a knuckle block: it is
## shorter than the open hand, still one piece, and uses the hand's own colours.
func _test_fist(hand: PackedByteArray) -> void:
	var fist: PackedByteArray = Parts.make_fist(hand)
	var lo_open: int = 999
	var hi_open: int = -1
	var lo_fist: int = 999
	var hi_fist: int = -1
	for i: int in hand.size() / 4:
		lo_open = mini(lo_open, hand[i * 4 + 2])
		hi_open = maxi(hi_open, hand[i * 4 + 2])
	for i: int in fist.size() / 4:
		lo_fist = mini(lo_fist, fist[i * 4 + 2])
		hi_fist = maxi(hi_fist, fist[i * 4 + 2])
	check(not fist.is_empty() and hi_fist == hi_open, "the fist keeps the wrist end")
	check(lo_fist > lo_open + 2, "the fist is shorter than the open hand (%d..%d vs %d..%d)" % [lo_fist, hi_fist, lo_open, hi_open])
	var pieces: Array = preload("res://scripts/art/glb_voxelizer.gd")._pieces(fist)
	check(pieces.size() == 1, "the fist is one piece (%d)" % pieces.size())
	check(Parts.make_fist(PackedByteArray()).is_empty(), "no hand, no fist")
