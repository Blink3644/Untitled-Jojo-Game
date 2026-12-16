extends Node
## Auto-update on launch from the newest "playtest-*" GitHub release.
##
## Flow: ask GitHub for releases -> newest playtest tag -> if it isn't this build, download
## its zip, unpack it into <exe dir>/_update/, rename the running exe(s) to *.old.exe
## (Windows allows renaming a running exe, not overwriting it), copy the new files over,
## start the new exe and quit. The next launch deletes the *.old.exe files.
## Only runs in builds that came from a release: their version.txt holds the release tag. Needs the repo to be public;
## for a private repo, put a GitHub token in user://update.cfg ([github] token="...").

signal status_changed(text: String)
## Emitted when there is nothing to do (or updating failed), so the menu can carry on.
signal finished

const REPO: String = "Blink3644/untitled-jojo-game"
const TAG_PREFIX: String = "playtest-"
const UPDATE_DIR_NAME: String = "_update"
const ZIP_PATH: String = "user://update_download.zip"
const TOKEN_CONFIG: String = "user://update.cfg"
const OLD_SUFFIX: String = ".old.exe"
const STATE_PATH: String = "user://update_state.cfg"

var busy: bool = false
var _done: bool = false


func _ready() -> void:
	if can_update():
		_remove_old_exes()


## True only in a build published as a release (version.txt = "playtest-..."), so local
## and dev builds never get replaced by an older release.
func can_update() -> bool:
	if OS.has_feature("editor") or DisplayServer.get_name() == "headless":
		return false
	if not CrashReporter.helper_mode.is_empty():
		return false
	return CrashReporter.build_version().begins_with(TAG_PREFIX)


func is_done() -> bool:
	return _done


## Starts the check. Emits finished unless it ends by restarting the game.
func check_and_update() -> void:
	if busy or _done:
		return
	if not can_update():
		_finish("")
		return
	busy = true
	status_changed.emit("Checking for updates...")
	var res: Dictionary = await _http_get("https://api.github.com/repos/%s/releases?per_page=20" % REPO, true)
	if not res.ok:
		_finish("Couldn't check for updates (%s). Playing this version." % res.error)
		return
	var parsed: Variant = JSON.parse_string(res.body.get_string_from_utf8())
	var release: Dictionary = pick_latest_playtest(parsed)
	if release.is_empty():
		_finish("")
		return
	var tag: String = release.get("tag_name", "")
	if tag == CrashReporter.build_version():
		_finish("")
		return
	# Loop guard: never install the same release twice in a row.
	var state := ConfigFile.new()
	state.load(STATE_PATH)
	if str(state.get_value("update", "last_installed", "")) == tag:
		_finish("Update %s didn't take (still running %s). Playing this version." % [tag, CrashReporter.build_version()])
		return
	var asset: Dictionary = pick_zip_asset(release)
	if asset.is_empty():
		_finish("Update %s has no zip. Playing this version." % tag)
		return
	status_changed.emit("Downloading update %s (%d MB)..." % [tag, int(asset.get("size", 0)) / 1_000_000])
	# The API asset URL works with or without a token; it redirects to the file.
	var dl: Dictionary = await _http_get(str(asset.get("url", "")), false, ZIP_PATH)
	if not dl.ok:
		_finish("Update download failed (%s). Playing this version." % dl.error)
		return
	status_changed.emit("Installing update %s..." % tag)
	var err: String = _install(ProjectSettings.globalize_path(ZIP_PATH), OS.get_executable_path().get_base_dir())
	DirAccess.remove_absolute(ProjectSettings.globalize_path(ZIP_PATH))
	if not err.is_empty():
		_finish("Couldn't install the update (%s). Playing this version." % err)
		return
	state.set_value("update", "last_installed", tag)
	state.save(STATE_PATH)
	status_changed.emit("Restarting into %s..." % tag)
	# This run ends cleanly here; the new exe must not find its lock and think it crashed.
	CrashReporter.release_lock()
	var pid: int = OS.create_process(OS.get_executable_path(), OS.get_cmdline_args())
	if pid <= 0:
		_finish("Update installed, but the game couldn't restart itself. Close it and open StandGame.exe again.")
		return
	get_tree().quit()


func _finish(message: String) -> void:
	busy = false
	_done = true
	if not message.is_empty():
		push_warning("[update] " + message)
		status_changed.emit(message)
	finished.emit()


## The newest release whose tag starts with "playtest-". GitHub lists newest first.
static func pick_latest_playtest(releases: Variant) -> Dictionary:
	if typeof(releases) != TYPE_ARRAY:
		return {}
	# GitHub doesn't list releases newest-first, so pick by publish time (ISO 8601 UTC
	# strings compare correctly as text). Taking the first entry downgraded builds.
	var best: Dictionary = {}
	for r: Variant in releases:
		if typeof(r) == TYPE_DICTIONARY and str(r.get("tag_name", "")).begins_with(TAG_PREFIX) and not r.get("draft", false):
			if best.is_empty() or str(r.get("published_at", "")) > str(best.get("published_at", "")):
				best = r
	return best


static func pick_zip_asset(release: Dictionary) -> Dictionary:
	for a: Variant in release.get("assets", []):
		if typeof(a) == TYPE_DICTIONARY and str(a.get("name", "")).begins_with("StandGame") and str(a.get("name", "")).ends_with(".zip"):
			return a
	return {}


## Unpacks the zip's top folder ("StandGame/...") over game_dir. Returns "" on success.
func _install(zip_path: String, game_dir: String) -> String:
	var zip := ZIPReader.new()
	if zip.open(zip_path) != OK:
		return "the download isn't a valid zip"
	var staging: String = game_dir.path_join(UPDATE_DIR_NAME)
	_remove_tree(staging)
	var files: PackedStringArray = zip.get_files()
	var wrote: int = 0
	for entry: String in files:
		var rel: String = strip_top_folder(entry.replace("\\", "/"))
		if rel.is_empty() or rel.ends_with("/") or not CharacterPack.is_safe_relative(rel):
			continue
		var dest: String = staging.path_join(rel)
		DirAccess.make_dir_recursive_absolute(dest.get_base_dir())
		var f := FileAccess.open(dest, FileAccess.WRITE)
		if f == null:
			zip.close()
			return "can't write %s (is the game folder read-only?)" % rel
		f.store_buffer(zip.read_file(entry))
		f.close()
		wrote += 1
	zip.close()
	if not FileAccess.file_exists(staging.path_join("StandGame.exe")):
		_remove_tree(staging)
		return "the zip has no StandGame.exe"
	# Running exes can be renamed but not overwritten.
	var renamed: PackedStringArray = []
	for exe: String in ["StandGame.exe", "StandGame.console.exe"]:
		var live: String = game_dir.path_join(exe)
		if FileAccess.file_exists(live):
			var old: String = live.get_basename() + OLD_SUFFIX
			DirAccess.remove_absolute(old)
			if DirAccess.rename_absolute(live, old) != OK:
				_restore_exes(renamed)
				_remove_tree(staging)
				return "can't replace %s" % exe
			renamed.append(live)
	var copy_err: String = _copy_tree(staging, game_dir)
	_remove_tree(staging)
	if not copy_err.is_empty():
		_restore_exes(renamed)
	print("[update] installed %d files" % wrote)
	return copy_err


## Puts the renamed *.old.exe files back after a failed install.
func _restore_exes(live_paths: PackedStringArray) -> void:
	for live: String in live_paths:
		DirAccess.remove_absolute(live)
		DirAccess.rename_absolute(live.get_basename() + OLD_SUFFIX, live)


## "StandGame/character_pack/x.vox" -> "character_pack/x.vox"; "StandGame/" -> "".
static func strip_top_folder(entry: String) -> String:
	var slash: int = entry.find("/")
	return "" if slash < 0 else entry.substr(slash + 1)


func _copy_tree(from_dir: String, to_dir: String) -> String:
	var d := DirAccess.open(from_dir)
	if d == null:
		return "can't read the unpacked update"
	DirAccess.make_dir_recursive_absolute(to_dir)
	for f: String in d.get_files():
		var err: Error = DirAccess.copy_absolute(from_dir.path_join(f), to_dir.path_join(f))
		if err != OK:
			return "can't copy %s (%s)" % [f, error_string(err)]
	for sub: String in d.get_directories():
		var e: String = _copy_tree(from_dir.path_join(sub), to_dir.path_join(sub))
		if not e.is_empty():
			return e
	return ""


func _remove_tree(dir_path: String) -> void:
	var d := DirAccess.open(dir_path)
	if d == null:
		return
	for f: String in d.get_files():
		DirAccess.remove_absolute(dir_path.path_join(f))
	for sub: String in d.get_directories():
		_remove_tree(dir_path.path_join(sub))
	DirAccess.remove_absolute(dir_path)


func _remove_old_exes() -> void:
	var dir: String = OS.get_executable_path().get_base_dir()
	for exe: String in ["StandGame", "StandGame.console"]:
		var old: String = dir.path_join(exe + OLD_SUFFIX)
		if FileAccess.file_exists(old):
			DirAccess.remove_absolute(old)


## GET with GitHub headers. api=true asks for JSON; otherwise asks for the raw file.
## Returns {ok, body, error}. With download_path the body is written there instead.
func _http_get(url: String, api: bool, download_path: String = "") -> Dictionary:
	var http := HTTPRequest.new()
	http.max_redirects = 8
	http.timeout = 600.0 if not download_path.is_empty() else 20.0
	if not download_path.is_empty():
		http.download_file = download_path
	add_child(http)
	var headers := PackedStringArray([
		"User-Agent: StandGame-updater",
		"Accept: " + ("application/vnd.github+json" if api else "application/octet-stream"),
	])
	var token: String = _token()
	if not token.is_empty():
		headers.append("Authorization: Bearer " + token)
	var err: Error = http.request(url, headers)
	if err != OK:
		http.queue_free()
		return {"ok": false, "body": PackedByteArray(), "error": error_string(err)}
	var r: Array = await http.request_completed
	http.queue_free()
	var result: int = r[0]
	var code: int = r[1]
	if result != HTTPRequest.RESULT_SUCCESS:
		return {"ok": false, "body": PackedByteArray(), "error": "network error %d" % result}
	if code < 200 or code >= 300:
		return {"ok": false, "body": PackedByteArray(), "error": "HTTP %d" % code}
	return {"ok": true, "body": r[3], "error": ""}


func _token() -> String:
	var cfg := ConfigFile.new()
	if cfg.load(TOKEN_CONFIG) != OK:
		return ""
	return str(cfg.get_value("github", "token", "")).strip_edges()
