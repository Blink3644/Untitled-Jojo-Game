class_name NetFingerprint
extends RefCounted
## Network compatibility check, worked out from the game's own files. Host and client
## must run the same game code and tuning: the fight is predicted on both sides, so even
## a changed number in a .tres desyncs it. Instead of a hand-bumped protocol number
## (which parallel branches kept colliding on, and which was easy to forget), the
## fingerprint is a hash of every file that runs the game: same files, same fingerprint.
##
## Run from source (editor, headless tests, cloud bot runs) it is computed on the spot.
## Exported builds ship scripts as binary tokens, so the build scripts write it into
## res://net_fingerprint.txt with tools/write_net_fingerprint.gd just before exporting.

## The folders (and files) whose content decides compatibility. Tools, tests, docs and
## models stay out: they don't change what goes over the wire or how the fight runs.
const SOURCES: Array[String] = ["res://project.godot", "res://autoload", "res://scripts", "res://data", "res://scenes"]
const EXTENSIONS: Array[String] = ["gd", "tres", "tscn", "godot"]
const BAKED_PATH: String = "res://net_fingerprint.txt"
const LENGTH: int = 12

static var _cached: String = ""


## This build's fingerprint: baked in for exported builds, computed from source otherwise.
static func current() -> String:
	if _cached.is_empty():
		if not OS.has_feature("editor") and FileAccess.file_exists(BAKED_PATH):
			_cached = FileAccess.get_file_as_string(BAKED_PATH).strip_edges()
		if _cached.is_empty():
			_cached = compute()
	return _cached


## Hash of every source file, by path and content.
static func compute() -> String:
	var files: Array[String] = []
	for source: String in SOURCES:
		if source.get_extension() in EXTENSIONS:
			files.append(source)
		else:
			_collect(source, files)
	var contents: Dictionary[String, String] = {}
	for path: String in files:
		contents[path] = FileAccess.get_file_as_string(path)
	return digest(contents)


## Hash of path -> file text, independent of order. Line endings are normalised, since a
## Windows checkout may have CRLF where the cloud has LF for the same commit.
static func digest(contents: Dictionary[String, String]) -> String:
	var paths: Array[String] = []
	paths.assign(contents.keys())
	paths.sort()
	var ctx := HashingContext.new()
	ctx.start(HashingContext.HASH_SHA256)
	for path: String in paths:
		ctx.update((path + "\n").to_utf8_buffer())
		ctx.update(contents[path].replace("\r\n", "\n").to_utf8_buffer())
		ctx.update("\n".to_utf8_buffer())
	return ctx.finish().hex_encode().left(LENGTH)


static func _collect(dir_path: String, out: Array[String]) -> void:
	var dir := DirAccess.open(dir_path)
	if dir == null:
		return
	for file: String in dir.get_files():
		if file.get_extension() in EXTENSIONS:
			out.append(dir_path.path_join(file))
	for sub: String in dir.get_directories():
		_collect(dir_path.path_join(sub), out)
