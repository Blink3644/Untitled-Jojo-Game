class_name CharacterModel
extends MeshInstance3D
## Shows a character's voxel model, chosen by name. Swapping a model needs no code:
##
## - Replace res://assets/characters/<model_id>.vox (ships with the game), or
## - drop <model_id>.vox into user://characters/ on any PC (wins over the built-in
##   one, no rebuild needed). On Windows that is
##   %APPDATA%/Godot/app_userdata/<project name>/characters/.
##
## Models must face +X in MagicaVoxel and stand on z = 0. If the file is missing or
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
		vox_mesh = VoxLoader.load_mesh(loaded_path, voxel_size)
	if vox_mesh == null:
		var capsule := CapsuleMesh.new()
		capsule.height = 1.8
		capsule.radius = 0.35
		mesh = capsule
		position.y = 0.9
	else:
		mesh = vox_mesh
		position.y = 0.0
	rotation_degrees.y = yaw_offset_degrees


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
			if file.get_extension().to_lower() == "vox" and not ids.has(file.get_basename()):
				ids.append(file.get_basename())
	return ids
