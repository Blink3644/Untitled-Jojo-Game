class_name CharacterModel
extends MeshInstance3D
## Shows a character's voxel model, chosen by name. Swapping a model needs no code:
##
## - (No built-in characters ship any more; res://assets/characters/ is only a drop-in folder.)
## - drop <model_id>.vox into user://characters/ on any PC (wins over the built-in
##   one, no rebuild needed), or
## - put it in the character pack next to the game's .exe (wins over both; the build
##   script bundles Elijah's pack for friends, see CharacterPack). On Windows that is
##   %APPDATA%/Godot/app_userdata/<project name>/characters/.
##
## Models must face +X in MagicaVoxel and stand on z = 0. An optional <model_id>.json
## next to the file can set "voxel_size" for that model (see model_voxel_size). If the file is missing or
## broken, a placeholder capsule is shown instead, so a bad file never breaks a match.

const USER_DIR: String = "user://characters/"
const RES_DIR: String = "res://assets/characters/"

@export var model_id: String = "josuke":
	set(value):
		model_id = value
		if is_inside_tree():
			reload()
## Metres per voxel. 64-voxel characters at 0.03 come out about 1.9 m tall.
@export var voxel_size: float = 0.03
## Extra yaw for models that were not built facing +X.
@export var yaw_offset_degrees: float = 0.0

var loaded_path: String = ""

## Rigid animation parts (see _load_parts), by node name. Empty when the model has no
## parts, or is the placeholder capsule.
var parts: Dictionary = {}
## Node names of the parts. They nest like bones (VoxelParts.PARENT): Hips carries
## Torso (the chest) and the legs; Torso carries Head and the arms; each arm carries its
## forearm and hand, each leg its shin and foot. Each node sits at its joint, so
## rotating it swings that part, and everything below it, about the joint.
const PART_NODES: Dictionary = {
	"hips": "Hips", "torso": "Torso", "head": "Head",
	"arm_l": "ArmL", "forearm_l": "ForearmL", "hand_l": "HandL",
	"arm_r": "ArmR", "forearm_r": "ForearmR", "hand_r": "HandR",
	"leg_l": "LegL", "shin_l": "ShinL", "foot_l": "FootL",
	"leg_r": "LegR", "shin_r": "ShinR", "foot_r": "FootR",
}


func _ready() -> void:
	reload()


func reload() -> void:
	_hole_backup.clear()
	_hole_cache.clear()
	loaded_path = resolve_path(model_id)
	var vox_mesh: ArrayMesh = null
	if loaded_path != "":
		vox_mesh = VoxLoader.load_mesh(loaded_path, model_voxel_size(loaded_path, voxel_size))
	if vox_mesh == null:
		var capsule := CapsuleMesh.new()
		capsule.height = 1.8
		capsule.radius = 0.35
		mesh = capsule
		position.y = 0.9
	else:
		mesh = vox_mesh
		position.y = 0.0
	_clear_parts()
	if vox_mesh != null and _load_parts(loaded_path):
		mesh = null
		_load_loose(loaded_path)
	else:
		_load_head(loaded_path if vox_mesh != null else "")
	rotation_degrees.y = yaw_offset_degrees


# --- Donut hole --------------------------------------------------------------------

## Meshes a hole was carved into, and their whole meshes (to put back).
var _hole_backup: Dictionary = {}
## Colour of the wound's rim, and how many voxels wide it is.
const HOLE_RIM_COLOR: Color = Color(0.62, 0.04, 0.05)
const HOLE_RIM: float = 1.6
## Extra wound colours (gore): old blood, fresh blood, raw flesh.
const GORE_COLORS: Array[Color] = [Color(0.3, 0.01, 0.02), Color(0.82, 0.07, 0.06), Color(0.8, 0.38, 0.34)]
## How far (voxels) blood is spattered on the clothes past the rim.
const GORE_SPATTER: float = 3.5


## Punches a hole front to back through the body, `height` (fraction of the model's
## height) above the feet, `radius` metres wide: the voxels inside are removed and a
## dark rim is left round the edge. Carves the chest and hips parts of a split model, or
## the whole model. Does nothing on the placeholder capsule or if a hole is already there.
func punch_hole(height: float, radius: float) -> void:
	if loaded_path == "" or not _hole_backup.is_empty():
		return
	var src: Dictionary = _hole_source(height)
	if src.is_empty():
		return
	var size: float = model_voxel_size(loaded_path, voxel_size)
	var r: float = radius / size
	for m: MeshInstance3D in src["targets"]:
		var path: String = String(m.get_meta(&"vox_path", loaded_path))
		var model: Dictionary = VoxLoader.read_vox(path)
		if model.is_empty():
			continue
		var carved: Dictionary = carve_hole(model, src["line"], r, HOLE_RIM, HOLE_RIM_COLOR, true)
		_hole_backup[m] = m.mesh
		m.mesh = VoxLoader.build_mesh(carved, size)


## Where the middle of the hole is (or will be) in the world right now, following the
## pose: the centre of the body's depth at that height, carried by the chest part. Lets
## Donut put the victim's gut on the attacker's arm. INF if the model can't say.
func hole_world_position(height: float) -> Vector3:
	var src: Dictionary = _hole_source(height)
	if src.is_empty():
		return Vector3.INF
	var m: MeshInstance3D = src["targets"][0]
	if not is_instance_valid(m) or not m.is_inside_tree():
		return Vector3.INF
	return m.global_transform * (src["local"] as Vector3)


## The mesh that carries the hole (the chest part, or the whole model) and the hole's
## middle in its own space: [mesh, local], or [] without a voxel body. For effects
## that follow the wound as the body moves.
func hole_anchor(height: float) -> Array:
	var src: Dictionary = _hole_source(height)
	if src.is_empty() or not is_instance_valid(src["targets"][0]):
		return []
	return [src["targets"][0], src["local"]]


## The meshes a hole goes through (chest and hips of a split model, or the whole model),
## its line in voxels (_hole_line) and its centre in the first mesh's own space. Cached
## per model and height; empty if there's no voxel body there.
var _hole_cache: Dictionary = {}


func _hole_source(height: float) -> Dictionary:
	var key: String = "%s@%.3f" % [loaded_path, height]
	if _hole_cache.has(key):
		var cached: Dictionary = _hole_cache[key]
		var ok: bool = true
		for m: Variant in cached.get("targets", []):
			ok = ok and is_instance_valid(m)
		if ok:
			return cached
	if loaded_path == "":
		return {}
	var targets: Array[MeshInstance3D] = []
	for part: String in ["torso", "hips"]:
		var node: Node3D = get_part(part)
		var m: MeshInstance3D = node.get_node_or_null("Mesh") as MeshInstance3D if node != null else null
		if m != null and m.has_meta(&"vox_path"):
			targets.append(m)
	if parts.is_empty() and mesh is ArrayMesh:
		targets.append(self)
	if targets.is_empty():
		return {}
	# The hole's centre line comes from the chest (or whole model): it stays in one place
	# however the parts split.
	var src_model: Dictionary = VoxLoader.read_vox(String(targets[0].get_meta(&"vox_path", loaded_path)))
	if src_model.is_empty():
		return {}
	src_model["body_top"] = _top_of(VoxLoader.read_vox(loaded_path))
	var line: Vector2 = _hole_line(src_model, height)
	if line.x < 0.0:
		return {}
	# Depth: the middle of the body front to back along the hole.
	var voxels: PackedByteArray = src_model["voxels"]
	var sum: float = 0.0
	var n: int = 0
	for i: int in voxels.size() / 4:
		if Vector2(voxels[i * 4 + 1] + 0.5, voxels[i * 4 + 2] + 0.5).distance_to(line) <= 2.5:
			sum += voxels[i * 4] + 0.5
			n += 1
	if n == 0:
		return {}
	var grid: Vector3i = src_model["size"]
	var vs: float = model_voxel_size(loaded_path, voxel_size)
	var mv := Vector3(sum / n, line.x, line.y) - Vector3(grid.x * 0.5, grid.y * 0.5, 0.0)
	var local := Vector3(-mv.y, mv.z, -mv.x) * vs
	var out: Dictionary = {"targets": targets, "line": line, "local": local}
	_hole_cache[key] = out
	return out


## Puts the whole body back (a new round).
func clear_hole() -> void:
	for m: Variant in _hole_backup.keys():
		if is_instance_valid(m):
			(m as MeshInstance3D).mesh = _hole_backup[m]
	_hole_backup.clear()


func has_hole() -> bool:
	return not _hole_backup.is_empty()


## Where a front-to-back hole `height` (fraction of the body's height: the top voxel) up a
## model goes:
## (side-to-side, up) in voxels, MagicaVoxel axes (y, z), centred on the body at that
## height. (-1, -1) if there's no body there.
static func _hole_line(model: Dictionary, height: float) -> Vector2:
	if model.is_empty():
		return Vector2(-1, -1)
	var grid: Vector3i = model["size"]
	var voxels: PackedByteArray = model["voxels"]
	var top: int = 0
	for i: int in voxels.size() / 4:
		top = maxi(top, voxels[i * 4 + 2] + 1)
	# A split part (the chest) has only its own voxels: measure the whole body instead.
	top = maxi(top, int(model.get("body_top", 0)))
	var z: float = height * top
	var sum: float = 0.0
	var n: int = 0
	for i: int in voxels.size() / 4:
		if absf(voxels[i * 4 + 2] + 0.5 - z) <= 2.0:
			sum += voxels[i * 4 + 1] + 0.5
			n += 1
	if n == 0:
		return Vector2(-1, -1)
	return Vector2(sum / n, z)


## One past the highest voxel of a model (its height in voxels), 0 if empty.
static func _top_of(model: Dictionary) -> int:
	if model.is_empty():
		return 0
	var voxels: PackedByteArray = model["voxels"]
	var top: int = 0
	for i: int in voxels.size() / 4:
		top = maxi(top, voxels[i * 4 + 2] + 1)
	return top


## A copy of a VoxLoader model with a front-to-back (MagicaVoxel x) hole through it:
## voxels within `r` voxels of `line` (y, z) are dropped, those within `r + rim` turn to
## `rim_color` (written into a palette slot no voxel uses). With `gore` the edge is
## ragged (the radius wobbles round the hole), the wall mixes dark blood, fresh blood
## and raw flesh, and blood is spattered on the clothes for a few voxels round it.
## The pattern comes from a hash of each voxel, so every peer carves the same wound.
static func carve_hole(model: Dictionary, line: Vector2, r: float, rim: float, rim_color: Color, gore: bool = false) -> Dictionary:
	var voxels: PackedByteArray = model["voxels"]
	var palette: PackedColorArray = (model["palette"] as PackedColorArray).duplicate()
	var used: Dictionary = {}
	for i: int in voxels.size() / 4:
		used[voxels[i * 4 + 3]] = true
	var colors: Array[Color] = [rim_color]
	if gore:
		colors.append_array(GORE_COLORS)
	var slots: Array[int] = []
	for c: int in range(255, 0, -1):
		if slots.size() == colors.size():
			break
		if not used.has(c):
			slots.append(c)
	for k: int in slots.size():
		palette[slots[k] - 1] = colors[k]
	var out := PackedByteArray()
	for i: int in voxels.size() / 4:
		var x: int = voxels[i * 4]
		var y: int = voxels[i * 4 + 1]
		var z: int = voxels[i * 4 + 2]
		var off := Vector2(y + 0.5, z + 0.5) - line
		var d: float = off.length()
		var edge: float = r
		if gore:
			# Ragged edge: the radius wobbles with the angle round the hole, a little per voxel.
			var a: float = atan2(off.y, off.x)
			edge = r * (1.0 + 0.16 * sin(a * 5.0 + 1.3) + 0.1 * sin(a * 9.0 + 0.4)) + (_hash01(x, y, z) - 0.5) * 0.9
		if d < edge:
			continue
		var at: int = out.size()
		out.append_array(voxels.slice(i * 4, i * 4 + 4))
		if slots.is_empty():
			continue
		if not gore:
			if d < r + rim:
				out[at + 3] = slots[0]
			continue
		var h: float = _hash01(x * 7 + 3, y * 13 + 5, z * 17 + 11)
		if d < edge + rim:
			# The wall of the wound: mostly blood, raw flesh showing through.
			var pick: int = 0 if h < 0.4 else (1 if h < 0.65 else (2 if h < 0.85 else 3))
			out[at + 3] = slots[mini(pick, slots.size() - 1)]
		elif d < edge + rim + GORE_SPATTER and h < 0.55 * (1.0 - (d - edge - rim) / GORE_SPATTER):
			# Spatter on the clothes, thinning out away from the hole.
			out[at + 3] = slots[mini(0 if h < 0.3 else 1, slots.size() - 1)]
	return {"size": model["size"], "voxels": out, "palette": palette}


## A steady 0..1 value per voxel (a cheap integer hash), the same on every machine.
static func _hash01(x: int, y: int, z: int) -> float:
	var h: int = (x * 73856093) ^ (y * 19349663) ^ (z * 83492791)
	h = (h ^ (h >> 13)) * 1274126177
	return float((h ^ (h >> 16)) & 0xFFFF) / 65535.0


## The node of an animation part ("torso", "head", "arm_l" ...), or null.
func get_part(part: String) -> Node3D:
	return parts.get(PART_NODES.get(part, ""), null)


func _clear_parts() -> void:
	for n: String in ["Head", "Hips", "Torso", "LegL", "LegR", "LooseParts"]:
		var old: Node = get_node_or_null(n)
		if old != null:
			remove_child(old)
			old.queue_free()
	parts.clear()


## A converted model can come split into rigid parts, listed in its sidecar:
## {"parts": {"torso": {"file": "<id>_parts/torso.vox", "pivot": [x, y, z]}, ...}},
## pivot in metres from this model's origin, each file in the body's own grid. The
## head part may have no file: then it is the fine head (model_head_info). Builds
## the nested rig described at PART_NODES, each node at its joint with its mesh moved
## back by the joint, so at rest the model looks exactly like the whole one. A part a
## model lacks is skipped: its children hang off the nearest part above it (models
## converted with six parts have no hips, forearms, hands, shins or feet).
## Returns false (and builds nothing) unless every part loads.
func _load_parts(vox_path: String) -> bool:
	var info: Dictionary = model_parts_info(vox_path)
	if info.is_empty():
		return false
	var size: float = model_voxel_size(vox_path, voxel_size)
	var head_info: Dictionary = model_head_info(vox_path)
	var nodes: Dictionary = {}
	for part: String in PART_NODES:
		if not info.has(part):
			continue
		var entry: Dictionary = info[part]
		var pivot: Vector3 = entry["pivot"]
		var m := MeshInstance3D.new()
		m.name = "Mesh"
		if entry.has("path"):
			m.mesh = VoxLoader.load_mesh(entry["path"], size)
			m.position = -pivot
			m.set_meta(&"vox_path", entry["path"])
		elif part == "head" and not head_info.is_empty():
			m.mesh = VoxLoader.load_mesh(head_info["path"], head_info["voxel_size"])
			m.position = (head_info["offset"] as Vector3) - pivot
		if m.mesh == null:
			m.free()
			for n: Node3D in nodes.values():
				n.free()
			return false
		var node := Node3D.new()
		node.name = PART_NODES[part]
		node.position = pivot
		node.add_child(m)
		if entry.has("fist"):
			# A closed fist beside the open hand, hidden until RigAnimator shows it.
			var fist := MeshInstance3D.new()
			fist.name = "Fist"
			fist.mesh = VoxLoader.load_mesh(entry["fist"], size)
			fist.position = -pivot
			fist.visible = false
			node.add_child(fist)
		nodes[part] = node
	if not nodes.has("torso"):
		for n: Node3D in nodes.values():
			n.free()
		return false
	# Parents first (PART_NODES lists them in that order), each child placed relative to
	# its parent's joint.
	for part: String in PART_NODES:
		if not nodes.has(part):
			continue
		var node: Node3D = nodes[part]
		var up: String = String(VoxelParts.PARENT.get(part, ""))
		while up != "" and not nodes.has(up):
			up = String(VoxelParts.PARENT.get(up, ""))
		if up == "":
			add_child(node)
		else:
			var parent: Node3D = nodes[up]
			node.position -= _rest_position(parent)
			parent.add_child(node)
		parts[node.name] = node
	_add_joint_fillers(info, size, nodes)
	return true


## Elbows and knees: rigid parts open a notch on the outside of a sharp bend. A copy of
## the forearm's (shin's) end near the joint sits on the parent, and RigAnimator turns it
## half as far as the forearm, so it bridges the notch like a knuckle.
const JOINT_PARTS: PackedStringArray = ["forearm_l", "forearm_r", "shin_l", "shin_r"]
## Radius of the copied end, metres.
const JOINT_RADIUS: float = 0.07


func _add_joint_fillers(info: Dictionary, size: float, nodes: Dictionary) -> void:
	for part: String in JOINT_PARTS:
		if not nodes.has(part) or not (info[part] as Dictionary).has("path"):
			continue
		var model: Dictionary = VoxLoader.read_vox(info[part]["path"])
		if model.is_empty():
			continue
		var pivot: Vector3 = info[part]["pivot"]
		var msize: Vector3i = model["size"]
		var centre := Vector3(msize.x * 0.5, msize.y * 0.5, 0.0)
		var src: PackedByteArray = model["voxels"]
		var keep := PackedByteArray()
		for i: int in src.size() / 4:
			var v := Vector3(src[i * 4] + 0.5, src[i * 4 + 1] + 0.5, src[i * 4 + 2] + 0.5) - centre
			var at: Vector3 = Vector3(-v.y, v.z, -v.x) * size
			if at.distance_to(pivot) <= JOINT_RADIUS:
				keep.append_array(src.slice(i * 4, i * 4 + 4))
		if keep.is_empty():
			continue
		var mi := MeshInstance3D.new()
		mi.name = "Mesh"
		mi.mesh = VoxLoader.build_mesh({"size": msize, "voxels": keep, "palette": model["palette"]}, size)
		mi.position = -pivot
		var child: Node3D = nodes[part]
		var joint := Node3D.new()
		joint.name = "Joint" + child.name
		joint.position = child.position
		joint.add_child(mi)
		child.get_parent().add_child(joint)
		child.set_meta("joint", joint)


## Coats, flaps and hair listed under "loose" in the sidecar swing on springs (LooseParts).
func _load_loose(vox_path: String) -> void:
	var entries: Array = LooseParts.config_of(vox_path)
	if entries.is_empty():
		return
	var lp := LooseParts.new()
	add_child(lp)
	if lp.setup(self, entries) == 0:
		lp.queue_free()


## The LooseParts node, or null when the model has no loose pieces.
func get_loose() -> LooseParts:
	return get_node_or_null("LooseParts") as LooseParts


## A part node's joint position in this model's space, at rest.
func _rest_position(node: Node3D) -> Vector3:
	var p: Vector3 = node.position
	var up: Node = node.get_parent()
	while up is Node3D and up != self:
		p += (up as Node3D).position
		up = up.get_parent()
	return p


## {part: {"pivot": Vector3, "path"?: String}} from a model's sidecar, or {} if it has
## no parts or a listed file is missing.
static func model_parts_info(vox_path: String) -> Dictionary:
	if vox_path == "":
		return {}
	var side: String = vox_path.get_basename() + ".json"
	if not FileAccess.file_exists(side):
		return {}
	var data: Variant = JSON.parse_string(FileAccess.get_file_as_string(side))
	if not (data is Dictionary) or not ((data as Dictionary).get("parts") is Dictionary):
		return {}
	var out: Dictionary = {}
	var listed: Dictionary = data["parts"]
	for part: String in listed:
		var e: Variant = listed[part]
		if not (e is Dictionary) or not PART_NODES.has(part):
			continue
		var piv: Variant = (e as Dictionary).get("pivot", [])
		if not (piv is Array) or (piv as Array).size() != 3:
			return {}
		var entry: Dictionary = {"pivot": Vector3(float(piv[0]), float(piv[1]), float(piv[2]))}
		var file: String = String((e as Dictionary).get("file", ""))
		if file != "":
			# Only files beside the model: no climbing out of its folder.
			if file.contains(".."):
				return {}
			var path: String = vox_path.get_base_dir().path_join(file)
			if not FileAccess.file_exists(path):
				return {}
			entry["path"] = path
			var fist: String = String((e as Dictionary).get("fist", ""))
			if fist != "" and not fist.contains("..") and FileAccess.file_exists(vox_path.get_base_dir().path_join(fist)):
				entry["fist"] = vox_path.get_base_dir().path_join(fist)
		elif part != "head":
			return {}
		out[part] = entry
	return out


## A model can come with a finer head in its own file (the converter makes one so faces
## keep their eyes and brows). The sidecar names it:
## {"head": {"file": "<id>_head.vox", "voxel_size": 0.0075, "offset": [x, y, z]}},
## offset in metres from this model's origin. It is shown as a child named Head.
func _load_head(vox_path: String) -> void:
	var old: Node = get_node_or_null("Head")
	if old != null:
		remove_child(old)
		old.queue_free()
	var info: Dictionary = model_head_info(vox_path)
	if info.is_empty():
		return
	var head_mesh: ArrayMesh = VoxLoader.load_mesh(info["path"], info["voxel_size"])
	if head_mesh == null:
		return
	var head := MeshInstance3D.new()
	head.name = "Head"
	head.mesh = head_mesh
	head.position = info["offset"]
	add_child(head)


## {"path", "voxel_size", "offset"} for a model's fine head, or {} if it has none.
static func model_head_info(vox_path: String) -> Dictionary:
	if vox_path == "":
		return {}
	var side: String = vox_path.get_basename() + ".json"
	if not FileAccess.file_exists(side):
		return {}
	var data: Variant = JSON.parse_string(FileAccess.get_file_as_string(side))
	if not (data is Dictionary) or not (data as Dictionary).has("head"):
		return {}
	var h: Variant = data["head"]
	if not (h is Dictionary):
		return {}
	var path: String = vox_path.get_base_dir().path_join(String(h.get("file", "")).get_file())
	var size: float = float(h.get("voxel_size", 0.0))
	var off: Variant = h.get("offset", [])
	if not FileAccess.file_exists(path) or size <= 0.001 or size >= 1.0 or not (off is Array) or (off as Array).size() != 3:
		return {}
	return {"path": path, "voxel_size": size, "offset": Vector3(float(off[0]), float(off[1]), float(off[2]))}


## A model can carry its own scale in a sidecar file next to it, <id>.json, holding
## {"voxel_size": 0.015}. The converter writes one for models that aren't 64 voxels
## tall, so a finer model still comes out the right height in game.
static func model_voxel_size(vox_path: String, fallback: float) -> float:
	var side: String = vox_path.get_basename() + ".json"
	if not FileAccess.file_exists(side):
		return fallback
	var data: Variant = JSON.parse_string(FileAccess.get_file_as_string(side))
	if data is Dictionary and (data as Dictionary).has("voxel_size"):
		var size: float = float(data["voxel_size"])
		if size > 0.001 and size < 1.0:
			return size
	return fallback


## Where a model's .vox is: the character pack next to the game first (see
## CharacterPack), then user://characters/, then the built-in ones. "" if none.
static func resolve_path(id: String) -> String:
	if id.is_empty():
		return ""
	var packed: String = CharacterPack.resolve("characters/" + id + ".vox")
	if not packed.is_empty():
		return packed
	for dir: String in [USER_DIR, RES_DIR]:
		var p: String = dir + id + ".vox"
		if FileAccess.file_exists(p):
			return p
	return ""


## Filming guard for the clip tools: every id must be a pack model with animation parts.
## There are no built-in stand-in characters, so a tool that can't find the real ones stops
## here instead of filming a frozen placeholder. Quits the tree with code 1 when one is missing.
static func require_rigged(tree: SceneTree, ids: Array) -> bool:
	var bad := PackedStringArray()
	for id: Variant in ids:
		if not has_rig(str(id)):
			bad.append(str(id))
	if bad.is_empty():
		return true
	push_error("Refusing to film: no animated pack model for %s. Stage the character pack (eval \"$(tools/cloud_setup.sh)\") or use the PC." % ", ".join(bad))
	tree.quit(1)
	return false


## Whether a model has animation parts (an <id>_parts set in its sidecar). Models without
## them load as one rigid body that the animator can't pose, so they look frozen.
static func has_rig(id: String) -> bool:
	return not model_parts_info(resolve_path(id)).is_empty()


## Models that can be animated (see has_rig); every model if none can. The training
## dummy picks from these, since a model without parts stands frozen.
static func animated_models() -> PackedStringArray:
	var all: PackedStringArray = list_models()
	var rigged := PackedStringArray()
	for id: String in all:
		if has_rig(id):
			rigged.append(id)
	return rigged if not rigged.is_empty() else all


## The name to show for a model: "display_name" in its sidecar, else the id in words
## ("star_platinum" -> "Star Platinum").
## How this character blocks: "chin" (fists up at the chin, the default) or "cross"
## (forearms crossed in front of the face). Set per model with "block_style" in its
## <id>.json sidecar.
static func block_style_of(id: String) -> String:
	var path: String = resolve_path(id)
	if not path.is_empty():
		var side: String = path.get_basename() + ".json"
		if FileAccess.file_exists(side):
			var data: Variant = JSON.parse_string(FileAccess.get_file_as_string(side))
			if data is Dictionary and str((data as Dictionary).get("block_style", "")) == "cross":
				return "cross"
	return "chin"


## Perfect-block effect style from the model's <id>.json ("parry_style"): "star" (the
## hero bloodline's star) or "glint" (default). See DeflectFx.
static func parry_style_of(id: String) -> StringName:
	var path: String = resolve_path(id)
	if not path.is_empty():
		var side: String = path.get_basename() + ".json"
		if FileAccess.file_exists(side):
			var data: Variant = JSON.parse_string(FileAccess.get_file_as_string(side))
			if data is Dictionary and str((data as Dictionary).get("parry_style", "")) == "star":
				return &"star"
	return &"glint"


static func display_name_of(id: String) -> String:
	var path: String = resolve_path(id)
	if not path.is_empty():
		var side: String = path.get_basename() + ".json"
		if FileAccess.file_exists(side):
			var data: Variant = JSON.parse_string(FileAccess.get_file_as_string(side))
			if data is Dictionary:
				var named: String = str((data as Dictionary).get("display_name", "")).strip_edges()
				if not named.is_empty():
					return named
	return id.replace("_", " ").capitalize()


## Every model id available right now: built-in, user-supplied and from the character pack.
static func list_models() -> PackedStringArray:
	var ids := PackedStringArray()
	var dirs: Array[String] = [RES_DIR, USER_DIR]
	if CharacterPack.is_present():
		dirs.append(CharacterPack.root().path_join("characters") + "/")
	for dir: String in dirs:
		var da: DirAccess = DirAccess.open(dir)
		if da == null:
			continue
		for file: String in da.get_files():
			# <id>_head.vox files are fine heads that belong to <id>, not models of their own.
			# Ids must survive NetCodec.sanitize_model_id, or other players couldn't load them.
			var id: String = file.get_basename()
			if file.get_extension().to_lower() == "vox" and not id.ends_with("_head") and not ids.has(id) \
					and NetCodec.sanitize_model_id(id) == id:
				ids.append(id)
	return ids
