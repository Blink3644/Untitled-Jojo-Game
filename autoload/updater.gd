extends Node
## Auto-update on launch, and switching between the main release and named test builds.
##
## Channels come from the running build's tag (version.txt): "playtest-<commit>" builds follow
## the newest playtest-* release (the main release); "test-<slug>-<commit>" builds follow the
## newest release of that same test ("Combat animations test"). A test whose releases are all
## deleted has ended: its players move back to the main release. Builds older than this code
## only know playtest-*, so they never see test builds.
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
## Download progress while installing (bytes; total is 0 when unknown).
signal progress(done: int, total: int)
## The release list arrived (or failed: ok false). See releases.
signal releases_loaded(ok: bool)

const REPO: String = "Blink3644/untitled-jojo-game"
const TAG_PREFIX: String = "playtest-"
const TEST_PREFIX: String = "test-"
const UPDATE_DIR_NAME: String = "_update"
const ZIP_PATH: String = "user://update_download.zip"
const TOKEN_CONFIG: String = "user://update.cfg"
const OLD_SUFFIX: String = ".old.exe"
const STATE_PATH: String = "user://update_state.cfg"

var busy: bool = false
## The last release list from GitHub (raw API dictionaries); empty until fetched.
var releases: Array = []
var _done: bool = false
var _fetching: bool = false
var _download: HTTPRequest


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
	return is_release_tag(CrashReporter.build_version())


## True for tags this updater publishes: the main release (playtest-*) and test builds (test-*).
static func is_release_tag(tag: String) -> bool:
	return tag.begins_with(TAG_PREFIX) or tag.begins_with(TEST_PREFIX)


## "" for a main release tag, the test's slug for "test-<slug>-<commit>" ("combat-animations").
static func channel_of(tag: String) -> String:
	if not tag.begins_with(TEST_PREFIX):
		return ""
	var rest: String = tag.substr(TEST_PREFIX.length())
	var dash: int = rest.rfind("-")
	return rest.substr(0, dash) if dash > 0 else rest


## The newest release a build on `channel` should run: the main release for "", else the
## newest build of that test. {} if there is none (a test that has ended).
static func pick_for_channel(list: Variant, channel: String) -> Dictionary:
	if channel.is_empty():
		return pick_latest_playtest(list)
	if typeof(list) != TYPE_ARRAY:
		return {}
	var best: Dictionary = {}
	for r: Variant in list:
		if typeof(r) != TYPE_DICTIONARY or r.get("draft", false):
			continue
		var tag: String = str(r.get("tag_name", ""))
		if tag.begins_with(TEST_PREFIX) and channel_of(tag) == channel:
			if best.is_empty() or str(r.get("published_at", "")) > str(best.get("published_at", "")):
				best = r
	return best


## What the Versions card lists: the main release, then the newest build of each test,
## newest first. Each: {tag, kind, title, date, detail, about, size_mb, current}.
static func version_entries(list: Variant, current_tag: String, current_title: String) -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	var main: Dictionary = pick_latest_playtest(list)
	if not main.is_empty():
		out.append(_entry(main, "main", current_tag, current_title))
	var tests: Dictionary = {}
	if typeof(list) == TYPE_ARRAY:
		for r: Variant in list:
			if typeof(r) == TYPE_DICTIONARY and str(r.get("tag_name", "")).begins_with(TEST_PREFIX):
				var ch: String = channel_of(str(r.get("tag_name", "")))
				if not tests.has(ch):
					tests[ch] = pick_for_channel(list, ch)
	var test_list: Array = tests.values()
	test_list.sort_custom(func(a: Dictionary, b: Dictionary) -> bool:
		return str(a.get("published_at", "")) > str(b.get("published_at", "")))
	for r: Dictionary in test_list:
		out.append(_entry(r, "test", current_tag, current_title))
	return out


static func _entry(r: Dictionary, kind: String, current_tag: String, current_title: String) -> Dictionary:
	var tag: String = str(r.get("tag_name", ""))
	var body: String = str(r.get("body", ""))
	var title: String = str(r.get("name", "")).strip_edges()
	if tag == current_tag and not current_title.is_empty():
		title = current_title
	if title.is_empty() or title.begins_with("Playtest "):
		title = "Main release" if kind == "main" else tag
	var asset: Dictionary = pick_zip_asset(r)
	return {
		"tag": tag,
		"kind": kind,
		"title": title,
		"date": str(r.get("published_at", "")).substr(0, 10),
		"detail": _built_on(body) if kind == "test" else "Main release",
		"about": _first_note(body),
		"size_mb": int(round(float(asset.get("size", 0)) / 1_000_000.0)),
		"current": tag == current_tag,
	}


## "Built on Update 8" from a test release's text ("Built on Update 8." line), else "Test build".
static func _built_on(body: String) -> String:
	for line: String in body.split("\n"):
		var l: String = line.strip_edges()
		if l.begins_with("Built on "):
			return l.trim_suffix(".")
	return "Test build"


## The first "- note" line of a release's text: the card's one-line description.
static func _first_note(body: String) -> String:
	for line: String in body.split("\n"):
		var l: String = line.strip_edges()
		if l.begins_with("- "):
			return l.substr(2)
	return ""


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
	if not await fetch_releases():
		_finish("Couldn't check for updates. Playing this version.")
		return
	var current: String = CrashReporter.build_version()
	var channel: String = channel_of(current)
	var release: Dictionary = pick_for_channel(releases, channel)
	var ended: String = ""
	if release.is_empty() and not channel.is_empty():
		# This test has ended: go back to the main release.
		release = pick_latest_playtest(releases)
		ended = Changelog.build_title()
	if release.is_empty():
		_finish("")
		return
	var tag: String = release.get("tag_name", "")
	if tag == current:
		_finish("")
		return
	# Loop guard: never auto-install the same release twice in a row.
	var state := ConfigFile.new()
	state.load(STATE_PATH)
	if str(state.get_value("update", "last_installed", "")) == tag:
		_finish("Update %s didn't take (still running %s). Playing this version." % [tag, current])
		return
	if not ended.is_empty():
		status_changed.emit("%s has ended. Moving you back to the main release..." % ended)
	var err: String = await _download_and_restart(release, PackedStringArray())
	_finish(err)


## Switches to the release with `tag` (from the Versions card or a host's version), then
## restarts into it, passing `user_args` (e.g. ["--join=IP"]) to the new run. Returns an
## error message, or never returns because the game restarts.
func switch_to(tag: String, user_args: PackedStringArray = PackedStringArray()) -> String:
	if busy:
		return "Already downloading."
	if not can_update():
		return "Only downloaded builds can switch versions."
	busy = true
	if releases.is_empty() and not await fetch_releases():
		busy = false
		return "Couldn't reach GitHub."
	var release: Dictionary = {}
	for r: Variant in releases:
		if typeof(r) == TYPE_DICTIONARY and str(r.get("tag_name", "")) == tag:
			release = r
	if release.is_empty():
		busy = false
		return "That version isn't available any more."
	var err: String = await _download_and_restart(release, user_args)
	busy = false
	return err


## Gets the release list from GitHub into `releases`. Returns false on failure.
func fetch_releases() -> bool:
	if _fetching:
		var ok: bool = await releases_loaded
		return ok
	_fetching = true
	var res: Dictionary = await _http_get("https://api.github.com/repos/%s/releases?per_page=100" % REPO, true)
	_fetching = false
	var parsed: Variant = JSON.parse_string(res.body.get_string_from_utf8()) if res.ok else null
	if typeof(parsed) == TYPE_ARRAY:
		releases = parsed
	var ok2: bool = typeof(parsed) == TYPE_ARRAY
	if not ok2:
		push_warning("[update] release list failed: %s" % res.error)
	releases_loaded.emit(ok2)
	return ok2


## Downloads and installs `release`, then restarts. Returns an error message on failure.
func _download_and_restart(release: Dictionary, user_args: PackedStringArray) -> String:
	var tag: String = release.get("tag_name", "")
	var asset: Dictionary = pick_zip_asset(release)
	if asset.is_empty():
		return "%s has no zip. Playing this version." % tag
	var size: int = int(asset.get("size", 0))
	status_changed.emit("Downloading %s (%d MB)..." % [_name_of(release), size / 1_000_000])
	# The API asset URL works with or without a token; it redirects to the file.
	var dl: Dictionary = await _http_get(str(asset.get("url", "")), false, ZIP_PATH, size)
	if not dl.ok:
		return "Download failed (%s). Playing this version." % dl.error
	status_changed.emit("Installing %s..." % _name_of(release))
	var err: String = _install(ProjectSettings.globalize_path(ZIP_PATH), OS.get_executable_path().get_base_dir())
	DirAccess.remove_absolute(ProjectSettings.globalize_path(ZIP_PATH))
	if not err.is_empty():
		return "Couldn't install it (%s). Playing this version." % err
	var state := ConfigFile.new()
	state.load(STATE_PATH)
	state.set_value("update", "last_installed", tag)
	state.save(STATE_PATH)
	status_changed.emit("Restarting into %s..." % _name_of(release))
	# This run ends cleanly here; the new exe must not find its lock and think it crashed.
	CrashReporter.release_lock()
	var args: PackedStringArray = OS.get_cmdline_args()
	if not user_args.is_empty():
		args.append("--")
		args.append_array(user_args)
	var pid: int = OS.create_process(OS.get_executable_path(), args)
	if pid <= 0:
		return "Installed, but the game couldn't restart itself. Close it and open StandGame.exe again."
	get_tree().quit()
	return ""


static func _name_of(release: Dictionary) -> String:
	var n: String = str(release.get("name", "")).strip_edges()
	return n if not n.is_empty() and not n.begins_with("Playtest ") else str(release.get("tag_name", ""))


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
func _http_get(url: String, api: bool, download_path: String = "", expected_size: int = 0) -> Dictionary:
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
	if not download_path.is_empty():
		_download = http
		_download.set_meta(&"expected", expected_size)
	var r: Array = await http.request_completed
	_download = null
	http.queue_free()
	var result: int = r[0]
	var code: int = r[1]
	if result != HTTPRequest.RESULT_SUCCESS:
		return {"ok": false, "body": PackedByteArray(), "error": "network error %d" % result}
	if code < 200 or code >= 300:
		return {"ok": false, "body": PackedByteArray(), "error": "HTTP %d" % code}
	return {"ok": true, "body": r[3], "error": ""}


func _process(_delta: float) -> void:
	if _download != null:
		var total: int = _download.get_body_size()
		progress.emit(_download.get_downloaded_bytes(), total if total > 0 else int(_download.get_meta(&"expected", 0)))


func _token() -> String:
	var cfg := ConfigFile.new()
	if cfg.load(TOKEN_CONFIG) != OK:
		return ""
	return str(cfg.get_value("github", "token", "")).strip_edges()
