class_name LooseParts
extends Node
## Follow-through on loose clothing and hair: coat hems, cloth flaps, hanging hair. Each
## piece is cut out of the rigid part it belongs to and hung from that part's joint on a
## spring, so it lags behind, swings past and settles after every move.
##
## Purely cosmetic and local: it reads only where the drawn body is, so it needs no
## network sync and every peer runs its own.
##
## Which voxels are loose is set per model in its <id>.json sidecar, so models and the
## numbers can be tuned without code:
##   "loose": [{
##     "name": "coat",                 # shown in node names
##     "from": ["hips", "torso"],      # parts to cut it out of ("head" = the fine head)
##     "parent": "hips",               # part it hangs from
##     "box": [[x0, y0, z0], [x1, y1, z1]],  # metres in model space (+y up, -z forward)
##     "colors": [[r, g, b], ...],     # optional: only voxels near these colours (0-255)
##     "shell": 3,                     # optional: only this many voxels deep from the
##                                     #   outside, so the body under it stays solid
##     "split": "lr" | "fb" | "quad",  # optional: cut into left/right, front/back panels
##     "freq": 2.2, "damping": 0.35,   # optional spring: Hz, damping ratio
##     "drag": 1.2, "gravity": 0.5,    # optional: air drag, pull toward hanging down (0-1)
##     "max_angle": 45.0,              # optional: furthest swing from rest, degrees
##     "collide_legs": true            # optional: thighs push it out of the way
##   }, ...]
## This is the spring-bone model most games use for cloth tails (a point at the piece's
## free end follows its rest spot through a damped spring, then is held at its length
## from the hinge and inside a cone), solved at a fixed 120 Hz so it behaves the same at
## any frame rate.

const STEP: float = 1.0 / 120.0
const MAX_STEPS: int = 12
## A jump bigger than this in one frame is a teleport (respawn): snap, don't swing.
const TELEPORT: float = 2.0
const COLOR_TOLERANCE: float = 40.0
const DEFAULTS: Dictionary = {
	"freq": 2.2, "damping": 0.35, "drag": 1.2, "gravity": 0.5, "max_angle": 45.0,
	"collide_legs": false, "shell": 0, "split": "",
}
## Thigh radius for collide_legs, metres.
const LEG_RADIUS: float = 0.085

## Clocks run this much slower or faster (slow time); 0 freezes the cloth (hitstop).
## With a RigAnimator driving the same body (found beside the model, or set here), the
## cloth also follows its slow time and freezes in its hitstop.
var time_scale: float = 1.0
var animator: RigAnimator = null
## Off: every piece sits at its rest pose (for before/after comparisons).
var enabled: bool = true

var _model: CharacterModel
## Each: {node, parent, hinge (parent space), rest_dir (parent space), length, normal
## (parent space, outward), tip, vel, target_prev, params}
var _pieces: Array[Dictionary] = []
var _acc: float = 0.0
var _prev_xf: Dictionary = {}  # parent node -> its global transform last frame
var _legs: Array[Node3D] = []  # pairs: thigh node, shin node


func _init() -> void:
	name = "LooseParts"
	# After the animator has posed the body this frame.
	process_priority = 100


## The "loose" list from a model's sidecar, or [] if it has none.
static func config_of(vox_path: String) -> Array:
	if vox_path == "":
		return []
	var side: String = vox_path.get_basename() + ".json"
	if not FileAccess.file_exists(side):
		return []
	var data: Variant = JSON.parse_string(FileAccess.get_file_as_string(side))
	if data is Dictionary and (data as Dictionary).get("loose") is Array:
		return data["loose"]
	return []


## Cuts the loose pieces out of a built CharacterModel rig. Returns how many it made.
func setup(model: CharacterModel, entries: Array) -> int:
	_model = model
	_pieces.clear()
	_prev_xf.clear()
	_legs.clear()
	var info: Dictionary = CharacterModel.model_parts_info(model.loaded_path)
	var head_info: Dictionary = CharacterModel.model_head_info(model.loaded_path)
	var size: float = CharacterModel.model_voxel_size(model.loaded_path, model.voxel_size)
	# Source part -> {model, removed (voxel indices), voxel_size, offset}
	var sources: Dictionary = {}
	var cut: Array[Dictionary] = []  # {entry, params, groups: {key: PackedByteArray}, src}
	for e: Variant in entries:
		if not (e is Dictionary):
			continue
		var entry: Dictionary = e
		var params: Dictionary = DEFAULTS.duplicate()
		for k: String in DEFAULTS:
			if entry.has(k):
				params[k] = entry[k]
		var parent: Node3D = model.get_part(String(entry.get("parent", "hips")))
		if parent == null:
			continue
		var box: Array = entry.get("box", [])
		if box.size() != 2:
			continue
		var lo := _vec(box[0])
		var hi := _vec(box[1])
		var colors: Array[Color] = []
		for c: Variant in entry.get("colors", []):
			if c is Array and (c as Array).size() >= 3:
				colors.append(Color8(int(c[0]), int(c[1]), int(c[2])))
		for part: Variant in entry.get("from", [entry.get("parent", "hips")]):
			var key: String = String(part)
			if not sources.has(key):
				var src: Dictionary = _open_source(key, info, head_info, size)
				if src.is_empty():
					continue
				sources[key] = src
			var s: Dictionary = sources[key]
			var groups: Dictionary = _select(s, lo, hi, colors, int(params["shell"]), String(params["split"]),
				(lo + hi) * 0.5)
			if not groups.is_empty():
				cut.append({"entry": entry, "params": params, "groups": groups, "src": s, "parent": parent})
	# Rebuild the parts the pieces came out of, without them.
	for key: String in sources:
		var s: Dictionary = sources[key]
		if (s["removed"] as Dictionary).is_empty():
			continue
		var node: Node3D = model.get_part(key)
		var mi: MeshInstance3D = node.get_node_or_null("Mesh") as MeshInstance3D if node != null else null
		if mi == null:
			continue
		var keep := PackedByteArray()
		var vox: PackedByteArray = s["model"]["voxels"]
		var removed: Dictionary = s["removed"]
		for i: int in vox.size() / 4:
			if not removed.has(i):
				keep.append_array(vox.slice(i * 4, i * 4 + 4))
		mi.mesh = VoxLoader.build_mesh(_with_voxels(s["model"], keep), s["voxel_size"])
	# Pieces of the same entry and split side from several parts become one piece.
	var merged: Dictionary = {}
	for c: Dictionary in cut:
		for g: String in c["groups"]:
			var key: String = "%s|%s" % [String(c["entry"].get("name", "loose")), g]
			if not merged.has(key):
				merged[key] = {"params": c["params"], "parent": c["parent"], "name": key, "chunks": []}
			merged[key]["chunks"].append({"src": c["src"], "vox": c["groups"][g]})
	for key: String in merged:
		_build_piece(merged[key])
	for side: String in ["l", "r"]:
		var thigh: Node3D = model.get_part("leg_" + side)
		var shin: Node3D = model.get_part("shin_" + side)
		if thigh != null and shin != null:
			_legs.append(thigh)
			_legs.append(shin)
	return _pieces.size()


func _process(delta: float) -> void:
	if _pieces.is_empty() or not is_instance_valid(_model) or not _model.is_inside_tree():
		return
	if not enabled:
		for p: Dictionary in _pieces:
			(p["node"] as Node3D).basis = Basis.IDENTITY
			p["fresh"] = true
		return
	_acc += delta * maxf(time_scale, 0.0) * _animator_rate()
	var steps: int = int(_acc / STEP)
	_acc -= steps * STEP
	if steps > MAX_STEPS:
		steps = MAX_STEPS
	# Each parent's pose now and last frame, so the fixed steps in between follow it
	# smoothly rather than jumping to the new pose all at once.
	var now: Dictionary = {}
	for p: Dictionary in _pieces:
		var par: Node3D = p["parent"]
		if not now.has(par):
			now[par] = par.global_transform
	for i: int in steps:
		var f: float = float(i + 1) / float(steps)
		for p: Dictionary in _pieces:
			var par: Node3D = p["parent"]
			var a: Transform3D = _prev_xf.get(par, now[par])
			_step(p, a.interpolate_with(now[par], f), STEP)
	_prev_xf = now
	for p: Dictionary in _pieces:
		_pose(p, now[p["parent"]])


## The body's own clock: 0 while its animator holds a hitstop, else its slow-time rate.
func _animator_rate() -> float:
	if animator == null or not is_instance_valid(animator):
		animator = _find_animator()
		if animator == null:
			return 1.0
	# Hitstop: RigAnimator.freeze() counts _freeze_left down; read, never written.
	if float(animator.get(&"_freeze_left")) > 0.0:
		return 0.0
	return maxf(float(animator.get(&"time_scale")), 0.0)


## A RigAnimator on the model or beside it (Player keeps it next to its Body).
func _find_animator() -> RigAnimator:
	for where: Node in [_model, _model.get_parent()]:
		if where == null:
			continue
		for n: Node in where.get_children():
			if n is RigAnimator:
				return n as RigAnimator
	return null


# --- Building ----------------------------------------------------------------------

func _open_source(key: String, info: Dictionary, head_info: Dictionary, size: float) -> Dictionary:
	var path: String = ""
	var vsize: float = size
	var offset := Vector3.ZERO
	if key == "head" and not head_info.is_empty() and not (info.get("head", {}) as Dictionary).has("path"):
		path = head_info["path"]
		vsize = head_info["voxel_size"]
		offset = head_info["offset"]
	elif info.has(key) and (info[key] as Dictionary).has("path"):
		path = info[key]["path"]
	if path == "":
		return {}
	var m: Dictionary = VoxLoader.read_vox(path)
	if m.is_empty():
		return {}
	return {"model": m, "voxel_size": vsize, "offset": offset, "removed": {}, "key": key}


## Voxels of a source that fall in the box (and colours and shell), grouped by split side.
## Marks them removed from the source. {group key: PackedByteArray of x,y,z,c}.
func _select(s: Dictionary, lo: Vector3, hi: Vector3, colors: Array[Color], shell: int, split: String,
		centre: Vector3) -> Dictionary:
	var m: Dictionary = s["model"]
	var msize: Vector3i = m["size"]
	var vox: PackedByteArray = m["voxels"]
	var pal: PackedColorArray = m["palette"]
	var depth: PackedInt32Array = _depths(m) if shell > 0 else PackedInt32Array()
	var removed: Dictionary = s["removed"]
	var out: Dictionary = {}
	var picked: Dictionary = {}  # group -> Array of voxel indices
	var mn := Vector3(minf(lo.x, hi.x), minf(lo.y, hi.y), minf(lo.z, hi.z))
	var mx := Vector3(maxf(lo.x, hi.x), maxf(lo.y, hi.y), maxf(lo.z, hi.z))
	for i: int in vox.size() / 4:
		if removed.has(i):
			continue
		var at: Vector3 = _voxel_pos(s, msize, vox[i * 4], vox[i * 4 + 1], vox[i * 4 + 2])
		if at.x < mn.x or at.y < mn.y or at.z < mn.z or at.x > mx.x or at.y > mx.y or at.z > mx.z:
			continue
		if shell > 0 and depth[i] > shell:
			continue
		if not colors.is_empty():
			var col: Color = pal[vox[i * 4 + 3] - 1]
			var near: bool = false
			for c: Color in colors:
				var d: float = Vector3(col.r - c.r, col.g - c.g, col.b - c.b).length() * 255.0
				if d <= COLOR_TOLERANCE:
					near = true
					break
			if not near:
				continue
		var g: String = ""
		if split == "lr" or split == "quad":
			g += "l" if at.x < centre.x else "r"
		if split == "fb" or split == "quad":
			g += "f" if at.z < centre.z else "b"
		if not picked.has(g):
			picked[g] = []
		(picked[g] as Array).append(i)
		removed[i] = true
	# Specks cut off from the main piece would float on their own: they stay rigid.
	for g: String in picked:
		picked[g] = _main_pieces(vox, msize, picked[g], removed)
	# Packed arrays are copied on assignment, so fill each one locally, then store it.
	for g: String in picked:
		if (picked[g] as Array).is_empty():
			continue
		var arr := PackedByteArray()
		for i: int in picked[g]:
			arr.append_array(vox.slice(i * 4, i * 4 + 4))
		out[g] = arr
	return out


## The voxels of the connected clumps (touching by face, edge or corner) that hold at
## least MIN_CLUMP of the largest one; the rest are given back to the source part.
const MIN_CLUMP: float = 0.15


func _main_pieces(vox: PackedByteArray, msize: Vector3i, idx: Array, removed: Dictionary) -> Array:
	var at: Dictionary = {}  # grid index -> voxel index
	for i: int in idx:
		at[VoxLoader._index(msize, vox[i * 4], vox[i * 4 + 1], vox[i * 4 + 2])] = i
	var seen: Dictionary = {}
	var clumps: Array = []
	var biggest: int = 0
	for i: int in idx:
		if seen.has(i):
			continue
		var clump: Array = [i]
		seen[i] = true
		var head: int = 0
		while head < clump.size():
			var j: int = clump[head]
			head += 1
			for dz: int in range(-1, 2):
				for dy: int in range(-1, 2):
					for dx: int in range(-1, 2):
						var q := Vector3i(vox[j * 4] + dx, vox[j * 4 + 1] + dy, vox[j * 4 + 2] + dz)
						if not VoxLoader._inside(msize, q):
							continue
						var k: int = at.get(VoxLoader._index(msize, q.x, q.y, q.z), -1)
						if k >= 0 and not seen.has(k):
							seen[k] = true
							clump.append(k)
		clumps.append(clump)
		biggest = maxi(biggest, clump.size())
	var keep: Array = []
	for c: Array in clumps:
		if c.size() >= maxi(4, int(biggest * MIN_CLUMP)):
			keep.append_array(c)
		else:
			for i: int in c:
				removed.erase(i)
	return keep


## For each voxel, how many voxels it lies from empty space (1 = on the surface).
func _depths(m: Dictionary) -> PackedInt32Array:
	var msize: Vector3i = m["size"]
	var vox: PackedByteArray = m["voxels"]
	var n: int = vox.size() / 4
	var grid := PackedInt32Array()
	grid.resize(msize.x * msize.y * msize.z)
	grid.fill(-1)
	for i: int in n:
		grid[VoxLoader._index(msize, vox[i * 4], vox[i * 4 + 1], vox[i * 4 + 2])] = i
	var depth := PackedInt32Array()
	depth.resize(n)
	depth.fill(0)
	var queue: Array[int] = []
	const N6: Array[Vector3i] = [Vector3i(1, 0, 0), Vector3i(-1, 0, 0), Vector3i(0, 1, 0),
		Vector3i(0, -1, 0), Vector3i(0, 0, 1), Vector3i(0, 0, -1)]
	for i: int in n:
		var p := Vector3i(vox[i * 4], vox[i * 4 + 1], vox[i * 4 + 2])
		for d: Vector3i in N6:
			var q: Vector3i = p + d
			if not VoxLoader._inside(msize, q) or grid[VoxLoader._index(msize, q.x, q.y, q.z)] < 0:
				depth[i] = 1
				queue.append(i)
				break
	var head: int = 0
	while head < queue.size():
		var i: int = queue[head]
		head += 1
		var p := Vector3i(vox[i * 4], vox[i * 4 + 1], vox[i * 4 + 2])
		for d: Vector3i in N6:
			var q: Vector3i = p + d
			if not VoxLoader._inside(msize, q):
				continue
			var j: int = grid[VoxLoader._index(msize, q.x, q.y, q.z)]
			if j >= 0 and depth[j] == 0:
				depth[j] = depth[i] + 1
				queue.append(j)
	return depth


func _voxel_pos(s: Dictionary, msize: Vector3i, x: int, y: int, z: int) -> Vector3:
	var v := Vector3(x + 0.5 - msize.x * 0.5, y + 0.5 - msize.y * 0.5, z + 0.5)
	return Vector3(-v.y, v.z, -v.x) * float(s["voxel_size"]) + (s["offset"] as Vector3)


func _with_voxels(m: Dictionary, voxels: PackedByteArray) -> Dictionary:
	return {"size": m["size"], "voxels": voxels, "palette": m["palette"]}


func _build_piece(spec: Dictionary) -> void:
	var parent: Node3D = spec["parent"]
	# Where the piece's voxels are, in model space: hinge at the middle of its top edge,
	# tip at the middle of its bottom edge.
	var top: float = -INF
	var bottom: float = INF
	var sum := Vector3.ZERO
	var count: int = 0
	for ch: Dictionary in spec["chunks"]:
		var s: Dictionary = ch["src"]
		var msize: Vector3i = s["model"]["size"]
		var v: PackedByteArray = ch["vox"]
		for i: int in v.size() / 4:
			var at: Vector3 = _voxel_pos(s, msize, v[i * 4], v[i * 4 + 1], v[i * 4 + 2])
			top = maxf(top, at.y)
			bottom = minf(bottom, at.y)
			sum += at
			count += 1
	if count < 4:
		return
	var mid: Vector3 = sum / count
	var hinge := Vector3(mid.x, top, mid.z)
	var tip := Vector3(mid.x, bottom, mid.z)
	var rest_model: Vector3 = _rest_position(parent)
	var node := Node3D.new()
	node.name = "Loose_" + String(spec["name"]).replace("|", "_")
	node.position = hinge - rest_model
	for ch: Dictionary in spec["chunks"]:
		var s: Dictionary = ch["src"]
		var mi := MeshInstance3D.new()
		mi.mesh = VoxLoader.build_mesh(_with_voxels(s["model"], ch["vox"]), s["voxel_size"])
		mi.position = (s["offset"] as Vector3) - hinge
		node.add_child(mi)
	parent.add_child(node)
	# Outward: from the body's centre line to the piece, flat.
	var out := Vector3(mid.x - rest_model.x, 0.0, mid.z - rest_model.z)
	if out.length() < 0.01:
		out = Vector3(0, 0, 1)
	var rest_dir: Vector3 = tip - hinge
	if rest_dir.length() < 0.02:
		rest_dir = Vector3(0, -0.05, 0)
	_pieces.append({
		"node": node, "parent": parent, "hinge": node.position, "rest_dir": rest_dir,
		"length": rest_dir.length(), "normal": out.normalized(), "params": spec["params"],
		"tip": Vector3.ZERO, "vel": Vector3.ZERO, "fresh": true,
	})


func _rest_position(node: Node3D) -> Vector3:
	var p: Vector3 = node.position
	var up: Node = node.get_parent()
	while up is Node3D and up != _model:
		p += (up as Node3D).position
		up = up.get_parent()
	return p


static func _vec(a: Variant) -> Vector3:
	if a is Array and (a as Array).size() == 3:
		return Vector3(float(a[0]), float(a[1]), float(a[2]))
	return Vector3.ZERO


# --- Simulation --------------------------------------------------------------------

## Where the tip would rest with the parent at xf: its rest spot, sagging toward straight
## down by the gravity share (a hem hangs down even when the body leans).
func _target(p: Dictionary, xf: Transform3D) -> Vector3:
	var hinge_w: Vector3 = xf * (p["hinge"] as Vector3)
	var dir: Vector3 = xf.basis * (p["rest_dir"] as Vector3)
	var g: float = float(p["params"]["gravity"])
	if g > 0.0:
		# Turn part of the way toward straight down, for pieces that hang downward.
		var axis: Vector3 = dir.cross(Vector3.DOWN)
		if dir.dot(Vector3.DOWN) > 0.0 and axis.length() > 0.0001:
			var ang: float = dir.angle_to(Vector3.DOWN) * clampf(g, 0.0, 1.0) * 0.5
			dir = dir.rotated(axis.normalized(), ang)
	return hinge_w + dir


func _step(p: Dictionary, xf: Transform3D, dt: float) -> void:
	var prm: Dictionary = p["params"]
	var hinge_w: Vector3 = xf * (p["hinge"] as Vector3)
	var target: Vector3 = _target(p, xf)
	var tip: Vector3 = p["tip"]
	if p["fresh"] or tip.distance_to(target) > TELEPORT:
		p["tip"] = target
		p["vel"] = Vector3.ZERO
		p["target_prev"] = target
		p["fresh"] = false
		return
	var vel: Vector3 = p["vel"]
	var t_vel: Vector3 = (target - (p["target_prev"] as Vector3)) / dt
	p["target_prev"] = target
	var w: float = TAU * float(prm["freq"])
	var z: float = float(prm["damping"])
	# Spring toward the rest spot, damped against the rest spot's own motion (so moving at
	# a steady speed doesn't drag it), plus air drag against moving through the air.
	var acc: Vector3 = (target - tip) * w * w + (t_vel - vel) * 2.0 * z * w - vel * float(prm["drag"])
	vel += acc * dt
	var nxt: Vector3 = tip + vel * dt
	nxt = _constrain(p, xf, hinge_w, target, nxt)
	p["vel"] = (nxt - tip) / dt
	p["tip"] = nxt


## Keeps the tip at its length from the hinge, out of the body and the thighs, and
## within max_angle of its rest spot.
func _constrain(p: Dictionary, xf: Transform3D, hinge_w: Vector3, target: Vector3, tip: Vector3) -> Vector3:
	var prm: Dictionary = p["params"]
	var length: float = p["length"]
	var rest: Vector3 = (target - hinge_w).normalized()
	var dir: Vector3 = tip - hinge_w
	if dir.length() < 0.0001:
		dir = rest
	dir = dir.normalized()
	# Not into the body: no further in than the rest spot.
	var n: Vector3 = (xf.basis * (p["normal"] as Vector3)).normalized()
	var inward: float = dir.dot(n) - rest.dot(n)
	if inward < 0.0:
		dir = (dir - n * inward).normalized()
	# Cone around the rest direction.
	var max_a: float = deg_to_rad(float(prm["max_angle"]))
	var ang: float = rest.angle_to(dir)
	if ang > max_a:
		dir = rest.slerp(dir, max_a / ang).normalized()
	var out: Vector3 = hinge_w + dir * length
	if bool(prm["collide_legs"]):
		for i: int in range(0, _legs.size(), 2):
			out = _push_out_of_thigh(_legs[i], _legs[i + 1], hinge_w, length, out)
	return out


func _push_out_of_thigh(thigh: Node3D, shin: Node3D, hinge_w: Vector3, length: float, tip: Vector3) -> Vector3:
	var a: Vector3 = thigh.global_position
	var b: Vector3 = shin.global_position
	var ab: Vector3 = b - a
	var t: float = clampf((tip - a).dot(ab) / maxf(ab.length_squared(), 0.0001), 0.0, 1.0)
	var closest: Vector3 = a + ab * t
	var away: Vector3 = tip - closest
	var d: float = away.length()
	if d >= LEG_RADIUS or d < 0.0001:
		return tip
	var pushed: Vector3 = closest + away / d * LEG_RADIUS
	return hinge_w + (pushed - hinge_w).normalized() * length


func _pose(p: Dictionary, xf: Transform3D) -> void:
	var node: Node3D = p["node"]
	if p["fresh"]:
		node.basis = Basis.IDENTITY
		return
	var hinge_w: Vector3 = xf * (p["hinge"] as Vector3)
	var now_local: Vector3 = xf.basis.inverse() * ((p["tip"] as Vector3) - hinge_w)
	var rest: Vector3 = (p["rest_dir"] as Vector3).normalized()
	var cur: Vector3 = now_local.normalized()
	if rest.cross(cur).length() < 0.00001:
		node.basis = Basis.IDENTITY
	else:
		node.basis = Basis(Quaternion(rest, cur))
