extends RefCounted
## Animation lint: checks every frame of a tools/clip.gd run for poses that look broken,
## so they get caught before a review. Turn it on with `lint=1` (tools/clip.sh lint=1 ...,
## or tools/lint_all.sh for every move). Limits: data/animation/anim_lint_limits.tres.
##
## Checks (both fighters, every frame):
## - hinge:     elbows and knees bending backwards, folding too far or bending sideways
## - overshoot: a part's spring swinging past the pose it was heading for
## - slide:     a planted foot moving along the ground (skids and dashes excluded)
## - sink:      a sole going through the floor
## - cross:     feet crossed over, or side by side too close
## - lift:      a foot that holds the body up leaving the ground during a move
## - clip:      one fighter's voxels inside the other's
## - self_clip: a hand, forearm, shin or foot inside its own body
## - filler:    a part's hidden joint filler (copied from its parent) showing outside it
## - lean:      the chest leaning too far forward, back or sideways; the neck bent too far
## - contact:   where the striking limb lands against the move's hit_zones tag (CLAUDE.md)
##
## It also films a 3/4 view (q########.jpg beside the side-view frames) and writes
## lint.json: the findings, and where each joint is on screen in both views every frame,
## for tools/anim_report.py.

const LIMITS_PATH: String = "res://data/animation/anim_lint_limits.tres"
const QUARTER_SIZE: Vector2i = Vector2i(720, 720)
## Degrees the 3/4 camera turns from the side view, toward the attacker's front, and how
## much further back it stands (both fighters stay in frame).
const QUARTER_ANGLE: float = -45.0
const QUARTER_BACK: float = 1.15
const HINGES: Array = [
	# [name, upper, lower, end, kind]
	["elbow_l", "arm_l", "forearm_l", "hand_l", "elbow"],
	["elbow_r", "arm_r", "forearm_r", "hand_r", "elbow"],
	["knee_l", "leg_l", "shin_l", "foot_l", "knee"],
	["knee_r", "leg_r", "shin_r", "foot_r", "knee"],
]
## Natural fold direction of each hinge in the upper part's frame: a knee folds the shin
## back, an elbow folds the forearm forward (models face -Z). Measured as the sign of the
## bend about the upper part's +X axis.
const FOLD_SIGN: Dictionary = {"elbow": 1.0, "knee": -1.0}
const LIMBS: PackedStringArray = ["hand_l", "hand_r", "forearm_l", "forearm_r", "shin_l", "shin_r", "foot_l", "foot_r"]
## Parts a limb is never tested against for self clipping (its own chain, and parts that
## always touch it).
const SELF_SKIP: Dictionary = {
	"hand_l": ["forearm_l", "arm_l"], "hand_r": ["forearm_r", "arm_r"],
	"forearm_l": ["hand_l", "arm_l", "torso"], "forearm_r": ["hand_r", "arm_r", "torso"],
	"shin_l": ["leg_l", "foot_l", "hips"], "shin_r": ["leg_r", "foot_r", "hips"],
	"foot_l": ["shin_l", "leg_l"], "foot_r": ["shin_r", "leg_r"],
}
## Moves whose right leg leaves the ground on purpose.
const LEG_MOVES: PackedStringArray = ["knee", "dash_heavy", "front_kick", "low_kick"]
## A filler voxel within this many cells (3 cm each) of the body is bridging a joint, which
## is what fillers are for; further out it is sticking out (the ankle bug).
const FILLER_SLACK: int = 2
## The joint at the top of each part, for findings in plain words.
const JOINT_WORD: Dictionary = {
	"torso": "waist", "head": "neck", "arm_l": "left shoulder", "arm_r": "right shoulder",
	"forearm_l": "left elbow", "forearm_r": "right elbow", "hand_l": "left wrist", "hand_r": "right wrist",
	"leg_l": "left hip", "leg_r": "right hip", "shin_l": "left knee", "shin_r": "right knee",
	"foot_l": "left ankle", "foot_r": "right ankle",
}
const NEIGHBOURS: Array = [Vector3i(1, 0, 0), Vector3i(-1, 0, 0), Vector3i(0, 1, 0),
	Vector3i(0, -1, 0), Vector3i(0, 0, 1), Vector3i(0, 0, -1)]

var clip: Object
var limits: AnimLintLimits
var out_dir: String = ""
var fighters: Array = []
var ready: bool = false
var events: Array = []
var screen: Array = []      # per frame: {who: {part: [sx, sy, qx, qy]}}
var contacts: Array = []
var foot_log: Array = []    # per frame: {who: [left x, z, sole height, right x, z, sole height, pivot x]}
var quarter_vp: SubViewport
var quarter_cam: Camera3D
var _hits_seen: int = 0
var _hits_move: int = 0
var _move_seen: int = -1
var _last_probe: Dictionary = {}
var _last_frame: int = -1
## lint_mark=1: red cubes on every voxel a check flags (filler showing, clipping), to
## see exactly what it means.
var marks: MultiMeshInstance3D = null
var _mark_pts: PackedVector3Array = []
var _clip_pts: PackedVector3Array = []


func _init(recorder: Object) -> void:
	clip = recorder
	limits = load(LIMITS_PATH) as AnimLintLimits
	if limits == null:
		limits = AnimLintLimits.new()
	out_dir = str(clip.opts.get("out", "user://clip"))
	quarter_vp = SubViewport.new()
	quarter_vp.size = QUARTER_SIZE
	quarter_vp.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	quarter_cam = Camera3D.new()
	quarter_cam.fov = 40
	quarter_vp.add_child(quarter_cam)
	(clip.root as Window).add_child(quarter_vp)
	quarter_cam.current = true
	if str(clip.opts.get("lint_mark", "0")) == "1":
		marks = MultiMeshInstance3D.new()
		var mm := MultiMesh.new()
		mm.transform_format = MultiMesh.TRANSFORM_3D
		var box := BoxMesh.new()
		box.size = Vector3.ONE * 0.032
		var mat := StandardMaterial3D.new()
		mat.albedo_color = Color(1, 0, 0)
		mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		box.material = mat
		mm.mesh = box
		marks.multimesh = mm
		(clip.world as Node3D).add_child(marks)


# --- Setup ----------------------------------------------------------------------------

func _setup() -> void:
	for side: Array in [["a", clip.a_model, clip.a_anim, clip.a_pivot], ["b", clip.b_model, clip.b_anim, clip.b_pivot]]:
		var model: CharacterModel = side[1]
		var f: Dictionary = {"who": side[0], "id": model.model_id, "model": model, "anim": side[2],
			"pivot": side[3], "parts": {}, "feet": {}, "spring": {}}
		var info: Dictionary = CharacterModel.model_parts_info(model.loaded_path)
		var size: float = CharacterModel.model_voxel_size(model.loaded_path, model.voxel_size)
		f["cell"] = size
		var files: Dictionary = {}
		for part: String in CharacterModel.PART_NODES:
			var node: Node3D = model.get_part(part)
			if node == null:
				continue
			var meshes: Array = []
			for child: Node in node.get_children():
				if not (child is MeshInstance3D) or (child.name != "Mesh" and child.name != "Fist"):
					continue
				var path: String = ""
				var vsize: float = size
				if child.name == "Fist":
					path = str((info.get(part, {}) as Dictionary).get("fist", ""))
				elif (info.get(part, {}) as Dictionary).has("path"):
					path = str(info[part]["path"])
				elif part == "head":
					var hi: Dictionary = CharacterModel.model_head_info(model.loaded_path)
					if not hi.is_empty():
						path = str(hi["path"])
						vsize = float(hi["voxel_size"])
				if path == "":
					continue
				var vox: Dictionary = VoxLoader.read_vox(path)
				if vox.is_empty():
					continue
				var m: Dictionary = _mesh_cells(vox, vsize, size)
				m["mi"] = child
				meshes.append(m)
				if child.name == "Mesh" and vsize == size:
					files[part] = vox
			if meshes.is_empty():
				continue
			f.parts[part] = {"node": node, "meshes": meshes, "fill": []}
		_find_fillers(f, files, size)
		fighters.append(f)
	ready = true


## Voxel centres of one part's file in its mesh's local space: cells (Vector3i at the
## body's voxel size -> true), surface points (one per cell) and their local bounds.
func _mesh_cells(vox: Dictionary, vsize: float, cell: float) -> Dictionary:
	var msize: Vector3i = vox["size"]
	var centre := Vector3(msize.x * 0.5, msize.y * 0.5, 0.0)
	var src: PackedByteArray = vox["voxels"]
	var own: Dictionary = {}
	for i: int in src.size() / 4:
		own[Vector3i(src[i * 4], src[i * 4 + 1], src[i * 4 + 2])] = true
	var cells: Dictionary = {}
	var surf_cells: Dictionary = {}
	var lo := Vector3(INF, INF, INF)
	var hi := Vector3(-INF, -INF, -INF)
	for v: Vector3i in own:
		var p: Vector3 = VoxLoader._to_godot(Vector3(v) + Vector3(0.5, 0.5, 0.5) - centre) * vsize
		var k := Vector3i((p / cell).floor())
		cells[k] = true
		lo = lo.min(p)
		hi = hi.max(p)
		for n: Vector3i in NEIGHBOURS:
			if not own.has(v + n):
				surf_cells[k] = p
				break
	var surf := PackedVector3Array()
	for k: Vector3i in surf_cells:
		surf.append(surf_cells[k])
	return {"cells": cells, "near": _dilate(cells, FILLER_SLACK), "surf": surf, "aabb": AABB(lo, hi - lo).grow(cell * (FILLER_SLACK + 1))}


## Cells within `r` cells of any of these (a ball).
static func _dilate(cells: Dictionary, r: int) -> Dictionary:
	var ball: Array = []
	for x: int in range(-r, r + 1):
		for y: int in range(-r, r + 1):
			for z: int in range(-r, r + 1):
				if x * x + y * y + z * z <= r * r + 1:
					ball.append(Vector3i(x, y, z))
	var out: Dictionary = {}
	for k: Vector3i in cells:
		for o: Vector3i in ball:
			out[k + o] = true
	return out


## Joint filler: the voxels a part copied from its parent's hidden inside (VoxelParts
## joint balls). At rest they lie inside the parent, so they are the part's voxels that
## share a cell with the parent's own. Keeps those with a face open to the outside, and
## the points just past the open faces.
func _find_fillers(f: Dictionary, files: Dictionary, size: float) -> void:
	for part: String in files:
		var parent: String = String(VoxelParts.PARENT.get(part, ""))
		if parent == "" or not files.has(parent) or not f.parts.has(part):
			continue
		var pv: Dictionary = {}
		var src_p: PackedByteArray = (files[parent] as Dictionary)["voxels"]
		for i: int in src_p.size() / 4:
			pv[Vector3i(src_p[i * 4], src_p[i * 4 + 1], src_p[i * 4 + 2])] = true
		var vox: Dictionary = files[part]
		var own: Dictionary = {}
		var src: PackedByteArray = vox["voxels"]
		for i: int in src.size() / 4:
			own[Vector3i(src[i * 4], src[i * 4 + 1], src[i * 4 + 2])] = true
		var msize: Vector3i = vox["size"]
		var centre := Vector3(msize.x * 0.5, msize.y * 0.5, 0.0)
		var fill: Array = []
		for v: Vector3i in own:
			if not pv.has(v):
				continue
			var open: PackedVector3Array = []
			for n: Vector3i in NEIGHBOURS:
				if not own.has(v + n):
					open.append(VoxLoader._to_godot(Vector3(v + n) + Vector3(0.5, 0.5, 0.5) - centre) * size)
			if open.is_empty():
				continue
			fill.append([VoxLoader._to_godot(Vector3(v) + Vector3(0.5, 0.5, 0.5) - centre) * size, open])
		# The part's own voxels without the copies: a filler next to them is the joint
		# being bridged (what fillers are for), not filler sticking out.
		var core: Dictionary = {}
		for v: Vector3i in own:
			if not pv.has(v):
				core[Vector3i((VoxLoader._to_godot(Vector3(v) + Vector3(0.5, 0.5, 0.5) - centre) * size / size).floor())] = true
		f.parts[part]["fill"] = fill
		f.parts[part]["core"] = _dilate(core, FILLER_SLACK)


# --- Every frame ----------------------------------------------------------------------

## Called at the start of the recorder's frame: the pose on screen is the last frame's.
func sample(clip_frame: int) -> void:
	var f: int = clip_frame - 1
	if clip_frame == 2 and not ready:
		_setup()
	_place_quarter_cam()
	if f >= 0 and f != _last_frame:
		_last_frame = f
		var img: Image = quarter_vp.get_texture().get_image()
		if img != null and not img.is_empty():
			img.save_jpg(out_dir.path_join("q%08d.jpg" % f), 0.88)
	if not ready or f < 2:
		return
	while screen.size() < f:
		screen.append({})
	var sf: Dictionary = {}
	var phase: String = str((clip.phases as Array)[f]) if f < (clip.phases as Array).size() else ""
	for fi: Dictionary in fighters:
		sf[fi.who] = _project(fi)
		_check_hinges(fi, f)
		_check_overshoot(fi, f)
		_check_feet(fi, f, phase)
		_check_lean(fi, f)
		_check_self_clip(fi, f)
		_check_filler(fi, f)
	screen.append(sf)
	_check_clip(f)
	_check_contact(f)
	if marks != null:
		marks.multimesh.instance_count = _mark_pts.size()
		for i: int in _mark_pts.size():
			marks.multimesh.set_instance_transform(i, Transform3D(Basis(), _mark_pts[i]))
		_mark_pts.clear()


func _place_quarter_cam() -> void:
	var cam: Camera3D = clip.cam
	if cam == null:
		return
	var mid: Vector3 = clip.cam_mid
	var off: Vector3 = cam.position - mid
	off = off.rotated(Vector3.UP, deg_to_rad(QUARTER_ANGLE))
	quarter_cam.position = mid + off * QUARTER_BACK
	quarter_cam.look_at(mid + Vector3(0, 1.0, 0), Vector3.UP)


func _project(fi: Dictionary) -> Dictionary:
	var out: Dictionary = {}
	var cam: Camera3D = clip.cam
	for part: String in fi.parts:
		var node: Node3D = fi.parts[part].node
		var p: Vector3 = _part_centre(fi, part)
		var a: Vector2 = cam.unproject_position(p)
		var q: Vector2 = quarter_cam.unproject_position(p)
		var j: Vector2 = cam.unproject_position(node.global_position)
		var jq: Vector2 = quarter_cam.unproject_position(node.global_position)
		out[part] = [snappedf(a.x, 0.1), snappedf(a.y, 0.1), snappedf(q.x, 0.1), snappedf(q.y, 0.1),
			snappedf(j.x, 0.1), snappedf(j.y, 0.1), snappedf(jq.x, 0.1), snappedf(jq.y, 0.1)]
	return out


## The middle of a part's voxels in world space.
func _part_centre(fi: Dictionary, part: String) -> Vector3:
	var m: Dictionary = _visible_mesh(fi.parts[part])
	var mi: MeshInstance3D = m.mi
	return mi.global_transform * (m.aabb as AABB).get_center()


func _visible_mesh(p: Dictionary) -> Dictionary:
	for m: Dictionary in p.meshes:
		if (m.mi as MeshInstance3D).is_visible_in_tree():
			return m
	return p.meshes[0]


func _flag(check: String, fi: Dictionary, part: String, f: int, value: float, limit: float, note: String = "") -> void:
	events.append({"check": check, "who": fi.who, "id": fi.id, "part": part, "frame": f,
		"value": snappedf(value, 0.001), "limit": limit, "note": note})


# --- Elbows and knees -----------------------------------------------------------------

## A hinge's bend in its upper part's frame: x = the fold about the upper part's +X axis
## (signed, degrees), y = how far the lower part leaves that plane (sideways, degrees).
## `lower_pos` is the lower part's joint in the upper's space, `lower_basis` its turn,
## `end_pos` the joint below it in the lower part's space.
static func hinge_angles(lower_pos: Vector3, lower_basis: Basis, end_pos: Vector3) -> Vector2:
	var u: Vector3 = lower_pos.normalized()
	var l: Vector3 = (lower_basis * end_pos).normalized()
	var n: Vector3 = (Vector3.RIGHT - u * u.dot(Vector3.RIGHT)).normalized()
	var side: float = rad_to_deg(asin(clampf(l.dot(n), -1.0, 1.0)))
	var lp: Vector3 = (l - n * l.dot(n)).normalized()
	return Vector2(rad_to_deg(atan2(u.cross(lp).dot(n), u.dot(lp))), side)


func _check_hinges(fi: Dictionary, f: int) -> void:
	for h: Array in HINGES:
		if not (fi.parts.has(h[1]) and fi.parts.has(h[2]) and fi.parts.has(h[3])):
			continue
		var lower: Node3D = fi.parts[h[2]].node
		var end: Node3D = fi.parts[h[3]].node
		if lower.get_parent() != fi.parts[h[1]].node or end.get_parent() != lower:
			continue
		var a: Vector2 = hinge_angles(lower.position, lower.transform.basis, end.position)
		var fold: float = a.x * float(FOLD_SIGN[h[4]])
		var side: float = a.y
		var elbow: bool = h[4] == "elbow"
		var hyper: float = limits.elbow_hyperextend if elbow else limits.knee_hyperextend
		var max_flex: float = limits.elbow_max_flex if elbow else limits.knee_max_flex
		var side_lim: float = limits.elbow_sideways if elbow else limits.knee_sideways
		if fold < -hyper:
			_flag("hinge", fi, h[2], f, -fold, hyper, "%s bends backwards" % h[0].replace("_", " "))
		elif fold > max_flex:
			_flag("hinge", fi, h[2], f, fold, max_flex, "%s folds too far" % h[0].replace("_", " "))
		if absf(side) > side_lim:
			_flag("hinge", fi, h[2], f, absf(side), side_lim, "%s bends sideways" % h[0].replace("_", " "))


# --- Spring overshoot -----------------------------------------------------------------

func _check_overshoot(fi: Dictionary, f: int) -> void:
	var anim: RigAnimator = fi.anim
	var cur: Dictionary = anim.get("_cur")
	var target: Dictionary = anim.get("_target")
	var st: Dictionary = fi.spring
	for part: String in cur:
		if part in RigAnimator.LEGS or not target.has(part):
			continue
		var c: Vector3 = cur[part]
		var g: Vector3 = target[part]
		for ax: int in 3:
			var key: String = "%s%d" % [part, ax]
			var s: Dictionary = st.get(key, {"sign": 0.0, "g": g[ax]})
			if absf(g[ax] - float(s.g)) > limits.overshoot_target_jump:
				s.sign = 0.0
			var d: float = g[ax] - c[ax]
			if s.sign == 0.0:
				if absf(d) > 3.0:
					s.sign = signf(d)
			elif signf(d) == -float(s.sign) and absf(d) > limits.overshoot:
				_flag("overshoot", fi, part, f, absf(d), limits.overshoot, "%s swings past its pose" % JOINT_WORD.get(part, part))
			s.g = g[ax]
			st[key] = s


# --- Feet -----------------------------------------------------------------------------

func _check_feet(fi: Dictionary, f: int, phase: String) -> void:
	var anim: RigAnimator = fi.anim
	var pivot: Node3D = fi.pivot
	var model: CharacterModel = fi.model
	var ground: float = pivot.global_position.y
	var airborne: bool = bool(anim.get("_airborne")) or (fi.who == "b" and (float(clip.b_y) > 0.01 or int(clip.b_down) > 0))
	var skidding: bool = bool(anim.get("_stunned")) or float(anim.get("_dash_t")) >= 0.0 or phase.begins_with("dash")
	var kind: String = _current_kind()
	var free_legs: PackedStringArray = anim.get("_track_free")
	var feet: Dictionary = {}
	for side: String in ["l", "r"]:
		var key: String = "foot_" + side
		if not fi.parts.has(key):
			continue
		var m: Dictionary = _visible_mesh(fi.parts[key])
		var xf: Transform3D = (m.mi as MeshInstance3D).global_transform
		var sole: float = INF
		var pts: PackedVector3Array = m.surf
		var world: PackedVector3Array = []
		world.resize(pts.size())
		for i: int in pts.size():
			world[i] = xf * pts[i]
			sole = minf(sole, world[i].y)
		var patch := Vector3.ZERO
		var np: int = 0
		for w: Vector3 in world:
			if w.y < sole + 0.02:
				patch += w
				np += 1
		patch /= maxf(np, 1)
		var h: float = sole - ground
		var down: bool = h < limits.foot_contact_height
		feet[side] = {"h": h, "down": down, "at": (fi.parts[key].node as Node3D).global_position}
		_log_foot(fi.who, f, side, patch, h, pivot.global_position.x)
		var st: Dictionary = fi.feet.get(side, {"down": false, "from": patch, "base": -1.0})
		if f == 4:
			st.base = 1.0 if down else 0.0
		# Slide: a planted foot's contact patch moving along the ground.
		if down and st.down and not skidding and not airborne:
			var moved: float = Vector2(patch.x - st.from.x, patch.z - st.from.z).length()
			if moved > limits.foot_slide:
				_flag("slide", fi, key, f, moved, limits.foot_slide, "%s foot slides while planted" % _side_word(side))
		if not down or skidding or airborne or not st.down:
			st.from = patch
		st.down = down
		# Sink: the sole below the floor.
		if not airborne and -h > limits.foot_sink:
			_flag("sink", fi, key, f, -h, limits.foot_sink, "%s foot goes through the floor" % _side_word(side))
		# Lift: a foot that was holding the body up leaves the ground mid-move.
		var in_move: bool = phase.begins_with("startup") or phase == "active" or phase == "hitstop" or phase == "recovery"
		var leg_free: bool = side in free_legs or (fi.who == "a" and side == "r" and kind in LEG_MOVES)
		# A body travelling (a lunge) steps: lifting a foot is right then.
		var stepping: bool = int(fi.get("step_left", 0)) > 0
		if float(st.base) > 0.5 and in_move and not airborne and not skidding and not leg_free and not stepping and h > limits.support_lift:
			_flag("lift", fi, key, f, h, limits.support_lift, "%s support foot lifts" % _side_word(side))
		fi.feet[side] = st
	var moved: float = Vector2(pivot.global_position.x, pivot.global_position.z).distance_to(
		Vector2(float(fi.get("last_x", pivot.global_position.x)), float(fi.get("last_z", pivot.global_position.z))))
	# Travelling, and for a few frames after (the foot comes down after the body stops).
	fi["step_left"] = 10 if moved > 0.004 else maxi(int(fi.get("step_left", 0)) - 1, 0)
	fi["last_x"] = pivot.global_position.x
	fi["last_z"] = pivot.global_position.z
	# Cross: left foot on the right of the right foot, or both down and side by side.
	if feet.has("l") and feet.has("r") and not airborne:
		var right: Vector3 = model.global_basis.x.normalized()
		var fwd: Vector3 = -model.global_basis.z.normalized()
		var dl: Vector3 = feet.l.at - pivot.global_position
		var dr: Vector3 = feet.r.at - pivot.global_position
		var width: float = dr.dot(right) - dl.dot(right)
		var depth: float = absf((dl - dr).dot(fwd))
		if depth < limits.feet_cross_depth:
			if width < 0.0:
				_flag("cross", fi, "foot_l", f, -width, 0.0, "feet cross over")
			elif feet.l.down and feet.r.down and width < limits.feet_min_width:
				_flag("cross", fi, "foot_l", f, width, limits.feet_min_width, "feet too close side by side")


func _log_foot(who: String, f: int, side: String, at: Vector3, h: float, px: float) -> void:
	while foot_log.size() <= f:
		foot_log.append({})
	var row: Array = (foot_log[f] as Dictionary).get(who, [0.0, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0])
	var i: int = 0 if side == "l" else 3
	row[i] = snappedf(at.x, 0.001)
	row[i + 1] = snappedf(at.z, 0.001)
	row[i + 2] = snappedf(h, 0.001)
	row[6] = snappedf(px, 0.001)
	foot_log[f][who] = row


func _side_word(side: String) -> String:
	return "left" if side == "l" else "right"


func _current_kind() -> String:
	var cur: int = int(clip.current)
	var chain: Array = clip.chain
	if cur < 0 or cur >= chain.size():
		return ""
	return str((chain[cur] as Dictionary).kind)


# --- Body lean ------------------------------------------------------------------------

func _check_lean(fi: Dictionary, f: int) -> void:
	if not fi.parts.has("torso"):
		return
	var model: CharacterModel = fi.model
	var torso: Node3D = fi.parts.torso.node
	var up: Vector3 = model.global_basis.inverse() * torso.global_basis.y
	var fwd_lean: float = rad_to_deg(atan2(-up.z, up.y))
	var side_lean: float = rad_to_deg(atan2(up.x, up.y))
	if fwd_lean > limits.lean_forward:
		_flag("lean", fi, "torso", f, fwd_lean, limits.lean_forward, "chest leans forward")
	elif -fwd_lean > limits.lean_back:
		_flag("lean", fi, "torso", f, -fwd_lean, limits.lean_back, "chest leans back")
	if absf(side_lean) > limits.lean_side:
		_flag("lean", fi, "torso", f, absf(side_lean), limits.lean_side, "chest leans sideways")
	if fi.parts.has("head"):
		var head: Node3D = fi.parts.head.node
		var hy: Vector3 = (torso.global_basis.inverse() * head.global_basis.y).normalized()
		var bend: float = rad_to_deg(acos(clampf(hy.y, -1.0, 1.0)))
		if bend > limits.neck_bend:
			_flag("lean", fi, "head", f, bend, limits.neck_bend, "neck bent too far")


# --- Clipping -------------------------------------------------------------------------

## Surface points of part `pa` (of fighter `fa`) inside part `pb` (of fighter `fb`).
func _inside_count(fa: Dictionary, pa: String, fb: Dictionary, pb: String) -> int:
	var ma: Dictionary = _visible_mesh(fa.parts[pa])
	var mb: Dictionary = _visible_mesh(fb.parts[pb])
	var xa: Transform3D = (ma.mi as MeshInstance3D).global_transform
	var xb: Transform3D = (mb.mi as MeshInstance3D).global_transform
	if not (xa * (ma.aabb as AABB)).intersects(xb * (mb.aabb as AABB)):
		return 0
	var to_b: Transform3D = xb.affine_inverse() * xa
	var cells: Dictionary = mb.cells
	var cell: float = float(fb.cell)
	var n: int = 0
	for p: Vector3 in (ma.surf as PackedVector3Array):
		if cells.has(Vector3i(((to_b * p) / cell).floor())):
			n += 1
			if marks != null:
				_clip_pts.append(xa * p)
	return n


func _check_clip(f: int) -> void:
	if fighters.size() < 2:
		return
	var fa: Dictionary = fighters[0]
	var fb: Dictionary = fighters[1]
	if (fa.pivot as Node3D).global_position.distance_to((fb.pivot as Node3D).global_position) > 2.5:
		return
	var total: int = 0
	_clip_pts.clear()
	var worst: Array = ["", "", 0]
	for pa: String in fa.parts:
		for pb: String in fb.parts:
			var n: int = _inside_count(fa, pa, fb, pb) + _inside_count(fb, pb, fa, pa)
			total += n
			if n > int(worst[2]):
				worst = [pa, pb, n]
	if total > limits.clip_voxels:
		_mark_pts.append_array(_clip_pts)
		_flag("clip", fa, str(worst[0]), f, float(total), float(limits.clip_voxels),
			"%s's %s inside %s's %s" % [fa.id, str(worst[0]).replace("_", " "), fb.id, str(worst[1]).replace("_", " ")])
		events[-1]["other_part"] = worst[1]


func _check_self_clip(fi: Dictionary, f: int) -> void:
	for limb: String in LIMBS:
		if not fi.parts.has(limb):
			continue
		var skip: Array = SELF_SKIP.get(limb, [])
		for other: String in fi.parts:
			if other == limb or other in skip:
				continue
			# Same-side chain parts hang off each other; the other side's are fair game.
			if other.ends_with(limb.right(2)) and other in ["arm_l", "arm_r", "leg_l", "leg_r"]:
				continue
			_clip_pts.clear()
			var n: int = _inside_count(fi, limb, fi, other)
			if n > limits.self_clip_voxels:
				_mark_pts.append_array(_clip_pts)
				_flag("self_clip", fi, limb, f, float(n), float(limits.self_clip_voxels),
					"%s goes into own %s" % [limb.replace("_", " "), other.replace("_", " ")])


## Within FILLER_SLACK cells of any of a fighter's parts but `own`.
func _inside_body(fi: Dictionary, own: String, w: Vector3) -> bool:
	var cell: float = float(fi.cell)
	for part: String in fi.parts:
		if part == own:
			continue
		var m: Dictionary = _visible_mesh(fi.parts[part])
		var local: Vector3 = (m.mi as MeshInstance3D).global_transform.affine_inverse() * w
		if (m.aabb as AABB).has_point(local) and (m.near as Dictionary).has(Vector3i((local / cell).floor())):
			return true
	return false


func _check_filler(fi: Dictionary, f: int) -> void:
	for part: String in fi.parts:
		var fill: Array = fi.parts[part].fill
		if fill.is_empty():
			continue
		var xf: Transform3D = (_visible_mesh(fi.parts[part]).mi as MeshInstance3D).global_transform
		var core: Dictionary = fi.parts[part].core
		var cell: float = float(fi.cell)
		var shown: int = 0
		for e: Array in fill:
			if core.has(Vector3i(((e[0] as Vector3) / cell).floor())) or _inside_body(fi, part, xf * (e[0] as Vector3)):
				continue
			for o: Vector3 in (e[1] as PackedVector3Array):
				if not _inside_body(fi, part, xf * o):
					shown += 1
					if marks != null:
						_mark_pts.append(xf * (e[0] as Vector3))
					break
		if shown > limits.filler_voxels:
			_flag("filler", fi, part, f, float(shown), float(limits.filler_voxels),
				"joint filler sticks out at the %s" % JOINT_WORD.get(part, part))


# --- Contact height -------------------------------------------------------------------

func _check_contact(f: int) -> void:
	# The recorder lands a hit between two samples, and the victim's flinch shows at once,
	# so the contact is measured on the pose of the sample before (what clip.gd's
	# [contact] line measures too).
	var probe: Dictionary = _contact_probe()
	var before: Dictionary = _last_probe
	_last_probe = probe
	var cur: int = int(clip.current)
	if cur != _move_seen:
		_move_seen = cur
		_hits_move = 0
	var hits: int = int(clip.hits)
	if hits == _hits_seen:
		return
	var new_hits: int = hits - _hits_seen
	_hits_seen = hits
	_hits_move += new_hits
	var chain: Array = clip.chain
	if cur < 0 or cur >= chain.size() or before.is_empty():
		return
	var c: Dictionary = chain[cur]
	var m: MoveData = c.move
	if m == null:
		return
	var zone: StringName = &"head" if str(c.kind) == "clash" else m.zone_for_hit(_hits_move - 1)
	var best_y: float = before.y
	var neck: float = before.neck
	var waist: float = before.waist
	var landed: String = "legs"
	if best_y >= neck - limits.head_below_neck:
		landed = "head"
	elif best_y >= (neck + waist) * 0.5:
		landed = "chest"
	elif best_y >= waist - limits.gut_below_waist:
		landed = "gut"
	var tag: String = String(zone)
	var ok: bool = tag == landed or tag == "mixed" or tag == ""
	# How far outside the tag's band it lands (0 inside).
	var bands: Dictionary = {"head": [neck - limits.head_below_neck, INF],
		"chest": [(neck + waist) * 0.5, neck - limits.head_below_neck],
		"gut": [waist - limits.gut_below_waist, (neck + waist) * 0.5], "legs": [-INF, waist - limits.gut_below_waist]}
	var off: float = 0.0
	if bands.has(tag):
		off = maxf(float(bands[tag][0]) - best_y, best_y - float(bands[tag][1]))
		off = maxf(off, 0.0)
	var rec: Dictionary = {"frame": f - 1, "move": m.resource_path.get_file().get_basename(), "hit": _hits_move,
		"tag": tag, "landed": landed, "limb": before.part, "height": snappedf(best_y, 0.01),
		"neck": snappedf(neck, 0.01), "waist": snappedf(waist, 0.01), "ok": ok}
	contacts.append(rec)
	rec["off"] = snappedf(off, 0.01)
	if not ok:
		_flag("contact", fighters[0], str(before.part), f - 1, off, limits.contact_margin,
			"tagged %s, lands %s (%.2f m, %.0f cm outside; neck %.2f, waist %.2f)" % [tag, landed, best_y, off * 100.0, neck, waist])


## The attacker's limb nearest the victim (fist or foot centre, else the shin's knee end)
## and the victim's neck and waist heights, above the victim's feet.
func _contact_probe() -> Dictionary:
	if fighters.size() < 2:
		return {}
	var fa: Dictionary = fighters[0]
	var fb: Dictionary = fighters[1]
	if not fb.parts.has("head") or not fb.parts.has("torso"):
		return {}
	var bp: Vector3 = (fb.pivot as Node3D).global_position
	var best: Dictionary = {}
	var best_d: float = INF
	for part: String in ["hand_l", "hand_r", "shin_l", "shin_r", "foot_l", "foot_r"]:
		if not fa.parts.has(part):
			continue
		var p: Vector3 = (fa.parts[part].node as Node3D).global_position if part.begins_with("shin") else _part_centre(fa, part)
		var d: float = absf(p.x - bp.x)
		if d < best_d:
			best_d = d
			best = {"part": part, "y": p.y - bp.y}
	best["neck"] = (fb.parts.head.node as Node3D).global_position.y - bp.y
	best["waist"] = (fb.parts.torso.node as Node3D).global_position.y - bp.y
	return best


# --- Output ---------------------------------------------------------------------------

## Folds the per-frame events into findings: one per check, fighter, part and note, with
## the frames it covers and its worst value.
func findings() -> Array:
	var by: Dictionary = {}
	for e: Dictionary in events:
		var k: String = "%s|%s|%s|%s" % [e.check, e.who, e.part, e.note.split(" (")[0]]
		if not by.has(k):
			by[k] = {"check": e.check, "who": e.who, "id": e.id, "part": e.part, "note": e.note,
				"limit": e.limit, "worst": e.value, "worst_frame": e.frame, "frames": [], "other_part": e.get("other_part", "")}
		var r: Dictionary = by[k]
		r.frames.append(e.frame)
		var worse: bool = e.value > r.worst if e.check != "cross" or e.limit == 0.0 else e.value < r.worst
		if worse:
			r.worst = e.value
			r.worst_frame = e.frame
			r.note = e.note
			r.other_part = e.get("other_part", "")
	var out: Array = []
	for r: Dictionary in by.values():
		var lim: float = float(r.limit)
		var w: float = float(r.worst)
		var bad: bool
		if r.check == "contact":
			bad = w > lim
		elif r.check == "cross" and lim == 0.0:
			bad = true
		elif r.check == "cross":
			bad = w < lim / limits.bad_scale
		else:
			bad = w > lim * limits.bad_scale
		r.severity = "bad" if bad else "warn"
		r.spans = _spans(r.frames)
		r.erase("frames")
		out.append(r)
	out.sort_custom(func(x: Dictionary, y: Dictionary) -> bool:
		if x.severity != y.severity:
			return x.severity == "bad"
		return int(x.worst_frame) < int(y.worst_frame))
	return out


static func _spans(frames: Array) -> Array:
	var out: Array = []
	for fr: int in frames:
		if not out.is_empty() and fr <= int(out[-1][1]) + 1:
			out[-1][1] = fr
		else:
			out.append([fr, fr])
	return out


func finish(dir: String) -> void:
	var list: Array = findings()
	for r: Dictionary in list:
		print("[lint] %s %s %s: %s (worst %.2f vs %.2f at f%d)" % [r.severity.to_upper(), r.check, r.id, r.note, r.worst, r.limit, r.worst_frame])
	for c: Dictionary in contacts:
		print("[lint] contact %s hit %d: tagged %s, lands %s (%s at %.2f m)%s" % [c.move, c.hit, c.tag, c.landed, c.limb, c.height, "" if c.ok else ("  borderline" if float(c.off) <= limits.contact_margin else "  MISMATCH")])
	var ids: Dictionary = {}
	for fi: Dictionary in fighters:
		ids[fi.who] = fi.id
	var f := FileAccess.open(dir.path_join("lint.json"), FileAccess.WRITE)
	if f == null:
		push_error("anim_lint: can't write %s" % dir)
		return
	f.store_string(JSON.stringify({"findings": list, "contacts": contacts, "screen": screen, "feet": foot_log,
		"fighters": ids, "quarter": [QUARTER_SIZE.x, QUARTER_SIZE.y], "quarter_angle": QUARTER_ANGLE}))
	f.close()
	print("[lint] %d findings (%d bad)" % [list.size(), list.filter(func(r: Dictionary) -> bool: return r.severity == "bad").size()])
