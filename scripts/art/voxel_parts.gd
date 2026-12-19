class_name VoxelParts
extends RefCounted
## Splits a standing voxel character into rigid parts for animation: torso, head, arm_l,
## arm_r, leg_l, leg_r (the same six the M1b tech test animated), each with a pivot at
## its joint. Left and right are the character's own (its left is MagicaVoxel +Y, which
## is game -X once the model faces -Z).
##
## It works from the voxels alone, so it needs no skeleton:
## - arms: going down slice by slice from the chest, an arm is the piece beside the torso
##   that has come loose from it (the armpit). Above the armpit, the arm keeps what lies
##   outside its inner edge (the shoulder). Below, it follows its own piece down to the
##   hand; where it touches the body or a coat it keeps what lies under its outline.
## - legs: everything below the crotch, split down the middle line. The crotch is where
##   the legs come apart, within limits (touching thighs and long coats close the gap
##   too low). A long coat's skirt splits with the legs, like a coat in a stride.
## - head: everything from the head cut up (the converter's fine head, when there is one).
## - torso: the rest.
##
## Joints: a rigid limb that swings leaves a hole where it met its parent. Each part also
## takes a copy of its parent's hidden inside voxels within a ball around its pivot. A ball
## turned about its centre stays where it was, so the joint stays filled. Hidden voxels
## are never seen at rest, so the copies don't show.

const VoxWriterScript := preload("res://scripts/art/vox_writer.gd")

## Part names; a voxel's label is its part's index + 1. "torso" is the chest and
## "arm_l"/"leg_l" are the upper arm and thigh, so code written for the first six parts
## keeps working.
const PART_NAMES: PackedStringArray = [
	"torso", "head", "arm_l", "arm_r", "leg_l", "leg_r",
	"hips", "forearm_l", "hand_l", "forearm_r", "hand_r", "shin_l", "foot_l", "shin_r", "foot_r",
]
const TORSO: int = 1
const HEAD: int = 2
const ARM_L: int = 3
const ARM_R: int = 4
const LEG_L: int = 5
const LEG_R: int = 6
const HIPS: int = 7
const FOREARM_L: int = 8
const HAND_L: int = 9
const FOREARM_R: int = 10
const HAND_R: int = 11
const SHIN_L: int = 12
const FOOT_L: int = 13
const SHIN_R: int = 14
const FOOT_R: int = 15
## Each part hangs off this one (hips is the root), so turning a parent carries its
## children, like bones.
const PARENT: Dictionary = {
	"hips": "", "torso": "hips", "head": "torso",
	"arm_l": "torso", "forearm_l": "arm_l", "hand_l": "forearm_l",
	"arm_r": "torso", "forearm_r": "arm_r", "hand_r": "forearm_r",
	"leg_l": "hips", "shin_l": "leg_l", "foot_l": "shin_l",
	"leg_r": "hips", "shin_r": "leg_r", "foot_r": "shin_r",
}

## Joints along the limbs, from average human proportions (share of the height:
## shoulder to elbow 0.186, elbow to wrist 0.146, wrist to fingertip 0.108; knee 0.285
## and ankle 0.039 above the floor, hip 0.53). Arms are measured along the arm from the
## shoulder joint to the fingertips.
const ELBOW_AT: float = 0.42
const WRIST_AT: float = 0.76
## Knee as a share of the hip joint's height; ankle as a share of the whole height
## (a little above the bone, so a shoe or boot heel stays whole with the foot).
const KNEE_AT: float = 0.54
const ANKLE_AT: float = 0.055
## Voxels above the ankle cut where the shin's own width is measured (for the ankle's
## joint ball): high enough to clear the shoe, low enough to be the ankle.
const ANKLE_RING_ABOVE: int = 3
## The spine bends this share of the height above the hip joints (the waist): below
## it is the hips part, above it the chest ("torso").
## Fist: share of the open hand kept from the wrist, and knuckle block depth (voxels).
const FIST_PALM: float = 0.55
const FIST_DEPTH: int = 3
const WAIST_ABOVE_HIPS: float = 0.08

## Arms are looked for between these shares of the height (armpit low enough, hand high
## enough).
const ARM_TOP: float = 0.84
const ARM_BOTTOM: float = 0.25
## Where the head starts when there is no fine head (share of height).
const HEAD_CUT: float = 0.86
## The crotch is where the legs come apart, kept within these shares of the height:
## thighs that touch, or a long coat, close the gap lower down than the real crotch.
const CROTCH_MIN: float = 0.42
const CROTCH_MAX: float = 0.52
## The hip joints sit this share of the height above the crotch.
const HIP_ABOVE_CROTCH: float = 0.03
## The shoulder joint sits this share of the height under the top of the shoulder (a real
## one is 4-6 cm under it; CMU mocap puts it at 0.82-0.83 of the height).
const SHOULDER_JOINT_BELOW_TOP: float = 0.03
## Longest an arm can be from the top of the shoulder to the fingertips (share of the
## height). Where the arm touches the body or a coat, it is followed down to here.
const ARM_LENGTH: float = 0.42


## Writes model["parts"] (see GlbVoxelizer.add_parts) beside out_path as
## <name>_parts/<part>.vox, each in the body's grid so it lines up with the body at
## rest, after clearing old part files. Returns the sidecar's "parts" entry
## ({part: {"file"?, "pivot": [x, y, z] metres}}), {} when the model has no parts, or
## {"error": message}.
static func write_parts(out_path: String, model: Dictionary, voxel_size: float) -> Dictionary:
	var dir: String = out_path.get_basename() + "_parts"
	if DirAccess.dir_exists_absolute(dir):
		for old: String in DirAccess.get_files_at(dir):
			if old.get_extension() == "vox":
				DirAccess.remove_absolute(dir.path_join(old))
	if not model.has("parts"):
		if DirAccess.dir_exists_absolute(dir):
			DirAccess.remove_absolute(dir)
		return {}
	DirAccess.make_dir_recursive_absolute(dir)
	var out: Dictionary = {}
	var parts: Dictionary = model["parts"]
	for name: String in parts:
		var part: Dictionary = parts[name]
		var piv: Vector3 = (part["pivot"] as Vector3) * voxel_size
		var entry: Dictionary = {"pivot": [snappedf(piv.x, 0.0001), snappedf(piv.y, 0.0001), snappedf(piv.z, 0.0001)]}
		if part.has("voxels"):
			var err: Error = VoxWriterScript.write_vox(dir.path_join(name + ".vox"), {"size": model["size"], "voxels": part["voxels"], "palette": model["palette"]})
			if err != OK:
				return {"error": "could not write part %s (error %d)" % [name, err]}
			entry["file"] = dir.get_file().path_join(name + ".vox")
			if name == "hand_l" or name == "hand_r":
				var fist: PackedByteArray = make_fist(part["voxels"])
				if not fist.is_empty() and VoxWriterScript.write_vox(dir.path_join(name + "_fist.vox"), {"size": model["size"], "voxels": fist, "palette": model["palette"]}) == OK:
					entry["fist"] = dir.get_file().path_join(name + "_fist.vox")
		out[name] = entry
	return out


## A closed fist made from an open hand hanging down (x, y, z, colour quads in the body
## grid): keeps the wrist end (the top FIST_PALM of the hand) and closes it with a
## knuckle block FIST_DEPTH layers deep, filling the palm's outline, in the colour most
## of the cut fingers had. The animator swaps it in for guard and punches.
static func make_fist(hand: PackedByteArray) -> PackedByteArray:
	var n: int = hand.size() / 4
	if n == 0:
		return PackedByteArray()
	var top: int = 0
	var bot: int = 255
	for i: int in n:
		top = maxi(top, hand[i * 4 + 2])
		bot = mini(bot, hand[i * 4 + 2])
	var cut: int = top - int((top - bot + 1) * FIST_PALM)
	var out := PackedByteArray()
	var have: Dictionary = {}
	var colours: Dictionary = {}
	var lo := Vector2i(255, 255)
	var hi := Vector2i(-1, -1)
	var xs: Dictionary = {}
	var ys: Dictionary = {}
	for i: int in n:
		var x: int = hand[i * 4]
		var y: int = hand[i * 4 + 1]
		var z: int = hand[i * 4 + 2]
		if z < cut:
			colours[hand[i * 4 + 3]] = int(colours.get(hand[i * 4 + 3], 0)) + 1
			continue
		out.append_array([x, y, z, hand[i * 4 + 3]])
		have[Vector3i(x, y, z)] = true
		if z <= cut + 2:
			lo = Vector2i(mini(lo.x, x), mini(lo.y, y))
			hi = Vector2i(maxi(hi.x, x), maxi(hi.y, y))
			xs[x] = true
			ys[y] = true
	var colour: int = out[3]
	var most: int = 0
	for c: int in colours:
		if int(colours[c]) > most:
			most = colours[c]
			colour = c
	for d: int in range(1, FIST_DEPTH + 1):
		var z: int = cut - d
		if z < 0:
			break
		var inset: bool = d == FIST_DEPTH  # round the knuckle edge a little
		for x: int in range(lo.x, hi.x + 1):
			for y: int in range(lo.y, hi.y + 1):
				if not xs.has(x) or not ys.has(y) or have.has(Vector3i(x, y, z)):
					continue
				if inset and (x == lo.x or x == hi.x or y == lo.y or y == hi.y):
					continue
				out.append_array([x, y, z, colour])
	return out


## model: {"size", "voxels"} (the body; voxels at or above head_cut belong to the head).
## head_cut: first z of the head (-1 = HEAD_CUT of the height).
## Returns {"parts": {name: PackedByteArray of x, y, z, colour}, "pivots": {name:
## Vector3 in voxel units, MagicaVoxel axes}, "notes": PackedStringArray}. A part that
## could not be found (arms held against the body) is left out and lands in the torso.
static func split(model: Dictionary, head_cut: int = -1) -> Dictionary:
	var size: Vector3i = model["size"]
	var voxels: PackedByteArray = model["voxels"]
	var h: int = size.z
	if head_cut < 0:
		head_cut = int(h * HEAD_CUT)
	var sxy: int = size.x * size.y
	var grid := PackedByteArray()
	grid.resize(sxy * size.z)
	for v: int in voxels.size() / 4:
		grid[voxels[v * 4] + size.x * voxels[v * 4 + 1] + sxy * voxels[v * 4 + 2]] = voxels[v * 4 + 3]
	var label := PackedByteArray()
	label.resize(grid.size())
	var notes := PackedStringArray()
	var pivots: Dictionary = {}

	var mid_y: float = _mid_line(grid, size, int(h * 0.6), int(h * 0.72))
	var mid_x: float = _mid_x(grid, size, int(h * 0.6), int(h * 0.72))

	# Head.
	for z: int in range(head_cut, size.z):
		for i: int in range(z * sxy, (z + 1) * sxy):
			if grid[i] != 0:
				label[i] = HEAD
	var neck: PackedVector2Array = []
	for z: int in range(maxi(head_cut - 3, 0), head_cut):
		for c: Vector2i in _cells(grid, size, z):
			neck.append(Vector2(c))
	if not neck.is_empty():
		var nc: Vector2 = _mean2(neck)
		pivots["head"] = Vector3(nc.x + 0.5, nc.y + 0.5, head_cut - h * 0.03)

	# Arms.
	var arm_radius: Dictionary = {}
	# Find both armpits first. An arm held against the body on one side comes loose
	# lower down than the other: bodies are near enough mirror images, so that side
	# uses the other's armpit height and inner edge.
	var pits: Dictionary = {}
	for side: int in [1, -1]:
		pits[side] = _armpit(grid, size, label, side, mid_y, head_cut)
	if not (pits[1] as Dictionary).is_empty() and not (pits[-1] as Dictionary).is_empty():
		var a: Dictionary = pits[1]
		var b: Dictionary = pits[-1]
		if absi(int(a["z"]) - int(b["z"])) > int(h * 0.04):
			var high: int = 1 if int(a["z"]) > int(b["z"]) else -1
			var low: int = -high
			var hz: int = int(pits[high]["z"])
			var inner: float = float(pits[high]["inner"])
			var cells: Array[Vector2i] = []
			for c: Vector2i in _cells(grid, size, hz, label, 0):
				if (c.y + 0.5 - mid_y) * low >= inner:
					cells.append(c)
			if cells.size() >= 4:
				pits[low] = {"z": hz, "cells": cells, "inner": inner, "mirror_of": high}
				notes.append("the %s arm touches the body below the shoulder: its armpit mirrors the other side's" % ("left" if low > 0 else "right"))
	# The mirrored side goes second and borrows the other arm's line, mirrored.
	var order: Array[int] = [1, -1]
	if (pits[1] as Dictionary).has("mirror_of"):
		order = [-1, 1]
	var axes: Dictionary = {}
	for side: int in order:
		var part: int = ARM_L if side > 0 else ARM_R
		var pit: Dictionary = pits[side]
		if pit.has("mirror_of") and axes.has(-side):
			var ax: Array = axes[-side]
			var a0: Vector2 = ax[0]
			var a1: Vector2 = ax[1]
			pit["axis"] = [Vector2(a0.x, 2.0 * mid_y - 1.0 - a0.y), Vector2(a1.x, -a1.y)]
		var found: Dictionary = {} if pit.is_empty() else _find_arm(grid, size, label, side, mid_y, head_cut, part, pit)
		if found.has("axis"):
			axes[side] = found["axis"]
		if found.is_empty():
			notes.append("no %s arm found apart from the body: it stays with the torso" % ("left" if side > 0 else "right"))
			continue
		pivots[PART_NAMES[part - 1]] = found["pivot"]
		arm_radius[part] = found["radius"]
		var claimed: int = _claim_side_bits(grid, size, label, part, side, mid_y, maxi(int(found["bottom"]), 0), int(found["top"]))
		if claimed > 0:
			notes.append("%d loose cuff or glove voxels beside the %s arm go with it" % [claimed, "left" if side > 0 else "right"])

	# Legs.
	var legs: Dictionary = _find_legs(grid, size, label, mid_y)
	if legs.is_empty():
		notes.append("the legs never come apart: they stay with the torso")
	else:
		pivots["leg_l"] = legs["pivot_l"]
		pivots["leg_r"] = legs["pivot_r"]
		notes.append("crotch at z %d (legs come apart below z %d)" % [int(legs["crotch"]), int(legs["join"])])

	# Torso: the rest. Its pivot sits between the hips (or at the hip height).
	for i: int in grid.size():
		if grid[i] != 0 and label[i] == 0:
			label[i] = TORSO
	_adopt_strays(grid, size, label)
	var hip_z: float = float(legs.get("hip_z", h * (CROTCH_MIN + HIP_ABOVE_CROTCH)))
	pivots["hips"] = Vector3(mid_x, mid_y, hip_z)
	var radius: Dictionary = {}
	for part: int in arm_radius:
		radius[PART_NAMES[part - 1]] = arm_radius[part]
	if not legs.is_empty():
		radius["leg_l"] = legs["radius"]
		radius["leg_r"] = legs["radius"]

	# Finer joints: waist, elbows, wrists, knees, ankles.
	var waist: int = int(hip_z + h * WAIST_ABOVE_HIPS)
	var chest: Dictionary = _cut_flat(grid, size, label, TORSO, HIPS, waist, true)
	pivots["torso"] = chest.get("pivot", Vector3(mid_x, mid_y, waist))
	radius["torso"] = float(chest.get("radius", 0.0))
	for arm: Array in [[ARM_L, FOREARM_L, HAND_L], [ARM_R, FOREARM_R, HAND_R]]:
		var aname: String = PART_NAMES[arm[0] - 1]
		if not pivots.has(aname):
			continue
		var cuts: Dictionary = _cut_arm(grid, size, label, arm[0], arm[1], arm[2], pivots[aname])
		for k: String in cuts:
			pivots[k] = cuts[k]["pivot"]
			radius[k] = cuts[k]["radius"]
	for leg: Array in [[LEG_L, SHIN_L, FOOT_L], [LEG_R, SHIN_R, FOOT_R]]:
		var lname: String = PART_NAMES[leg[0] - 1]
		if not pivots.has(lname):
			continue
		var knee: Dictionary = _cut_flat(grid, size, label, leg[0], leg[1], int(hip_z * KNEE_AT), true)
		if knee.is_empty():
			continue
		pivots[PART_NAMES[leg[1] - 1]] = knee["pivot"]
		radius[PART_NAMES[leg[1] - 1]] = knee["radius"]
		var ankle: Dictionary = _cut_flat(grid, size, label, leg[1], leg[2], maxi(int(h * ANKLE_AT), 1), true)
		if not ankle.is_empty():
			pivots[PART_NAMES[leg[2] - 1]] = ankle["pivot"]
			# The ankle cut runs through the whole shoe, toe to heel, so its width would
			# size a joint ball reaching far up the shin, and that copy of the shin's inside
			# swings out of the leg when the ankle bends. Size it from the shin just above.
			var shin_r: float = _ring_radius(grid, size, label, leg[1], maxi(int(h * ANKLE_AT), 1) + ANKLE_RING_ABOVE)
			radius[PART_NAMES[leg[2] - 1]] = minf(ankle["radius"], shin_r) if shin_r > 0.0 else ankle["radius"]
	_adopt_strays(grid, size, label)  # the finer cuts can leave crumbs too

	var parts: Dictionary = {}
	for name: String in PART_NAMES:
		parts[name] = PackedByteArray()
	for z: int in size.z:
		for y: int in size.y:
			for x: int in size.x:
				var i: int = x + size.x * y + sxy * z
				if grid[i] != 0:
					var key: String = PART_NAMES[label[i] - 1]
					var list: PackedByteArray = parts[key]  # packed arrays are values: store back
					list.append_array([x, y, z, grid[i]])
					parts[key] = list

	# Joint balls: hidden voxels of other parts near each part's pivot.
	for part: int in range(1, PART_NAMES.size() + 1):
		var name: String = PART_NAMES[part - 1]
		if part == HEAD or part == HIPS or not pivots.has(name):
			continue
		var r: float = float(radius.get(name, 0.0))
		if r <= 0.0 or (parts[name] as PackedByteArray).is_empty():
			continue
		var list: PackedByteArray = parts[name]
		var parent: int = PART_NAMES.find(String(PARENT[name])) + 1
		list.append_array(_attached(_ball(grid, size, label, parent, pivots[name], r), label, part, size))
		parts[name] = list
	for name: String in PART_NAMES:
		if (parts[name] as PackedByteArray).is_empty() and name != "head":
			parts.erase(name)
			pivots.erase(name)
	return {"parts": parts, "pivots": pivots, "notes": notes}


## Moves the voxels of part `from` below slice z (to_below) or from z up into part
## `to`. Returns
## {"pivot": centre of the part's cross-section at z, "radius": its half-width} or {}
## when the part has no voxels there.
static func _cut_flat(grid: PackedByteArray, size: Vector3i, label: PackedByteArray, from: int, to: int, z: int, to_below: bool) -> Dictionary:
	var sxy: int = size.x * size.y
	z = clampi(z, 1, size.z - 1)
	var ring: Array[Vector2i] = []
	for dz: int in [0, -1]:
		ring.append_array(_cells(grid, size, z + dz, label, from))
	if ring.size() < 2:
		return {}
	var c := Vector2.ZERO
	for q: Vector2i in ring:
		c += Vector2(q)
	c /= ring.size()
	var r: float = 0.0
	for q: Vector2i in ring:
		r = maxf(r, Vector2(q).distance_to(c))
	for i: int in grid.size():
		if label[i] != from:
			continue
		var below: bool = i / sxy < z
		if below == to_below:
			label[i] = to
	return {"pivot": Vector3(c.x + 0.5, c.y + 0.5, z), "radius": maxf(r * 0.85, 1.5)}


## Joint-ball radius from part `part`'s cross-section at slice z (two slices), measured
## scaled like _cut_flat's. 0 if the part has no cells there.
static func _ring_radius(grid: PackedByteArray, size: Vector3i, label: PackedByteArray, part: int, z: int) -> float:
	z = clampi(z, 1, size.z - 1)
	var ring: Array[Vector2i] = []
	for dz: int in [0, -1]:
		ring.append_array(_cells(grid, size, z + dz, label, part))
	if ring.size() < 2:
		return 0.0
	var c := Vector2.ZERO
	for q: Vector2i in ring:
		c += Vector2(q)
	c /= ring.size()
	var r: float = 0.0
	for q: Vector2i in ring:
		r = maxf(r, Vector2(q).distance_to(c))
	return maxf(r * 0.85, 1.5)


## Splits an arm (label `upper`, shoulder pivot) into upper arm, forearm and hand along
## the line from the shoulder to the fingertips. Returns {name: {"pivot", "radius"}} for
## the forearm and hand.
static func _cut_arm(grid: PackedByteArray, size: Vector3i, label: PackedByteArray, upper: int, fore: int, hand: int, shoulder: Vector3) -> Dictionary:
	var sxy: int = size.x * size.y
	var cells := PackedInt32Array()
	var far: float = 0.0
	for i: int in grid.size():
		if label[i] == upper:
			cells.append(i)
	if cells.size() < 20:
		return {}
	# Fingertips: the middle of the voxels farthest from the shoulder.
	var dists := PackedFloat32Array()
	for i: int in cells:
		var d: float = _centre(i, size).distance_to(shoulder)
		dists.append(d)
		far = maxf(far, d)
	var tip := Vector3.ZERO
	var n: int = 0
	for k: int in cells.size():
		if dists[k] >= far - 2.0:
			tip += _centre(cells[k], size)
			n += 1
	tip /= n
	var axis: Vector3 = tip - shoulder
	var length: float = axis.length()
	if length < 6.0:
		return {}
	axis /= length
	var out: Dictionary = {}
	for cut: Array in [[ELBOW_AT, fore, upper], [WRIST_AT, hand, fore]]:
		var at: float = float(cut[0]) * length
		var sum := Vector3.ZERO
		var m: int = 0
		var pts: Array[Vector3] = []
		for i: int in cells:
			var t: float = (_centre(i, size) - shoulder).dot(axis)
			if absf(t - at) <= 1.0:
				pts.append(_centre(i, size))
				sum += _centre(i, size)
				m += 1
			if t >= at and label[i] == int(cut[2]):
				label[i] = int(cut[1])
		if m == 0:
			continue
		var centre: Vector3 = sum / m
		var r: float = 0.0
		for p: Vector3 in pts:
			r = maxf(r, (p - centre - axis * (p - centre).dot(axis)).length())
		out[PART_NAMES[int(cut[1]) - 1]] = {"pivot": centre, "radius": maxf(r * 0.85, 1.5)}
	return out


static func _centre(i: int, size: Vector3i) -> Vector3:
	return Vector3(i % size.x + 0.5, (i / size.x) % size.y + 0.5, i / (size.x * size.y) + 0.5)


## Median Y of the voxels in a band of slices (the body's middle line).
static func _mid_line(grid: PackedByteArray, size: Vector3i, z0: int, z1: int) -> float:
	var lo: int = size.y
	var hi: int = -1
	var ys := PackedFloat32Array()
	for z: int in range(z0, z1):
		for c: Vector2i in _cells(grid, size, z):
			ys.append(c.y + 0.5)
			lo = mini(lo, c.y)
			hi = maxi(hi, c.y)
	if ys.is_empty():
		return size.y * 0.5
	# Arms hang on both sides, so the middle of the extent is the body's middle.
	return (lo + hi + 1) * 0.5


static func _mid_x(grid: PackedByteArray, size: Vector3i, z0: int, z1: int) -> float:
	var xs := PackedFloat32Array()
	for z: int in range(z0, z1):
		for c: Vector2i in _cells(grid, size, z):
			xs.append(c.x + 0.5)
	if xs.is_empty():
		return size.x * 0.5
	xs.sort()
	return xs[xs.size() / 2]


## Filled cells of slice z as (x, y).
static func _cells(grid: PackedByteArray, size: Vector3i, z: int, label: PackedByteArray = PackedByteArray(), only: int = -1) -> Array[Vector2i]:
	var out: Array[Vector2i] = []
	var base: int = z * size.x * size.y
	for y: int in size.y:
		for x: int in size.x:
			var i: int = base + x + size.x * y
			if grid[i] != 0 and (only < 0 or label[i] == only):
				out.append(Vector2i(x, y))
	return out


## Pieces of slice z (cells touching along an edge or corner), skipping labelled cells.
## Each piece: {"cells": Array[Vector2i], "lo": Vector2i, "hi": Vector2i, "c": Vector2}.
static func _slice_pieces(grid: PackedByteArray, size: Vector3i, z: int, label: PackedByteArray) -> Array:
	var base: int = z * size.x * size.y
	var seen := PackedByteArray()
	seen.resize(size.x * size.y)
	var pieces: Array = []
	for y0: int in size.y:
		for x0: int in size.x:
			var i0: int = x0 + size.x * y0
			if seen[i0] != 0 or grid[base + i0] == 0 or label[base + i0] != 0:
				continue
			seen[i0] = 1
			var cells: Array[Vector2i] = [Vector2i(x0, y0)]
			var head: int = 0
			while head < cells.size():
				var c: Vector2i = cells[head]
				head += 1
				for dy: int in range(-1, 2):
					for dx: int in range(-1, 2):
						var n := Vector2i(c.x + dx, c.y + dy)
						if n.x < 0 or n.y < 0 or n.x >= size.x or n.y >= size.y:
							continue
						var j: int = n.x + size.x * n.y
						if seen[j] == 0 and grid[base + j] != 0 and label[base + j] == 0:
							seen[j] = 1
							cells.append(n)
			var lo := Vector2i(size.x, size.y)
			var hi := Vector2i(-1, -1)
			var sum := Vector2.ZERO
			for c: Vector2i in cells:
				lo = Vector2i(mini(lo.x, c.x), mini(lo.y, c.y))
				hi = Vector2i(maxi(hi.x, c.x), maxi(hi.y, c.y))
				sum += Vector2(c)
			pieces.append({"cells": cells, "lo": lo, "hi": hi, "c": sum / cells.size()})
	return pieces


static func _mean2(pts: PackedVector2Array) -> Vector2:
	var s := Vector2.ZERO
	for p: Vector2 in pts:
		s += p
	return s / maxi(pts.size(), 1)


## Labels one arm and returns {"pivot", "radius"}, or {} if none comes loose.
## The armpit: the highest slice where a piece on this side is loose from the piece the
## middle line runs through, and stays loose for a while below. Returns {"z", "cells",
## "inner" (the arm's inner edge, as distance from the middle line)} or {}.
static func _armpit(grid: PackedByteArray, size: Vector3i, label: PackedByteArray, side: int, mid_y: float, head_cut: int) -> Dictionary:
	var h: int = size.z
	var top: int = mini(int(h * ARM_TOP), head_cut - 1)
	var bottom: int = int(h * ARM_BOTTOM)
	for z: int in range(top, bottom, -1):
		var arm: Array[Vector2i] = _loose_side_piece(grid, size, z, label, side, mid_y)
		if arm.size() < 4:
			continue
		# Must carry on downwards (not a shoulder pad's edge or a strand of hair).
		var ok: bool = true
		for k: int in range(1, int(h * 0.06)):
			if _loose_side_piece(grid, size, z - k, label, side, mid_y).size() < 4:
				ok = false
				break
		if ok:
			var inner: float = INF
			for c: Vector2i in arm:
				inner = minf(inner, (c.y + 0.5 - mid_y) * side)
			return {"z": z, "cells": arm, "inner": inner}
	return {}


## Labels one arm from its armpit (see _armpit) and returns {"pivot", "radius"}.
static func _find_arm(grid: PackedByteArray, size: Vector3i, label: PackedByteArray, side: int, mid_y: float, head_cut: int, part: int, pit: Dictionary) -> Dictionary:
	var h: int = size.z
	var sxy: int = size.x * size.y
	var armpit: int = pit["z"]
	var prev: Array[Vector2i] = pit["cells"]
	var inner: float = pit["inner"]
	var lo_x: int = size.x
	var hi_x: int = -1
	for c: Vector2i in prev:
		lo_x = mini(lo_x, c.x)
		hi_x = maxi(hi_x, c.x)
	var width: float = 0.0
	var lo_y: int = size.y
	var hi_y: int = -1
	for c: Vector2i in prev:
		lo_y = mini(lo_y, c.y)
		hi_y = maxi(hi_y, c.y)
	width = maxf(hi_y - lo_y + 1, hi_x - lo_x + 1)

	# 2. Shoulder: above the armpit, whatever lies outside the inner edge, all the way up
	#    to the top of the shoulder (the first slice with nothing out there). Stopping
	#    short of it left the shoulder's top on the torso, so the arm swung from below it.
	var arm_top: int = armpit
	for z: int in range(armpit + 1, head_cut):
		var any: bool = false
		for c: Vector2i in _cells(grid, size, z, label, 0):
			if (c.y + 0.5 - mid_y) * side >= inner:
				label[c.x + size.x * c.y + sxy * z] = part
				any = true
		if not any:
			break
		arm_top = z
	# 3. Down from the armpit: follow the arm's own piece. Where it meets the body or a
	#    coat, carry on as a round limb: the cells within the arm's last free radius of a
	#    line through its last free centres (it hangs at a slant), so the arm can't spread
	#    into what it touches.
	var z2: int = armpit
	var last: Array[Vector2i] = prev
	var centres: PackedVector2Array = []
	var centre_z := PackedFloat32Array()
	var radius: float = 0.0
	var axis: Array = []  # [centre at z = 0, change per slice], once merged
	var template: Array[Vector2i] = []
	while z2 >= 0 and not last.is_empty():
		var now: Array[Vector2i] = []
		var near: Dictionary = {}
		for c: Vector2i in last:
			for dy: int in range(-1, 2):
				for dx: int in range(-1, 2):
					near[c + Vector2i(dx, dy)] = true
		var merged: bool = not template.is_empty()
		var touching: Array = []
		if not merged:
			for p: Dictionary in _slice_pieces(grid, size, z2, label):
				var cells: Array[Vector2i] = p["cells"]
				for c: Vector2i in cells:
					if near.has(c):
						touching.append(p)
						break
			for p: Dictionary in touching:
				var crosses: bool = (p["lo"] as Vector2i).y <= mid_y and (p["hi"] as Vector2i).y >= mid_y
				if crosses or (p["cells"] as Array).size() > last.size() * 3 + 12:
					merged = true
		if merged:
			if template.is_empty():
				template = last
				axis = _fit_line(centres, centre_z, 10)
				if centres.size() < 2 and pit.has("axis"):
					axis = pit["axis"]
				if axis.is_empty():
					break
				var c0: Vector2 = (axis[0] as Vector2) + (axis[1] as Vector2) * (z2 + 1)
				for c: Vector2i in last:
					radius = maxf(radius, Vector2(c).distance_to(c0))
				radius += 1.0
			if z2 < arm_top - h * ARM_LENGTH or axis.is_empty():
				break
			var at: Vector2 = (axis[0] as Vector2) + (axis[1] as Vector2) * z2
			for c: Vector2i in _cells(grid, size, z2, label, 0):
				if Vector2(c).distance_to(at) <= radius:
					now.append(c)
		else:
			for p: Dictionary in touching:
				now.append_array(p["cells"] as Array[Vector2i])
			var sum := Vector2.ZERO
			for c: Vector2i in now:
				sum += Vector2(c)
			if not now.is_empty():
				centres.append(sum / now.size())
				centre_z.append(z2)
		for c: Vector2i in now:
			label[c.x + size.x * c.y + sxy * z2] = part
		last = now
		z2 -= 1

	# Pivot: the shoulder joint, in the middle of the arm, SHOULDER_JOINT_BELOW_TOP of the
	# height under the top of the shoulder (no deeper than half the arm's width).
	var pz: float = arm_top + 1.0 - minf(h * SHOULDER_JOINT_BELOW_TOP, width * 0.5)
	var band: PackedVector2Array = []
	for z: int in range(maxi(int(pz) - 1, 0), mini(int(pz) + 2, size.z)):
		for c: Vector2i in _cells(grid, size, z, label, part):
			band.append(Vector2(c))
	var m: Vector2 = _mean2(band) if not band.is_empty() else Vector2((lo_x + hi_x) * 0.5, mid_y + side * (inner + width * 0.5))
	return {"pivot": Vector3(m.x + 0.5, m.y + 0.5, pz), "radius": width * 0.55, "axis": _fit_line(centres, centre_z, 12),
		"top": arm_top, "bottom": z2 + 1}


## Unlabelled bits beside an arm that the arm-finder's round limb missed, such as a
## flared cuff or glove edge. In each slice from z_lo to z_hi, a piece that touches the
## arm, lies on its side and doesn't reach the body's middle (so it isn't the body or a
## coat around it), and is no bigger than the arm there, becomes the arm's. Such bits
## are often joined to the body by a thin bridge higher up, so the stray pass misses
## them. Returns how many voxels were claimed.
static func _claim_side_bits(grid: PackedByteArray, size: Vector3i, label: PackedByteArray, part: int, side: int, mid_y: float, z_lo: int, z_hi: int) -> int:
	var sxy: int = size.x * size.y
	var claimed: int = 0
	for z: int in range(maxi(z_lo, 0), mini(z_hi, size.z - 1) + 1):
		var arm: Array[Vector2i] = _cells(grid, size, z, label, part)
		if arm.is_empty():
			continue
		var near: Dictionary = {}
		for c: Vector2i in arm:
			for dy: int in range(-1, 2):
				for dx: int in range(-1, 2):
					near[c + Vector2i(dx, dy)] = true
		for p: Dictionary in _slice_pieces(grid, size, z, label):
			var cells: Array[Vector2i] = p["cells"]
			var lo: Vector2i = p["lo"]
			var hi: Vector2i = p["hi"]
			if (lo.y <= mid_y and hi.y >= mid_y) or cells.size() > arm.size():
				continue
			if ((lo.y + hi.y + 1) * 0.5 - mid_y) * side <= 0.0:
				continue
			var touches: bool = false
			for c: Vector2i in cells:
				if near.has(c):
					touches = true
					break
			if not touches:
				continue
			for c: Vector2i in cells:
				label[c.x + size.x * c.y + sxy * z] = part
			claimed += cells.size()
	return claimed


## Least-squares line through the last n points: [value at z = 0, change per unit z],
## or [] with fewer than two points.
static func _fit_line(pts: PackedVector2Array, zs: PackedFloat32Array, n: int) -> Array:
	var k: int = mini(n, pts.size())
	if k < 2:
		return [] if k == 0 else [pts[pts.size() - 1], Vector2.ZERO]
	var mz: float = 0.0
	var mp := Vector2.ZERO
	for i: int in range(pts.size() - k, pts.size()):
		mz += zs[i]
		mp += pts[i]
	mz /= k
	mp /= k
	var szz: float = 0.0
	var szp := Vector2.ZERO
	for i: int in range(pts.size() - k, pts.size()):
		szz += (zs[i] - mz) * (zs[i] - mz)
		szp += (pts[i] - mp) * (zs[i] - mz)
	var slope: Vector2 = szp / szz if szz > 0.0 else Vector2.ZERO
	return [mp - slope * mz, slope]


## The biggest piece of slice z that lies wholly on one side of the middle line and is
## not the piece the middle line runs through.
static func _loose_side_piece(grid: PackedByteArray, size: Vector3i, z: int, label: PackedByteArray, side: int, mid_y: float) -> Array[Vector2i]:
	var best: Array[Vector2i] = []
	for p: Dictionary in _slice_pieces(grid, size, z, label):
		var lo: Vector2i = p["lo"]
		var hi: Vector2i = p["hi"]
		var on_side: bool = (lo.y + 0.5 - mid_y) * side > 0.0 and (hi.y + 0.5 - mid_y) * side > 0.0
		var cells: Array[Vector2i] = p["cells"]
		if on_side and cells.size() > best.size():
			best = cells
	return best


## Labels both legs. Returns {"pivot_l", "pivot_r", "hip_z", "radius", "join", "crotch"} or {}.
static func _find_legs(grid: PackedByteArray, size: Vector3i, label: PackedByteArray, mid_y: float) -> Dictionary:
	var h: int = size.z
	var sxy: int = size.x * size.y
	# Going down from the waist: the first slice with nothing across the middle line is
	# the gap between the legs; the join is just above it. (Feet that touch lower down
	# don't count.)
	var join: int = -1
	for z: int in range(int(h * 0.65), 0, -1):
		var crossed: bool = false
		for p: Dictionary in _slice_pieces(grid, size, z, label):
			if _crosses(p, mid_y):
				crossed = true
				break
		if not crossed:
			join = z + 1
			break
	if join < 0:
		join = int(h * CROTCH_MIN)
	var crotch: int = clampi(join, int(h * CROTCH_MIN), int(h * CROTCH_MAX))
	var hip_z: float = crotch + h * HIP_ABOVE_CROTCH
	var sums: Dictionary = {LEG_L: Vector2.ZERO, LEG_R: Vector2.ZERO}
	var counts: Dictionary = {LEG_L: 0, LEG_R: 0}
	var widest: float = 0.0
	for z: int in range(0, crotch):
		for p: Dictionary in _slice_pieces(grid, size, z, label):
			var by_cell: bool = _crosses(p, mid_y)
			var leg: int = LEG_L if (p["c"] as Vector2).y + 0.5 > mid_y else LEG_R
			var cells: Array[Vector2i] = p["cells"]
			for c: Vector2i in cells:
				if by_cell:
					leg = LEG_L if c.y + 0.5 > mid_y else LEG_R
				label[c.x + size.x * c.y + sxy * z] = leg
				if z >= crotch - 3:
					sums[leg] += Vector2(c)
					counts[leg] += 1
	if int(counts[LEG_L]) == 0 or int(counts[LEG_R]) == 0:
		return {}
	var ml: Vector2 = sums[LEG_L] / float(counts[LEG_L])
	var mr: Vector2 = sums[LEG_R] / float(counts[LEG_R])
	# Hip pivots sit over the middle of each thigh top; the joint ball spans the thigh.
	widest = maxf(absf(ml.y - mr.y), 2.0)
	return {
		"pivot_l": Vector3(ml.x + 0.5, ml.y + 0.5, hip_z), "pivot_r": Vector3(mr.x + 0.5, mr.y + 0.5, hip_z),
		"hip_z": hip_z, "radius": widest * 0.5, "join": join, "crotch": crotch,
	}


## A part must be one piece, or bits of it are left hanging in the air when the limb
## next to it swings (a cuff edge labelled torso, a strip of coat labelled arm). Every
## piece of a part except its biggest goes to the part it touches most.
static func _adopt_strays(grid: PackedByteArray, size: Vector3i, label: PackedByteArray) -> void:
	var seen := PackedByteArray()
	seen.resize(grid.size())
	for part: int in range(1, PART_NAMES.size() + 1):
		if part == HEAD:
			continue
		var pieces: Array = []
		for i0: int in grid.size():
			if label[i0] != part or seen[i0] != 0:
				continue
			seen[i0] = 1
			var piece := PackedInt32Array([i0])
			var head: int = 0
			while head < piece.size():
				var i: int = piece[head]
				head += 1
				for j: int in _around(i, size):
					if label[j] == part and seen[j] == 0:
						seen[j] = 1
						piece.append(j)
			pieces.append(piece)
		if pieces.size() < 2:
			continue
		pieces.sort_custom(func(a: PackedInt32Array, b: PackedInt32Array) -> bool: return a.size() > b.size())
		for k: int in range(1, pieces.size()):
			var piece: PackedInt32Array = pieces[k]
			var votes: Dictionary = {}
			for i: int in piece:
				for j: int in _around(i, size):
					var l: int = label[j]
					if l != 0 and l != part and l != HEAD:
						votes[l] = int(votes.get(l, 0)) + 1
			var best: int = 0
			for l: int in votes:
				if best == 0 or int(votes[l]) > int(votes[best]):
					best = l
			if best != 0:
				for i: int in piece:
					label[i] = best
					seen[i] = 0


## The up to 26 cells around cell i.
static func _around(i: int, size: Vector3i) -> PackedInt32Array:
	var sxy: int = size.x * size.y
	var x: int = i % size.x
	var y: int = (i / size.x) % size.y
	var z: int = i / sxy
	var out := PackedInt32Array()
	for dz: int in range(-1, 2):
		if z + dz < 0 or z + dz >= size.z:
			continue
		for dy: int in range(-1, 2):
			if y + dy < 0 or y + dy >= size.y:
				continue
			for dx: int in range(-1, 2):
				if (dx == 0 and dy == 0 and dz == 0) or x + dx < 0 or x + dx >= size.x:
					continue
				out.append(i + dx + size.x * dy + sxy * dz)
	return out


## Keeps the ball voxels that join up with the part (directly or through other kept
## ones), so no copy can float loose when the part turns.
static func _attached(ball: PackedByteArray, label: PackedByteArray, part: int, size: Vector3i) -> PackedByteArray:
	var sxy: int = size.x * size.y
	var at: Dictionary = {}
	for v: int in ball.size() / 4:
		at[ball[v * 4] + size.x * ball[v * 4 + 1] + sxy * ball[v * 4 + 2]] = v
	var keep: Dictionary = {}
	var queue := PackedInt32Array()
	for i: int in at:
		for j: int in _around(i, size):
			if label[j] == part:
				keep[i] = true
				queue.append(i)
				break
	var head: int = 0
	while head < queue.size():
		var i: int = queue[head]
		head += 1
		for j: int in _around(i, size):
			if at.has(j) and not keep.has(j):
				keep[j] = true
				queue.append(j)
	var out := PackedByteArray()
	for i: int in keep:
		var v: int = at[i]
		out.append_array([ball[v * 4], ball[v * 4 + 1], ball[v * 4 + 2], ball[v * 4 + 3]])
	return out


static func _crosses(p: Dictionary, mid_y: float) -> bool:
	return (p["lo"] as Vector2i).y + 0.5 < mid_y - 0.5 and (p["hi"] as Vector2i).y + 0.5 > mid_y + 0.5


## Hidden voxels (model on all six faces) of the parent part within r of the pivot, as
## x, y, z, colour bytes. Only the parent's: the gap a swinging part opens is in its
## parent, and anything else nearby (the hip a hand rests on) would swing along.
static func _ball(grid: PackedByteArray, size: Vector3i, label: PackedByteArray, parent: int, pivot: Vector3, r: float) -> PackedByteArray:
	var out := PackedByteArray()
	var sxy: int = size.x * size.y
	var lo := Vector3i(maxi(int(pivot.x - r), 1), maxi(int(pivot.y - r), 1), maxi(int(pivot.z - r), 1))
	var hi := Vector3i(mini(int(pivot.x + r), size.x - 2), mini(int(pivot.y + r), size.y - 2), mini(int(pivot.z + r), size.z - 2))
	for z: int in range(lo.z, hi.z + 1):
		for y: int in range(lo.y, hi.y + 1):
			for x: int in range(lo.x, hi.x + 1):
				var i: int = x + size.x * y + sxy * z
				if grid[i] == 0 or label[i] != parent:
					continue
				if Vector3(x + 0.5, y + 0.5, z + 0.5).distance_to(pivot) > r:
					continue
				if grid[i - 1] == 0 or grid[i + 1] == 0 or grid[i - size.x] == 0 or grid[i + size.x] == 0 or grid[i - sxy] == 0 or grid[i + sxy] == 0:
					continue
				out.append_array([x, y, z, grid[i]])
	return out
