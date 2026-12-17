class_name ClipFolders
extends RefCounted
## Housekeeping for saved replay clips (ReplayBuffer), kept out of the autoload so
## headless tests can call it.


## Deletes all but the newest `keep` clip folders under `root` (names sort by date).
static func prune(root: String, keep: int) -> void:
	var names: PackedStringArray = DirAccess.get_directories_at(root)
	names.sort()
	for i: int in maxi(0, names.size() - keep):
		var dir: String = root.path_join(names[i])
		for file: String in DirAccess.get_files_at(dir):
			DirAccess.remove_absolute(dir.path_join(file))
		DirAccess.remove_absolute(dir)
