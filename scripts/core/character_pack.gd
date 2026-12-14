class_name CharacterPack
extends RefCounted
## Finds files from the optional local character pack.
##
## The pack is a folder named "character_pack" next to the game's .exe. It is never in the repo
## (it's gitignored): the build script copies Elijah's local pack into the zip he sends friends.
## Layout mirrors user://, so a pack can hold:
##   character_pack/characters/<id>.vox, <id>.json, <id>_head.vox, <id>_parts/
## Model loaders should ask resolve("characters/<id>.vox") first, then fall back to
## user:// and res:// as they do today.

const FOLDER_NAME: String = "character_pack"


## Absolute path of the pack folder, or "" when there is none (always "" in the editor,
## where the game reads user:// directly).
static func root() -> String:
	if OS.has_feature("editor"):
		return ""
	var dir: String = OS.get_executable_path().get_base_dir().path_join(FOLDER_NAME)
	return dir if DirAccess.dir_exists_absolute(dir) else ""


static func is_present() -> bool:
	return not root().is_empty()


## Absolute path of a file inside the pack, or "" if the pack or the file is missing.
## Rejects paths that try to leave the pack folder.
static func resolve(relative_path: String) -> String:
	var base: String = root()
	if base.is_empty() or not is_safe_relative(relative_path):
		return ""
	var full: String = base.path_join(relative_path)
	return full if FileAccess.file_exists(full) else ""


static func is_safe_relative(relative_path: String) -> bool:
	if relative_path.is_empty() or relative_path.is_absolute_path() or relative_path.begins_with("/"):
		return false
	for part: String in relative_path.replace("\\", "/").split("/"):
		if part == "..":
			return false
	return true
