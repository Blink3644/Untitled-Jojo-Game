extends Node
## Notices when the game crashed and sends its log, if the player agrees. Also sends
## manual feedback (pause menu).
##
## A crashed game can't run any code, so the game starts a hidden copy of itself as a
## watcher (like Unity's crash handler): `--headless -- --crash-watch=<pid>`. The game
## writes a lock file at startup, a background thread rewrites it with a counter every
## second (a heartbeat that keeps going even if the main thread stalls on a long load),
## and a clean exit deletes it. If the lock stops changing for STALE_BEATS seconds of the
## watcher's own time, the game died, and the watcher opens a small window
## (`-- --crash-popup`) that asks to send the report right away. (OS.is_process_running
## only knows a process's own children, so it can't watch the parent.)
## Helpers log to their own file (crash_helper.log), so the crashed run's log stays
## user://logs/godot.log and isn't rotated away.
## Fallback when no watcher ran: if the lock is still there at the next launch, the main
## menu asks instead, with Godot's newest rotated log.
##
## Where reports go: a small relay (tools/feedback_relay/) that opens a GitHub issue. The relay
## holds the GitHub token, so none is ever in the game. Every report is also saved to
## user://feedback/ first. No relay, or a failed send: the player gets a prefilled GitHub
## issue and the log on the clipboard.

signal report_sent(ok: bool, message: String)

const LOCK_PATH: String = "user://running.lock"
const CURRENT_LOG: String = "user://logs/godot.log"
const HELPER_LOG: String = "user://logs/crash_helper.log"
const WATCH_INTERVAL_S: float = 1.0
const BEAT_MS: int = 1000
## Checks in a row (one a second) with no new heartbeat before the watcher calls it a
## crash. Counting checks, not clock time, means waking from sleep doesn't look like one.
const STALE_BEATS: int = 5
const POPUP_SIZE := Vector2i(600, 420)
const LOG_DIR: String = "user://logs"
const CONFIG_NAME: String = "crash_report.cfg"
const ISSUE_URL: String = "https://github.com/Blink3644/untitled-jojo-game/issues/new"
## The relay caps the log; the end of the log is where the crash is.
const MAX_LOG_BYTES: int = 60_000
const MAX_NOTE_CHARS: int = 4000
const FEEDBACK_DIR: String = "user://feedback"
## The deployed tools/feedback_relay/ Worker (public, safe to commit). Empty = GitHub issue fallback.
const RELAY_URL: String = "https://stand-game-feedback.blink07702508.workers.dev"
## A GitHub issue URL can't hold much text.
## A GitHub issue URL over ~8 KB is rejected, and encoding roughly triples the size.
const MAX_ISSUE_LOG_CHARS: int = 1500

## Path of the crashed run's log, or "" if the last run ended cleanly.
var pending_log_path: String = ""

## "watch" or "popup" when this process is a crash helper, else "".
var helper_mode: String = ""

var _enabled: bool = false
var _watch_pid: int = 0
var _last_beat: String = ""
var _stale: int = 0
var _beat_thread: Thread
var _beat_stop: bool = false
var _test_watch: bool = false
var _next_check_ms: int = 0


func _ready() -> void:
	var args: Dictionary[String, String] = NetCodec.parse_user_args(OS.get_cmdline_user_args())
	if args.has("crash-watch"):
		_start_watcher(args["crash-watch"].to_int())
		return
	if args.has("crash-popup"):
		# Set now, not in the deferred call: the main menu's _ready checks it before then,
		# and would otherwise run the updater and restart over the popup.
		helper_mode = "popup"
		_show_crash_popup.call_deferred()
		return
	set_process(false)
	# The editor's Stop button kills the game, which would look like a crash every time.
	# Dev: --test-crash-watch turns it on anyway, to test the watcher without an export.
	_test_watch = args.has("test-crash-watch")
	_enabled = (not OS.has_feature("editor") or _test_watch) and DisplayServer.get_name() != "headless"
	if not _enabled:
		return
	if FileAccess.file_exists(LOCK_PATH):
		pending_log_path = newest_rotated_log(LOG_DIR)
		print("[crash] the last run didn't exit cleanly; its log: %s" % pending_log_path.get_file())
	_write_beat(0)
	print("[game] version %s, %s, GPU: %s (%s)" % [
		build_version(), OS.get_name(), RenderingServer.get_video_adapter_name(),
		" ".join(OS.get_video_adapter_driver_info())])
	_beat_thread = Thread.new()
	_beat_thread.start(_beat_loop)
	_launch_watcher()


## Heartbeat thread: rewrites the lock until a clean exit stops it.
func _beat_loop() -> void:
	var n: int = 0
	while not _beat_stop:
		OS.delay_msec(BEAT_MS)
		n += 1
		if not _beat_stop:
			_write_beat(n)


static func _write_beat(n: int) -> void:
	var f := FileAccess.open(LOCK_PATH, FileAccess.WRITE)
	if f != null:
		# The pid first, so a watcher can tell its own game from a newer run.
		f.store_string("%d %d %s" % [OS.get_process_id(), n, Time.get_datetime_string_from_system()])


func _exit_tree() -> void:
	release_lock()


## Marks this run as cleanly ended: stops the heartbeat and deletes the lock. The updater
## calls it before starting the new exe, which would otherwise find this run's lock, report
## a crash, and later lose its own lock when this run's _exit_tree deleted it.
func release_lock() -> void:
	if _beat_thread != null:
		# Stop the heartbeat first, or it could write the lock again after it's deleted.
		_beat_stop = true
		_beat_thread.wait_to_finish()
		_beat_thread = null
	if _enabled and helper_mode.is_empty():
		DirAccess.remove_absolute(ProjectSettings.globalize_path(LOCK_PATH))
		_enabled = false


func has_pending_report() -> bool:
	return not pending_log_path.is_empty()


func dismiss_report() -> void:
	pending_log_path = ""


## Sends the pending crash report, with the player's note if any. Emits report_sent when done.
func send_report(player_name: String, note: String = "", include_log: bool = true) -> void:
	var summary: String = "Crash report from %s. Version %s, %s, GPU %s." % [
		player_name, build_version(), OS.get_name(), RenderingServer.get_video_adapter_name()]
	_send(summary, note, read_log_tail(pending_log_path, MAX_LOG_BYTES) if include_log else "",
		"crash.log", "Crash report", "Crash report sent. Thanks!", true)


## Sends a note from the player (pause menu Feedback), with this run's log if they allow it.
func send_feedback(player_name: String, note: String, include_log: bool) -> void:
	var summary: String = "Feedback from %s. Version %s, %s, GPU %s." % [
		player_name, build_version(), OS.get_name(), RenderingServer.get_video_adapter_name()]
	_send(summary, note, read_log_tail(CURRENT_LOG, MAX_LOG_BYTES) if include_log else "",
		"game.log", "Feedback", "Sent. Thanks!", false)


func _send(summary: String, note: String, log_text: String, file_name: String, issue_title: String,
		done_text: String, is_crash: bool) -> void:
	var content: String = summary
	if not note.is_empty():
		content += "\n> " + note.left(MAX_NOTE_CHARS).replace("\n", "\n> ")
	# Always keep a local copy first, so a failed send never loses the report.
	var saved: String = save_local_copy(content, log_text, is_crash)
	var relay: String = relay_url()
	if relay.is_empty():
		_open_github_issue(content, log_text, issue_title, is_crash)
		return
	var payload: String = JSON.stringify({
		"v": 1,
		"kind": "crash" if is_crash else "feedback",
		"title": issue_title,
		"summary": summary,
		"note": note.left(MAX_NOTE_CHARS),
		"log": log_text,
		"log_name": file_name,
	})
	var http := HTTPRequest.new()
	add_child(http)
	http.timeout = 20.0
	http.request_completed.connect(func(result: int, code: int, _h: PackedStringArray, _b: PackedByteArray) -> void:
		http.queue_free()
		if result == HTTPRequest.RESULT_SUCCESS and code >= 200 and code < 300:
			if is_crash:
				dismiss_report()
			report_sent.emit(true, done_text)
		else:
			report_sent.emit(false, "Couldn't send (error %d / HTTP %d). A copy is saved at %s. Opening a GitHub issue instead." % [result, code, saved])
			_open_github_issue(content, log_text, issue_title, is_crash))
	var err: Error = http.request(relay, PackedStringArray(["Content-Type: application/json"]), HTTPClient.METHOD_POST, payload)
	if err != OK:
		http.queue_free()
		_open_github_issue(content, log_text, issue_title, is_crash)


## Writes the report to user://feedback/ and returns the real path. Returns "" if it can't.
static func save_local_copy(content: String, log_text: String, is_crash: bool) -> String:
	DirAccess.make_dir_recursive_absolute(FEEDBACK_DIR)
	var stamp: String = Time.get_datetime_string_from_system().replace(":", "-")
	var path: String = "%s/%s_%s.txt" % [FEEDBACK_DIR, stamp, "crash" if is_crash else "feedback"]
	var f := FileAccess.open(path, FileAccess.WRITE)
	if f == null:
		return ""
	f.store_string(content + "\n\n--- log ---\n" + log_text)
	f.close()
	return ProjectSettings.globalize_path(path)


func _open_github_issue(summary: String, log_text: String, title: String, is_crash: bool) -> void:
	var body: String = summary
	if not log_text.is_empty():
		DisplayServer.clipboard_set(log_text)
		body += "\n\nThe full log is on your clipboard: paste it below this line if there's room.\n\n```\n%s\n```" % log_text.right(MAX_ISSUE_LOG_CHARS)
	OS.shell_open("%s?title=%s&body=%s" % [ISSUE_URL, title.uri_encode(), body.uri_encode()])
	if is_crash:
		dismiss_report()
	report_sent.emit(true, "Opened a GitHub issue. Press Submit there to send it.")


# --- Crash watcher and popup ---------------------------------------------------

## Game: starts the hidden watcher copy of this exe. Exported builds only.
func _launch_watcher() -> void:
	if not OS.has_feature("template") and not _test_watch:
		return
	var pid: int = OS.create_process(OS.get_executable_path(), _helper_args(PackedStringArray(["--headless"]), "--crash-watch=%d" % OS.get_process_id()))
	if pid <= 0:
		print("[crash] couldn't start the crash watcher; a crash will be reported on the next launch")


static func _helper_args(engine_args: PackedStringArray, user_arg: String) -> PackedStringArray:
	var out := engine_args.duplicate()
	out.append_array(["--log-file", ProjectSettings.globalize_path(HELPER_LOG)])
	if not OS.has_feature("template"):
		# Not exported: the engine binary needs to be told where the project is.
		out.append_array(["--path", ProjectSettings.globalize_path("res://")])
	out.append_array(["--", user_arg])
	return out


## Watcher: idles until the game's process is gone, then checks whether it exited cleanly.
func _start_watcher(pid: int) -> void:
	helper_mode = "watch"
	_watch_pid = pid
	Engine.max_fps = 5
	OS.low_processor_usage_mode = true
	set_process(true)


func _process(_delta: float) -> void:
	if helper_mode != "watch":
		return
	# Frame delta is unreliable at this frame rate in headless mode; use the clock.
	var now: int = Time.get_ticks_msec()
	if now < _next_check_ms:
		return
	_next_check_ms = now + roundi(WATCH_INTERVAL_S * 1000.0)
	if not FileAccess.file_exists(LOCK_PATH):
		get_tree().quit()  # The game exited cleanly.
		return
	var beat: String = FileAccess.get_file_as_string(LOCK_PATH)
	if not beat.is_empty() and beat.get_slice(" ", 0) != str(_watch_pid):
		get_tree().quit()  # A newer run (an update restart) owns the lock now; ours exited.
		return
	if beat != _last_beat:
		_last_beat = beat
		_stale = 0
		return
	_stale += 1
	if _stale >= STALE_BEATS:
		print("[crash] the game (pid %d) stopped without exiting cleanly; opening the report window" % _watch_pid)
		OS.create_process(OS.get_executable_path(), _helper_args(
			PackedStringArray(["--resolution", "%dx%d" % [POPUP_SIZE.x, POPUP_SIZE.y]]), "--crash-popup"))
		get_tree().quit()


## Popup: the small "The game crashed" window, right after the crash.
func _show_crash_popup() -> void:
	helper_mode = "popup"
	pending_log_path = CURRENT_LOG
	var window: Window = get_tree().root
	window.title = "Crash report"
	window.size = POPUP_SIZE
	window.move_to_center()
	DisplayServer.window_move_to_foreground()
	var layer := CanvasLayer.new()
	layer.layer = 100
	add_child(layer)
	var bg := ColorRect.new()
	bg.color = Color(0.06, 0.04, 0.08)
	bg.set_anchors_preset(Control.PRESET_FULL_RECT)
	layer.add_child(bg)
	var panel := ReportPanel.new("THE GAME CRASHED", "Send the report so it can be fixed.",
		"What were you doing when it crashed? (optional)", "SEND", "DON'T SEND")
	layer.add_child(panel)
	panel.focus_send()
	var settings := MenuSettings.load_from()
	panel.send_pressed.connect(func(note: String, include_log: bool) -> void:
		panel.set_busy(true)
		panel.set_status("Sending...")
		send_report(settings.player_name if not settings.player_name.is_empty() else NetCodec.DEFAULT_NAME, note, include_log))
	report_sent.connect(func(_ok: bool, message: String) -> void:
		panel.set_status(message)
		await get_tree().create_timer(1.5).timeout
		_finish_popup())
	panel.cancel_pressed.connect(_finish_popup)


func _finish_popup() -> void:
	# Handled now, so the next launch doesn't ask again.
	DirAccess.remove_absolute(ProjectSettings.globalize_path(LOCK_PATH))
	get_tree().quit()


## "abc1234" from version.txt next to the exe, or "dev" when running from the editor.
static func build_version() -> String:
	var path: String = OS.get_executable_path().get_base_dir().path_join("version.txt")
	if not FileAccess.file_exists(path):
		return "dev"
	return FileAccess.get_file_as_string(path).strip_edges()


## Relay URL from crash_report.cfg next to the exe (key relay_url), else RELAY_URL, else "".
static func relay_url() -> String:
	var cfg := ConfigFile.new()
	var url: String = RELAY_URL
	if cfg.load(OS.get_executable_path().get_base_dir().path_join(CONFIG_NAME)) == OK:
		url = str(cfg.get_value("report", "relay_url", url)).strip_edges()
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
