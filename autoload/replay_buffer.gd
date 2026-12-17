extends Node
## Playtest replay: the game always keeps the last CLIP_SECONDS of what's on screen, and
## the save_clip key (F8, controller Share) writes them out with the game log and a
## per-tick fighter trace, so a bug report shows exactly what happened.
##
## Kept cheap so it can run during every match:
## - The GPU shrinks the screen into a small SubViewport (one textured quad, a few
##   microseconds), so only ~2 MB a frame crosses to the CPU instead of a full 1440p image.
## - The copy back is asynchronous (RenderingDevice.texture_get_data_async), so the
##   render thread never waits on it the way Viewport.get_image() does.
## - JPEG compression runs on worker threads; if they fall behind, frames are skipped
##   instead of slowing the game.
## Needs the Forward+ or Mobile renderer (a RenderingDevice). Safe Mode's OpenGL renderer
## has none, so the key then says clips are off.
##
## Output: user://clips/<date_time>/ with replay.avi (Motion-JPEG, plays in Windows Media
## Player and VLC), game.log, fighters.txt and info.txt. Only the newest KEEP_CLIPS stay.

const CLIP_SECONDS: float = 15.0
const FPS: int = 30
## Height of the saved video; width follows the window's shape.
const HEIGHT: int = 540
const JPG_QUALITY: float = 0.8
## Frames waiting for compression before new ones are skipped (slow-PC guard).
const MAX_ENCODING: int = 6
const KEEP_CLIPS: int = 20
const CLIP_DIR: String = "user://clips"
const CURRENT_LOG: String = "user://logs/godot.log"
const TOAST_S: float = 2.6

## Ring buffer of compressed frames. Slots are written by worker threads under _mutex.
const CAPACITY: int = int(CLIP_SECONDS * FPS) + FPS

var enabled: bool = false
## Why clips are off, shown when the key is pressed ("" when on).
var off_reason: String = ""

var _rd: RenderingDevice
var _view: SubViewport
var _rect: TextureRect
var _rendered: bool = false
## When the small view last drew (ms, game time): the frame the next read-back returns.
var _drawn_ms: int = 0
var _drawn_t: float = 0.0
var _next_ms: int = 0
var _mutex := Mutex.new()
var _jpgs: Array[PackedByteArray] = []
var _times: PackedInt64Array = PackedInt64Array()
var _game_t: PackedFloat32Array = PackedFloat32Array()
var _sizes: Array[Vector2i] = []
var _slot: int = 0
var _encoding: int = 0
var _tasks: Array[int] = []
## Fighter trace: one entry per physics tick, newest last.
var _trace: Array[Array] = []
var _saving: bool = false
var _save_thread: Thread
var _toast: Toast
## Main-thread time this buffer costs (µs) and frames counted, for info.txt.
var _cost_us: int = 0
var _cost_frames: int = 0
var _quit_after_save: bool = false


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	_toast = Toast.new()
	add_child(_toast)
	_jpgs.resize(CAPACITY)
	_times.resize(CAPACITY)
	_times.fill(-1)
	_game_t.resize(CAPACITY)
	_sizes.resize(CAPACITY)
	# Autoloads start in order; CrashReporter sets helper_mode in its own _ready.
	_start.call_deferred()


func _start() -> void:
	var args: Dictionary[String, String] = NetCodec.parse_user_args(OS.get_cmdline_user_args())
	if DisplayServer.get_name() == "headless" or not CrashReporter.helper_mode.is_empty():
		off_reason = "No window"
	elif args.has("no-replay"):
		off_reason = "Clips are turned off (--no-replay)"
	else:
		_rd = RenderingServer.get_rendering_device()
		if _rd == null:
			off_reason = "Clips need the normal renderer (not Safe Mode)"
	enabled = off_reason.is_empty()
	set_process(enabled)
	set_physics_process(enabled)
	if not enabled:
		if off_reason != "No window":
			print("[clip] replay buffer off: %s" % off_reason)
		return
	_view = SubViewport.new()
	_view.disable_3d = true
	_view.transparent_bg = false
	_view.gui_disable_input = true
	_view.render_target_update_mode = SubViewport.UPDATE_DISABLED
	_rect = TextureRect.new()
	_rect.texture = get_viewport().get_texture()
	_rect.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	_rect.stretch_mode = TextureRect.STRETCH_SCALE
	_rect.texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR
	_view.add_child(_rect)
	add_child(_view)
	get_viewport().size_changed.connect(_fit)
	_fit()
	# Dev: --clip-test=S saves a clip after S seconds and quits (automated checks).
	if args.has("clip-test"):
		get_tree().create_timer(args["clip-test"].to_float(), true, false, true).timeout.connect(func() -> void:
			_quit_after_save = true
			if save_clip().is_empty():
				get_tree().quit(1))
	print("[clip] replay buffer on: last %d s at %d fps, %s, key F8" % [int(CLIP_SECONDS), FPS, str(_view.size)])


## Keeps the small copy the same shape as the window (even sizes, for video players).
func _fit() -> void:
	var win: Vector2i = get_viewport().get_visible_rect().size
	if win.x <= 0 or win.y <= 0:
		return
	var h: int = mini(HEIGHT, win.y)
	var w: int = int(round(h * float(win.x) / win.y / 2.0)) * 2
	_view.size = Vector2i(w, h - h % 2)
	_rect.size = Vector2(_view.size)
	_rendered = false


func _process(_delta: float) -> void:
	var t0: int = Time.get_ticks_usec()
	_capture()
	_cost_us += Time.get_ticks_usec() - t0
	_cost_frames += 1


func _capture() -> void:
	_reap_tasks()
	var now: int = Time.get_ticks_msec()
	if now < _next_ms:
		return
	# Steady 30 a second; after a long stall, don't burst to catch up.
	_next_ms = maxi(_next_ms + 1000 / FPS, now - 100)
	_mutex.lock()
	var busy: bool = _encoding >= MAX_ENCODING
	_mutex.unlock()
	# Read back what the small view drew on the last tick, then let it draw again. The
	# copy shows the previous frame, which is fine for a replay.
	if _rendered and not busy and not _saving:
		var tex: RID = RenderingServer.texture_get_rd_texture(_view.get_texture().get_rid())
		if tex.is_valid():
			_rd.texture_get_data_async(tex, 0, _on_frame_data.bind(_drawn_ms, _drawn_t, _view.size))
	_view.render_target_update_mode = SubViewport.UPDATE_ONCE
	_rendered = true
	_drawn_ms = now
	_drawn_t = Engine.get_physics_frames() / float(FighterSim.TICK_RATE)


func _on_frame_data(data: PackedByteArray, at_ms: int, game_t: float, size: Vector2i) -> void:
	var t0: int = Time.get_ticks_usec()
	_queue_encode(data, at_ms, game_t, size)
	_cost_us += Time.get_ticks_usec() - t0


func _queue_encode(data: PackedByteArray, at_ms: int, game_t: float, size: Vector2i) -> void:
	if data.size() != size.x * size.y * 4:
		return
	var slot: int = _slot
	_slot = (_slot + 1) % CAPACITY
	_mutex.lock()
	_encoding += 1
	_times[slot] = -1  # not readable until the new frame is in
	_mutex.unlock()
	_tasks.append(WorkerThreadPool.add_task(func() -> void:
		var img := Image.create_from_data(size.x, size.y, false, Image.FORMAT_RGBA8, data)
		var jpg: PackedByteArray = img.save_jpg_to_buffer(JPG_QUALITY)
		_mutex.lock()
		_jpgs[slot] = jpg
		_times[slot] = at_ms
		_game_t[slot] = game_t
		_sizes[slot] = size
		_encoding -= 1
		_mutex.unlock()))


## Worker tasks must be waited on once to free them; finished ones return at once.
func _reap_tasks(all: bool = false) -> void:
	var i: int = 0
	while i < _tasks.size():
		if all or WorkerThreadPool.is_task_completed(_tasks[i]):
			WorkerThreadPool.wait_for_task_completion(_tasks[i])
			_tasks.remove_at(i)
		else:
			i += 1


func _physics_process(_delta: float) -> void:
	var arena := get_tree().current_scene as Arena
	if arena == null:
		if not _trace.is_empty():
			_trace.clear()
		return
	var row: Array = [Engine.get_physics_frames()]
	for p: Player in arena.get_players():
		var s: FighterState = p.fight
		row.append([p.display_name, p.peer_id, p.global_position, s.action, s.frame, s.hp, s.stamina, s.stun, s.hamon, s.combo])
	_trace.append(row)
	if _trace.size() > int(CLIP_SECONDS * FighterSim.TICK_RATE):
		_trace.pop_front()


func _unhandled_input(event: InputEvent) -> void:
	if event.is_action_pressed(&"save_clip") and not event.is_echo():
		get_viewport().set_input_as_handled()
		save_clip()


## Saves the buffer to a new folder in user://clips. Returns the folder, or "".
func save_clip() -> String:
	if not enabled:
		_toast.show_text("Clips are off", off_reason, false)
		return ""
	if _saving:
		return ""
	_reap_tasks(true)  # finish frames still compressing (a few ms)
	var frames: Array[PackedByteArray] = []
	var first_t: float = 0.0
	var last_t: float = 0.0
	var size: Vector2i = _view.size
	_mutex.lock()
	var order: Array[int] = []
	var newest: int = 0
	for i: int in CAPACITY:
		if _times[i] >= 0 and _sizes[i] == size:
			order.append(i)
			newest = maxi(newest, _times[i])
	order.sort_custom(func(a: int, b: int) -> bool: return _times[a] < _times[b])
	var start_ms: int = newest - int(CLIP_SECONDS * 1000.0)
	# Resample to a steady frame rate: a slow stretch repeats the last frame, so the
	# video keeps real-time pacing.
	var k: int = 0
	while k < order.size() and _times[order[k]] < start_ms:
		k += 1
	if k < order.size():
		first_t = _game_t[order[k]]
		var t: float = _times[order[k]]
		while t <= newest:
			while k + 1 < order.size() and _times[order[k + 1]] <= t:
				k += 1
			frames.append(_jpgs[order[k]])
			last_t = _game_t[order[k]]
			t += 1000.0 / FPS
	_mutex.unlock()
	if frames.is_empty():
		_toast.show_text("Nothing to save yet", "", false)
		return ""
	var stamp: String = Time.get_datetime_string_from_system().replace(":", "-").replace("T", "_")
	var dir: String = CLIP_DIR.path_join(stamp)
	DirAccess.make_dir_recursive_absolute(dir)
	var info: String = _info_text(frames.size(), size, first_t, last_t)
	var trace: String = _trace_text()
	print("[clip] saving %d frames (t=%.2f to %.2f) to %s" % [frames.size(), first_t, last_t, ProjectSettings.globalize_path(dir)])
	_saving = true
	_toast.show_text("Saving clip...", "", true)
	if _save_thread != null:
		_save_thread.wait_to_finish()
	_save_thread = Thread.new()
	_save_thread.start(_write_clip.bind(dir, frames, size, info, trace))
	return dir


## Runs on its own thread: the video is ~10-20 MB, too slow to write on the main one.
func _write_clip(dir: String, frames: Array[PackedByteArray], size: Vector2i, info: String, trace: String) -> void:
	var err: Error = AviWriter.write(dir.path_join("replay.avi"), frames, size.x, size.y, FPS)
	_store(dir.path_join("info.txt"), info)
	_store(dir.path_join("fighters.txt"), trace)
	_store(dir.path_join("game.log"), FileAccess.get_file_as_string(CURRENT_LOG))
	ClipFolders.prune(CLIP_DIR, KEEP_CLIPS)
	_saved.call_deferred(dir, err)


func _saved(dir: String, err: Error) -> void:
	_saving = false
	if err != OK:
		if _quit_after_save:
			get_tree().quit(1)
		push_warning("[clip] video failed: %s" % error_string(err))
		_toast.show_text("Clip failed", error_string(err), false)
		return
	print("[clip] saved %s" % ProjectSettings.globalize_path(dir))
	_toast.show_text("Clip saved", "Last %d seconds + game log" % int(CLIP_SECONDS), false)
	if _quit_after_save:
		# Leave the tag up a moment, so a --record run shows it.
		get_tree().create_timer(1.0, true, false, true).timeout.connect(get_tree().quit)


static func _store(path: String, text: String) -> void:
	var f := FileAccess.open(path, FileAccess.WRITE)
	if f != null:
		f.store_string(text)


func _info_text(frame_count: int, size: Vector2i, first_t: float, last_t: float) -> String:
	var lines: PackedStringArray = []
	lines.append("Saved %s" % Time.get_datetime_string_from_system(false, true))
	lines.append("Build %s, %s, %s" % [CrashReporter.build_version(), OS.get_name(), RenderingServer.get_video_adapter_name()])
	lines.append("Video: replay.avi, %d frames at %d fps, %dx%d" % [frame_count, FPS, size.x, size.y])
	lines.append("Game time t=%.2f to t=%.2f (same clock as the [fight] lines in game.log)" % [first_t, last_t])
	lines.append("Video frame N is at about t=%.2f + N/%d" % [first_t, FPS])
	lines.append("FPS now: %d" % Engine.get_frames_per_second())
	lines.append("Replay buffer main-thread cost: %.3f ms a frame on average" % (_cost_us / 1000.0 / maxi(1, _cost_frames)))
	var arena := get_tree().current_scene as Arena
	lines.append("Scene: %s" % (get_tree().current_scene.name if get_tree().current_scene != null else "none"))
	if Lobby.is_online():
		lines.append("Me: %s (%s)" % [Lobby.local_name, "host" if multiplayer.is_server() else "client"])
		for peer: int in Lobby.players:
			lines.append("Player %s (peer %d) ping %d ms" % [Lobby.players[peer], peer, Lobby.pings.get(peer, 0)])
	if arena == null:
		lines.append("Not in a match: fighters.txt is empty")
	return "\n".join(lines) + "\n"


func _trace_text() -> String:
	var lines: PackedStringArray = ["# One line per fighter per physics tick (60 a second). t = game time, as in game.log.",
		"# t name peer pos action frame hp stamina stun hamon combo"]
	for row: Array in _trace:
		var t: float = int(row[0]) / float(FighterSim.TICK_RATE)
		for i: int in range(1, row.size()):
			var p: Array = row[i]
			var pos: Vector3 = p[2]
			lines.append("t=%.3f %s %d (%.2f %.2f %.2f) %s f%d hp=%d st=%.1f stun=%d hamon=%.1f combo=%d" % [t, p[0], p[1],
				pos.x, pos.y, pos.z, FighterState.Action.keys()[p[3]], p[4], p[5],
				p[6] / float(FighterState.STAMINA_SCALE), p[7], p[8] / float(FighterState.HAMON_SCALE), p[9]])
	return "\n".join(lines) + "\n"


func _exit_tree() -> void:
	_reap_tasks(true)
	if _save_thread != null:
		_save_thread.wait_to_finish()


## Small ink tag at the top of the screen: "Clip saved" and a line under it.
class Toast extends CanvasLayer:
	var _box: PanelContainer
	var _title: Label
	var _sub: Label
	var _tween: Tween

	func _init() -> void:
		layer = 120
		_box = PanelContainer.new()
		var style := StyleBoxFlat.new()
		style.bg_color = Color(PauseMenu.INK, 0.94)
		style.border_color = PauseMenu.PINK
		style.border_width_left = 6
		style.set_content_margin_all(12)
		style.content_margin_left = 18
		style.content_margin_right = 22
		_box.add_theme_stylebox_override(&"panel", style)
		# Centred under the round score, growing both ways to fit its text.
		_box.anchor_left = 0.5
		_box.anchor_right = 0.5
		_box.grow_horizontal = Control.GROW_DIRECTION_BOTH
		_box.offset_top = 96
		_box.mouse_filter = Control.MOUSE_FILTER_IGNORE
		var col := VBoxContainer.new()
		col.add_theme_constant_override(&"separation", 0)
		_box.add_child(col)
		_title = Label.new()
		_title.add_theme_font_size_override(&"font_size", 22)
		_title.add_theme_color_override(&"font_color", PauseMenu.PAPER)
		col.add_child(_title)
		_sub = Label.new()
		_sub.add_theme_font_size_override(&"font_size", 15)
		_sub.add_theme_color_override(&"font_color", Color(PauseMenu.PAPER, 0.7))
		col.add_child(_sub)
		_box.modulate.a = 0.0
		add_child(_box)

	## Shows the tag; `hold` keeps it up until the next call.
	func show_text(title: String, sub: String, hold: bool) -> void:
		_title.text = title
		_sub.text = sub
		_sub.visible = not sub.is_empty()
		_box.offset_left = 0.0
		_box.offset_right = 0.0
		if _tween != null:
			_tween.kill()
		_box.modulate.a = 1.0
		if hold:
			return
		_tween = create_tween()
		_tween.tween_interval(TOAST_S)
		_tween.tween_property(_box, "modulate:a", 0.0, 0.4)
