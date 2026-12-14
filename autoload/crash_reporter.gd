extends Node
## Notices when the last run crashed and sends its log, if the player agrees.
##
## A hard crash can't run any code, so this works on the next launch: a lock file is
## written at startup and removed on a clean exit. If the lock is still there at startup,
## the last run died, and its log is Godot's newest rotated log in user://logs/.
## The main menu asks the player before anything is sent.
##
## Where reports go: a Discord webhook URL from crash_report.cfg next to the exe
## (the build script copies it from the gitignored crash_report.cfg in the project folder).
## No webhook: the player gets a prefilled GitHub issue and the log on the clipboard.

signal report_sent(ok: bool, message: String)

const LOCK_PATH: String = "user://running.lock"
const LOG_DIR: String = "user://logs"
const CONFIG_NAME: String = "crash_report.cfg"
const ISSUE_URL: String = "https://github.com/Blink3644/untitled-jojo-game/issues/new"
## Discord rejects big uploads; the end of the log is where the crash is.
const MAX_LOG_BYTES: int = 400_000
## A GitHub issue URL can't hold much text.
## A GitHub issue URL over ~8 KB is rejected, and encoding roughly triples the size.
const MAX_ISSUE_LOG_CHARS: int = 1500

## Path of the crashed run's log, or "" if the last run ended cleanly.
var pending_log_path: String = ""

var _enabled: bool = false


func _ready() -> void:
	# The editor's Stop button kills the game, which would look like a crash every time.
	_enabled = not OS.has_feature("editor") and DisplayServer.get_name() != "headless"
	if not _enabled:
		return
	if FileAccess.file_exists(LOCK_PATH):
		pending_log_path = newest_rotated_log(LOG_DIR)
		print("[crash] the last run didn't exit cleanly; its log: %s" % pending_log_path.get_file())
	var f := FileAccess.open(LOCK_PATH, FileAccess.WRITE)
	if f != null:
		f.store_string(Time.get_datetime_string_from_system())
	print("[game] version %s, %s, GPU: %s (%s)" % [
		build_version(), OS.get_name(), RenderingServer.get_video_adapter_name(),
		" ".join(OS.get_video_adapter_driver_info())])


func _exit_tree() -> void:
	if _enabled:
		DirAccess.remove_absolute(ProjectSettings.globalize_path(LOCK_PATH))


func has_pending_report() -> bool:
	return not pending_log_path.is_empty()


func dismiss_report() -> void:
	pending_log_path = ""


## Sends the pending report. Emits report_sent when done.
func send_report(player_name: String) -> void:
	var log_text: String = read_log_tail(pending_log_path, MAX_LOG_BYTES)
	var summary: String = "Crash report from %s. Version %s, %s, GPU %s." % [
		player_name, build_version(), OS.get_name(), RenderingServer.get_video_adapter_name()]
	var webhook: String = webhook_url()
	if webhook.is_empty():
		_open_github_issue(summary, log_text)
		return
	var boundary: String = "----StandGameCrash%d" % Time.get_ticks_usec()
	var body: PackedByteArray = build_multipart(boundary, JSON.stringify({"content": summary}), "crash.log", log_text)
	var http := HTTPRequest.new()
	add_child(http)
	http.timeout = 20.0
	http.request_completed.connect(func(result: int, code: int, _h: PackedStringArray, _b: PackedByteArray) -> void:
		http.queue_free()
		if result == HTTPRequest.RESULT_SUCCESS and code >= 200 and code < 300:
			dismiss_report()
			report_sent.emit(true, "Crash report sent. Thanks!")
		else:
			report_sent.emit(false, "Couldn't send the report (error %d / HTTP %d). Opening a GitHub issue instead." % [result, code])
			_open_github_issue(summary, log_text))
	var err: Error = http.request_raw(webhook, PackedStringArray(["Content-Type: multipart/form-data; boundary=" + boundary]), HTTPClient.METHOD_POST, body)
	if err != OK:
		http.queue_free()
		_open_github_issue(summary, log_text)


func _open_github_issue(summary: String, log_text: String) -> void:
	DisplayServer.clipboard_set(log_text)
	var tail: String = log_text.right(MAX_ISSUE_LOG_CHARS)
	var body: String = "%s\n\nThe full log is on your clipboard: paste it below this line if there's room.\n\n```\n%s\n```" % [summary, tail]
	OS.shell_open("%s?title=%s&body=%s" % [ISSUE_URL, "Crash report".uri_encode(), body.uri_encode()])
	dismiss_report()
	report_sent.emit(true, "Opened a GitHub issue with the log. Press Submit there to send it.")


## "abc1234" from version.txt next to the exe, or "dev" when running from the editor.
static func build_version() -> String:
	var path: String = OS.get_executable_path().get_base_dir().path_join("version.txt")
	if not FileAccess.file_exists(path):
		return "dev"
	return FileAccess.get_file_as_string(path).strip_edges()


## Webhook URL from crash_report.cfg next to the exe, or "".
static func webhook_url() -> String:
	var cfg := ConfigFile.new()
	if cfg.load(OS.get_executable_path().get_base_dir().path_join(CONFIG_NAME)) != OK:
		return ""
	var url: String = str(cfg.get_value("report", "webhook_url", "")).strip_edges()
	return url if url.begins_with("https://") else ""


## The newest log Godot rotated at startup (godot<date>.log), which is the previous run's.
static func newest_rotated_log(dir_path: String) -> String:
	var dir := DirAccess.open(dir_path)
	if dir == null:
		return ""
	var best: String = ""
	for f: String in dir.get_files():
		# Rotated names hold a sortable date: godot2026-12-14T12.04.10.log
		if f.begins_with("godot") and f.ends_with(".log") and f != "godot.log" and f > best:
			best = f
	return "" if best.is_empty() else dir_path.path_join(best)


static func read_log_tail(path: String, max_bytes: int) -> String:
	if path.is_empty() or not FileAccess.file_exists(path):
		return "(no log found)"
	var f := FileAccess.open(path, FileAccess.READ)
	if f == null:
		return "(couldn't open the log)"
	var size: int = f.get_length()
	if size > max_bytes:
		f.seek(size - max_bytes)
	return f.get_buffer(mini(size, max_bytes)).get_string_from_utf8()


static func build_multipart(boundary: String, payload_json: String, file_name: String, file_text: String) -> PackedByteArray:
	var out := PackedByteArray()
	out.append_array(("--%s\r\nContent-Disposition: form-data; name=\"payload_json\"\r\nContent-Type: application/json\r\n\r\n%s\r\n" % [boundary, payload_json]).to_utf8_buffer())
	out.append_array(("--%s\r\nContent-Disposition: form-data; name=\"files[0]\"; filename=\"%s\"\r\nContent-Type: text/plain\r\n\r\n" % [boundary, file_name]).to_utf8_buffer())
	out.append_array(file_text.to_utf8_buffer())
	out.append_array(("\r\n--%s--\r\n" % boundary).to_utf8_buffer())
	return out
