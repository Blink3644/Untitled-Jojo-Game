class_name CharacterModel
extends MeshInstance3D
## Shows a character's voxel model, chosen by name. Swapping a model needs no code:
##
## - Replace res://assets/characters/<model_id>.vox (ships with the game), or
## - drop <model_id>.vox into user://characters/ on any PC (wins over the built-in
##   one, no rebuild needed). On Windows that is
##   %APPDATA%/Godot/app_userdata/<project name>/characters/.
##
## Models must face +X in MagicaVoxel and stand on z = 0. An optional <model_id>.json
## next to the file can set "voxel_size" for that model (see model_voxel_size). If the file is missing or
## broken, a placeholder capsule is shown instead, so a bad file never breaks a match.

const USER_DIR: String = "user://characters/"
const RES_DIR: String = "res://assets/characters/"

@export var model_id: String = "duelist_a":
	set(value):
		model_id = value
		if is_inside_tree():
			reload()
## Metres per voxel. 64-voxel characters at 0.03 come out about 1.9 m tall.
@export var voxel_size: float = 0.03
## Extra yaw for models that were not built facing +X.
@export var yaw_offset_degrees: float = 0.0

var loaded_path: String = ""


func _ready() -> void:
	reload()


func reload() -> void:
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
	_load_head(loaded_path if vox_mesh != null else "")
	rotation_degrees.y = yaw_offset_degrees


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


static func resolve_path(id: String) -> String:
	for dir: String in [USER_DIR, RES_DIR]:
		var p: String = dir + id + ".vox"
		if FileAccess.file_exists(p):
			return p
	return ""


## Every model id available right now, built-in and user-supplied.
static func list_models() -> PackedStringArray:
	var ids := PackedStringArray()
	for dir: String in [RES_DIR, USER_DIR]:
		var da: DirAccess = DirAccess.open(dir)
		if da == null:
			continue
		for file: String in da.get_files():
			# <id>_head.vox files are fine heads that belong to <id>, not models of their own.
			if file.get_extension().to_lower() == "vox" and not file.get_basename().ends_with("_head") and not ids.has(file.get_basename()):
				ids.append(file.get_basename())
	return ids
