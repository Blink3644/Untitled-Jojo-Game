extends Node3D
## M1b voxel tech test entry point.
##
## Command-line options (after `--`):
##   --host            host a world on the settings port
##   --join=IP         join a host
##   --bench           run the scripted benchmark, write JSON to user://, then quit
##   --stages=0,50,200 zombie counts to step through in the benchmark
##   --stage-seconds=8 seconds per stage
##   --physics         zombies use CharacterBody3D against voxel collision
##   --sync-remesh     remesh on the main thread instead of worker threads
##   --voxel-size=0.05 --char-voxel-size=0.03 --zombie-voxel-size=0.05 --chunk-size=32 --no-collision
##   --out=NAME        benchmark output file name (default bench_<role>.json)
## Keys: WASD move, Space jump, LMB punch, Q barrage, E pose, 1-4 zombie count (host), Esc mouse.

const NET_VERSION: int = 2

var settings: VoxelTestSettings
var world: VoxelWorld
var horde: ZombieHorde
var debris: VoxelDebris
var players: Dictionary = {}        # peer id -> TestPlayer
var hero_meshes: Dictionary
var zombie_meshes: Dictionary
var args: Dictionary = {}
var is_host: bool = true
var hud: Label

var _snap_t: float = 0.0
var _net_t: float = 0.0
var _kbps_up: float = 0.0
var _kbps_down: float = 0.0
var _last_carve: Dictionary = {}
var _last_remesh: Dictionary = {}
var _hero_info: Dictionary = {}
var _zombie_info: Dictionary = {}
var _build_info: Dictionary = {}
var _late_join_info: Dictionary = {}

# Benchmark state.
var _bench: bool = false
var _stages: Array[int] = [0, 50, 200]
var _stage_seconds: float = 8.0
var _stage_i: int = -1
var _stage_t: float = 0.0
var _frames := PackedFloat32Array()
var _sim := PackedFloat32Array()
var _render := PackedFloat32Array()
var _remesh_lat := PackedFloat32Array()
var _remesh_worker := PackedFloat32Array()
var _remesh_apply := PackedFloat32Array()
var _carve_sync := PackedFloat32Array()
var _conn := PackedFloat32Array()
var _islands: int = 0
var _bytes_up: int = 0
var _bytes_down: int = 0
var _results: Array = []
var _warmup: int = 0
var _world_hash_at_end: int = 0
var _host_hash: int = 0


func _ready() -> void:
	_parse_args()
	_setup_input()
	settings = (load("res://data/voxel_test_settings.tres") as VoxelTestSettings).duplicate()
	if args.has("sync-remesh"):
		settings.remesh_on_threads = false
	if args.has("voxel-size"):
		settings.voxel_size = String(args["voxel-size"]).to_float()
	if args.has("char-voxel-size"):
		settings.character_voxel_size = String(args["char-voxel-size"]).to_float()
	if args.has("zombie-voxel-size"):
		settings.zombie_voxel_size = String(args["zombie-voxel-size"]).to_float()
	if args.has("chunk-size"):
		settings.chunk_size = String(args["chunk-size"]).to_int()
	if args.has("no-collision"):
		settings.build_collision = false
	_setup_scene()
	_setup_network()
	if _bench:
		Engine.max_fps = 0
		_next_stage()


func _parse_args() -> void:
	for a: String in OS.get_cmdline_user_args():
		var kv: PackedStringArray = a.trim_prefix("--").split("=", true, 1)
		args[kv[0]] = kv[1] if kv.size() > 1 else ""
	_bench = args.has("bench")
	if args.has("stages"):
		_stages.clear()
		for s: String in String(args["stages"]).split(","):
			_stages.push_back(s.to_int())
	if args.has("stage-seconds"):
		_stage_seconds = String(args["stage-seconds"]).to_float()


func _setup_input() -> void:
	var keys := {
		&"move_forward": KEY_W, &"move_back": KEY_S, &"move_left": KEY_A, &"move_right": KEY_D,
		&"jump": KEY_SPACE, &"barrage": KEY_Q, &"pose": KEY_E,
	}
	for action: StringName in keys:
		InputMap.add_action(action)
		var ev := InputEventKey.new()
		ev.physical_keycode = keys[action]
		InputMap.action_add_event(action, ev)
	InputMap.add_action(&"punch")
	var mb := InputEventMouseButton.new()
	mb.button_index = MOUSE_BUTTON_LEFT
	InputMap.action_add_event(&"punch", mb)
	# Controller: left stick, A jump, X punch, Y barrage, B pose.
	var pads := {&"jump": JOY_BUTTON_A, &"punch": JOY_BUTTON_X, &"barrage": JOY_BUTTON_Y, &"pose": JOY_BUTTON_B}
	for action: StringName in pads:
		var jb := InputEventJoypadButton.new()
		jb.button_index = pads[action]
		InputMap.action_add_event(action, jb)
	var axes := {&"move_left": [JOY_AXIS_LEFT_X, -1.0], &"move_right": [JOY_AXIS_LEFT_X, 1.0], &"move_forward": [JOY_AXIS_LEFT_Y, -1.0], &"move_back": [JOY_AXIS_LEFT_Y, 1.0]}
	for action: StringName in axes:
		var jm := InputEventJoypadMotion.new()
		jm.axis = axes[action][0]
		jm.axis_value = axes[action][1]
		InputMap.action_add_event(action, jm)


func _setup_scene() -> void:
	var env := WorldEnvironment.new()
	var e := Environment.new()
	e.background_mode = Environment.BG_COLOR
	e.background_color = Color(0.55, 0.65, 0.8)
	e.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	e.ambient_light_color = Color(0.6, 0.62, 0.7)
	e.ambient_light_energy = 0.6
	e.ssao_enabled = true
	e.tonemap_mode = Environment.TONE_MAPPER_FILMIC
	env.environment = e
	add_child(env)
	var sun := DirectionalLight3D.new()
	sun.rotation = Vector3(deg_to_rad(-55), deg_to_rad(35), 0)
	sun.shadow_enabled = true
	add_child(sun)

	world = VoxelWorld.new()
	world.name = "VoxelWorld"
	add_child(world)
	world.setup(settings)
	_build_info = world.build_all()
	world.remesh_finished.connect(_on_remesh_finished)
	debris = VoxelDebris.new()
	debris.name = "Debris"
	add_child(debris)
	debris.setup(world)

	var mat := GreedyMesher.make_material()
	var t0: int = Time.get_ticks_usec()
	var hero: Dictionary = VoxelModel.build(VoxelModel.Kind.HERO, settings.character_voxel_size, mat)
	_hero_info = {"voxels": hero.voxels, "triangles": hero.triangles, "build_ms": (Time.get_ticks_usec() - t0) / 1000.0, "voxel_size": settings.character_voxel_size}
	hero_meshes = hero.meshes
	t0 = Time.get_ticks_usec()
	var zombie: Dictionary = VoxelModel.build(VoxelModel.Kind.ZOMBIE, settings.zombie_voxel_size, mat)
	_zombie_info = {"voxels": zombie.voxels, "triangles": zombie.triangles, "build_ms": (Time.get_ticks_usec() - t0) / 1000.0, "voxel_size": settings.zombie_voxel_size}
	zombie_meshes = zombie.meshes

	horde = ZombieHorde.new()
	horde.name = "Horde"
	add_child(horde)
	horde.use_physics = args.has("physics")
	horde.setup(settings, zombie_meshes)
	var vs: float = settings.voxel_size
	var wt: float = settings.wall_thickness_m
	horde.floor_y = wt
	horde.bounds_min = Vector3(wt + 0.4, wt, wt + 0.4)
	horde.bounds_max = Vector3(wt + settings.room_size_m.x - 0.4, wt, wt + settings.room_size_m.z - 0.4)

	hud = Label.new()
	hud.position = Vector2(10, 10)
	hud.add_theme_color_override(&"font_color", Color.WHITE)
	hud.add_theme_color_override(&"font_outline_color", Color.BLACK)
	hud.add_theme_constant_override(&"outline_size", 4)
	var layer := CanvasLayer.new()
	layer.add_child(hud)
	add_child(layer)

	if _bench or DisplayServer.get_name() == "headless":
		var cam := Camera3D.new()
		cam.position = room_center() + Vector3(0, 6.5, 7.5)
		add_child(cam)
		cam.look_at(room_center())
		cam.current = true


func room_center() -> Vector3:
	var wt: float = settings.wall_thickness_m
	return Vector3(wt + settings.room_size_m.x * 0.5, wt, wt + settings.room_size_m.z * 0.5)


func random_wall_point() -> Vector3:
	var wt: float = settings.wall_thickness_m
	var r: Vector3 = settings.room_size_m
	var h: float = randf_range(wt + 0.3, wt + r.y - 0.3)
	match randi() % 4:
		0: return Vector3(wt - 0.05, h, wt + randf() * r.z)
		1: return Vector3(wt + r.x + 0.05, h, wt + randf() * r.z)
		2: return Vector3(wt + randf() * r.x, h, wt - 0.05)
	return Vector3(wt + randf() * r.x, h, wt + r.z + 0.05)


# --- networking ----------------------------------------------------------------

func _setup_network() -> void:
	var peer := ENetMultiplayerPeer.new()
	if args.has("join"):
		is_host = false
		var err: int = peer.create_client(String(args["join"]), settings.port)
		if err != OK:
			push_error("join failed: %d" % err)
			get_tree().quit(1)
			return
		multiplayer.multiplayer_peer = peer
		multiplayer.connected_to_server.connect(func() -> void: _spawn_player(multiplayer.get_unique_id(), true))
	elif args.has("host"):
		var err2: int = peer.create_server(settings.port, 4)
		if err2 != OK:
			push_error("host failed: %d" % err2)
			get_tree().quit(1)
			return
		multiplayer.multiplayer_peer = peer
		multiplayer.peer_connected.connect(_on_peer_connected)
		multiplayer.peer_disconnected.connect(_on_peer_disconnected)
		_spawn_player(1, true)
	else:
		_spawn_player(1, true)
		if _bench:
			_spawn_player(2, true)  # second local bot so solo runs still have two fighters


func _spawn_player(id: int, local: bool) -> TestPlayer:
	if players.has(id):
		return players[id]
	var p := TestPlayer.new()
	p.peer_id = id
	p.name = "Player_%d" % id
	p.room_center = room_center()
	p.bot_wall_points = random_wall_point
	add_child(p)
	var tint: Color = Color.WHITE if id == 1 else Color(1.0, 0.75, 0.75)
	p.setup(settings, hero_meshes, local, _bench or (local and DisplayServer.get_name() == "headless"), tint)
	p.global_position = room_center() + Vector3(-1.0 if id == 1 else 1.0, 0.1, 0)
	p.punch_requested.connect(_on_punch_requested)
	players[id] = p
	return p


func _on_peer_connected(id: int) -> void:
	_spawn_player(id, false)
	# Late joiner: send every carve so far. Carving is deterministic, so replaying the log rebuilds the room.
	_send_carve_log.rpc_id(id, NET_VERSION, world.carve_log_bytes())


func _on_peer_disconnected(id: int) -> void:
	if players.has(id):
		players[id].queue_free()
		players.erase(id)


func _on_punch_requested(origin: Vector3, dir: Vector3, radius_scale: float) -> void:
	if is_host:
		_host_punch(origin, dir, radius_scale)
	else:
		_request_punch.rpc_id(1, NET_VERSION, origin, dir, radius_scale)


@rpc("any_peer", "call_remote", "reliable")
func _request_punch(version: int, origin: Vector3, dir: Vector3, radius_scale: float) -> void:
	if not is_host or version != NET_VERSION:
		return
	var sender: int = multiplayer.get_remote_sender_id()
	if not players.has(sender):
		return
	# Host validation: the punch must start near the sender's body.
	if origin.distance_to(players[sender].global_position) > 2.5 or dir.length() < 0.5:
		return
	_host_punch(origin, dir, clampf(radius_scale, 0.25, 1.0))


func _host_punch(origin: Vector3, dir: Vector3, radius_scale: float) -> void:
	var reach: float = 12.0 if _bench else TestPlayer.PUNCH_RANGE
	var hit: Variant = world.raycast(origin, dir, reach)
	if hit == null:
		return
	var r: float = settings.carve_radius_m * radius_scale
	if multiplayer.has_multiplayer_peer() and multiplayer.multiplayer_peer is ENetMultiplayerPeer:
		_do_carve.rpc(NET_VERSION, hit, r)
	else:
		_do_carve(NET_VERSION, hit, r)


@rpc("authority", "call_local", "reliable")
func _do_carve(version: int, at: Vector3, radius: float) -> void:
	if version != NET_VERSION:
		return
	_last_carve = world.carve(at, radius)
	if args.has("debug-carve"):
		print("carve ", Engine.get_process_frames(), " ", _last_carve)
	if _last_carve.get("removed", 0) > 0:
		_carve_sync.push_back(_last_carve.carve_ms + _last_carve.connectivity_ms + _last_carve.queue_ms)
		_conn.push_back(_last_carve.connectivity_ms)
		_islands += _last_carve.islands


@rpc("authority", "call_remote", "reliable")
func _send_carve_log(version: int, data: PackedByteArray) -> void:
	if version != NET_VERSION:
		return
	var t0: int = Time.get_ticks_usec()
	var floats: PackedFloat32Array = data.to_float32_array()
	var i: int = 0
	while i + 3 < floats.size():
		world.carve(Vector3(floats[i], floats[i + 1], floats[i + 2]), floats[i + 3])
		i += 4
	_late_join_info = {"carves": floats.size() / 4, "bytes": data.size(), "replay_queue_ms": (Time.get_ticks_usec() - t0) / 1000.0}


@rpc("any_peer", "call_remote", "unreliable_ordered")
func _submit_state(version: int, data: PackedByteArray) -> void:
	if not is_host or version != NET_VERSION or data.size() != TestPlayer.STATE_BYTES:
		return
	var sender: int = multiplayer.get_remote_sender_id()
	if players.has(sender) and data.decode_u32(0) == sender:
		players[sender].apply_state(data, 0)


@rpc("authority", "call_remote", "unreliable_ordered")
func _snapshot(version: int, zombies: PackedByteArray, player_states: PackedByteArray) -> void:
	if version != NET_VERSION:
		return
	horde.apply_snapshot(zombies, 1.0 / settings.snapshot_hz)
	var me: int = multiplayer.get_unique_id()
	var o: int = 0
	while o + TestPlayer.STATE_BYTES <= player_states.size():
		var id: int = player_states.decode_u32(o)
		if id != me:
			var p: TestPlayer = _spawn_player(id, false)
			p.apply_state(player_states, o)
		o += TestPlayer.STATE_BYTES


@rpc("authority", "call_remote", "reliable")
func _set_horde(version: int, n: int) -> void:
	if version == NET_VERSION:
		horde.set_count(n)


@rpc("authority", "call_remote", "reliable")
func _bench_done(version: int, host_hash: int) -> void:
	if version == NET_VERSION and _bench:
		_world_hash_at_end = hash(world.voxels)
		_host_hash = host_hash
		_finish_bench()


func _networked() -> bool:
	return multiplayer.multiplayer_peer is ENetMultiplayerPeer and multiplayer.multiplayer_peer.get_connection_status() == MultiplayerPeer.CONNECTION_CONNECTED


# --- frame loop ----------------------------------------------------------------

func _process(delta: float) -> void:
	if is_host:
		var targets: Array[Vector3] = []
		for p: TestPlayer in players.values():
			targets.push_back(p.global_position)
		horde.targets = targets
		horde.simulate(delta)
	else:
		horde.interpolate(delta)
	horde.update_render()

	if _networked():
		_snap_t += delta
		var interval: float = 1.0 / settings.snapshot_hz
		if _snap_t >= interval:
			_snap_t = fmod(_snap_t, interval)
			if is_host:
				var states := PackedByteArray()
				for p: TestPlayer in players.values():
					states.append_array(p.encode_state())
				var parts: Array[PackedByteArray] = horde.encode_snapshot()
				for i: int in parts.size():
					_snapshot.rpc(NET_VERSION, parts[i], states if i == 0 else PackedByteArray())
			elif players.has(multiplayer.get_unique_id()):
				_submit_state.rpc_id(1, NET_VERSION, players[multiplayer.get_unique_id()].encode_state())
		_net_t += delta
		if _net_t >= 1.0:
			var host: ENetConnection = (multiplayer.multiplayer_peer as ENetMultiplayerPeer).host
			var up: int = int(host.pop_statistic(ENetConnection.HOST_TOTAL_SENT_DATA))
			var down: int = int(host.pop_statistic(ENetConnection.HOST_TOTAL_RECEIVED_DATA))
			_kbps_up = up * 8.0 / 1000.0 / _net_t
			_kbps_down = down * 8.0 / 1000.0 / _net_t
			if _bench and _stage_i >= 0:
				_bytes_up += up
				_bytes_down += down
			_net_t = 0.0

	if _bench:
		_bench_tick(delta)
	_update_hud(delta)
	_maybe_screenshot()


func _physics_process(_delta: float) -> void:
	if is_host:
		horde.step_physics()


func _unhandled_input(event: InputEvent) -> void:
	if event is InputEventMouseButton and (event as InputEventMouseButton).pressed:
		Input.mouse_mode = Input.MOUSE_MODE_CAPTURED
	if event is InputEventKey and (event as InputEventKey).pressed:
		var k: Key = (event as InputEventKey).physical_keycode
		if k == KEY_ESCAPE:
			Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
		var counts := {KEY_1: 0, KEY_2: 50, KEY_3: 200, KEY_4: 500}
		if is_host and counts.has(k):
			_set_zombies(counts[k])


func _set_zombies(n: int) -> void:
	horde.set_count(n)
	if _networked():
		_set_horde.rpc(NET_VERSION, n)


func _on_remesh_finished(s: Dictionary) -> void:
	_last_remesh = s
	if _bench and _stage_i >= 0:
		_remesh_lat.push_back(s.latency_ms)
		_remesh_worker.push_back(s.worker_ms)
		_remesh_apply.push_back(s.apply_ms)


func _update_hud(delta: float) -> void:
	var lines: PackedStringArray = []
	lines.append("FPS %d  (%.1f ms)   %s" % [Engine.get_frames_per_second(), delta * 1000.0, "HOST" if is_host else "CLIENT"])
	lines.append("Zombies %d %s   sim %.2f ms   anim upload %.2f ms" % [horde.count, "(physics)" if horde.use_physics else "", horde.sim_us / 1000.0, horde.render_us / 1000.0])
	lines.append("World tris %d   draw calls %d" % [world.stats.triangles, Performance.get_monitor(Performance.RENDER_TOTAL_DRAW_CALLS_IN_FRAME)])
	if not _last_remesh.is_empty():
		lines.append("Last hit: %d chunks, latency %.1f ms, mesh %.1f ms (threads %s)" % [_last_remesh.chunks, _last_remesh.latency_ms, _last_remesh.worker_ms, settings.remesh_on_threads])
	if not _last_carve.is_empty() and _last_carve.has("connectivity_ms"):
		lines.append("Connectivity %.1f ms   debris live %d" % [_last_carve.connectivity_ms, debris.live_count()])
	if _networked():
		lines.append("Net up %.0f kbit/s  down %.0f kbit/s" % [_kbps_up, _kbps_down])
	lines.append("WASD move  LMB punch  Q barrage  E pose  1-4 zombies 0/50/200/500")
	hud.text = "\n".join(lines)


## --screenshot=PATH saves the view after --shot-frame frames (default 240). --closeup aims at player 1.
func _maybe_screenshot() -> void:
	if not args.has("screenshot") or DisplayServer.get_name() == "headless":
		return
	if args.has("anim") and players.has(1):
		var pl: TestPlayer = players[1]
		if args["anim"] == "pose":
			pl._pose_left = 99.0
		elif args["anim"] == "barrage":
			pl._barrage_left = 99.0
	if args.has("closeup") and players.has(1):
		var cam: Camera3D = get_viewport().get_camera_3d()
		var p: TestPlayer = players[1]
		var fwd := Vector3(sin(p.rotation.y), 0, cos(p.rotation.y))
		cam.global_position = p.global_position + Vector3(0, 1.5, 0) + fwd * 2.6 + fwd.cross(Vector3.UP) * 1.2
		cam.look_at(p.global_position + Vector3(0, 1.1, 0))
	if Engine.get_process_frames() == int(args.get("shot-frame", "240")):
		var img: Image = get_viewport().get_texture().get_image()
		img.save_png(String(args["screenshot"]))
		print("Screenshot saved: ", args["screenshot"])
		if not _bench:
			get_tree().quit()


# --- benchmark -----------------------------------------------------------------

func _next_stage() -> void:
	if _stage_i >= 0:
		_results.push_back(_stage_result())
	_stage_i += 1
	if _stage_i >= _stages.size():
		if is_host and _networked():
			_world_hash_at_end = hash(world.voxels)
			_bench_done.rpc(NET_VERSION, _world_hash_at_end)
			# Give the message a moment to leave before quitting.
			await get_tree().create_timer(0.5).timeout
		_finish_bench()
		return
	if is_host:
		_set_zombies(_stages[_stage_i])
	_stage_t = 0.0
	_warmup = 30
	_frames.clear()
	_sim.clear()
	_render.clear()
	_remesh_lat.clear()
	_remesh_worker.clear()
	_remesh_apply.clear()
	_carve_sync.clear()
	_conn.clear()
	_islands = 0
	_bytes_up = 0
	_bytes_down = 0


func _bench_tick(delta: float) -> void:
	if _stage_i < 0 or _stage_i >= _stages.size():
		return
	if _warmup > 0:
		_warmup -= 1
		return
	_stage_t += delta
	_frames.push_back(delta * 1000.0)
	_sim.push_back(horde.sim_us / 1000.0)
	_render.push_back(horde.render_us / 1000.0)
	# Hosts drive the stage clock; clients follow the horde size the host sets.
	if is_host and _stage_t >= _stage_seconds:
		_next_stage()
	elif not is_host and _stage_t >= _stage_seconds and horde.count != _stages[_stage_i]:
		_results.push_back(_stage_result())
		_stage_i = mini(_stage_i + 1, _stages.size() - 1)
		_stage_t = 0.0
		_frames.clear()
		_sim.clear()
		_render.clear()
		_remesh_lat.clear()
		_remesh_worker.clear()
		_remesh_apply.clear()
		_carve_sync.clear()
		_conn.clear()
		_islands = 0
		_bytes_up = 0
		_bytes_down = 0


func _stage_result() -> Dictionary:
	return {
		"zombies_target": _stages[_stage_i] if is_host else horde.count,
		"zombies": horde.count,
		"seconds": snappedf(_stage_t, 0.01),
		"frame_ms": _summary(_frames),
		"fps_avg": snappedf(1000.0 / maxf(_mean(_frames), 0.001), 0.1),
		"zombie_sim_ms": _summary(_sim),
		"zombie_anim_upload_ms": _summary(_render),
		"carves": _carve_sync.size(),
		"carve_main_thread_ms": _summary(_carve_sync),
		"connectivity_ms": _summary(_conn),
		"debris_pieces": _islands,
		"debris_live_end": debris.live_count(),
		"remesh_latency_ms": _summary(_remesh_lat),
		"remesh_worker_ms": _summary(_remesh_worker),
		"remesh_apply_ms": _summary(_remesh_apply),
		"net_kbit_s_up": snappedf(_bytes_up * 8.0 / 1000.0 / maxf(_stage_t, 0.001), 0.1),
		"net_kbit_s_down": snappedf(_bytes_down * 8.0 / 1000.0 / maxf(_stage_t, 0.001), 0.1),
		"world_triangles": world.stats.triangles,
	}


func _finish_bench() -> void:
	if _stage_i >= 0 and _stage_i < _stages.size() and not _frames.is_empty() and not is_host:
		_results.push_back(_stage_result())
	var report := {
		"role": ("host" if args.has("host") else "solo") if is_host else "client",
		"godot": Engine.get_version_info().string,
		"renderer": RenderingServer.get_current_rendering_method(),
		"display": DisplayServer.get_name(),
		"gpu": RenderingServer.get_video_adapter_name(),
		"cpu": OS.get_processor_name(),
		"threads": OS.get_processor_count(),
		"remesh_on_threads": settings.remesh_on_threads,
		"zombie_physics": horde.use_physics,
		"settings": {"voxel_size": settings.voxel_size, "chunk_size": settings.chunk_size, "room_m": settings.room_size_m, "carve_radius_m": settings.carve_radius_m, "snapshot_hz": settings.snapshot_hz},
		"room_build": _build_info,
		"hero_model": _hero_info,
		"zombie_model": _zombie_info,
		"late_join": _late_join_info,
		"carve_log_bytes": world.carve_log_bytes().size(),
		"world_hash": _world_hash_at_end,
		"world_matches_host": (_host_hash == _world_hash_at_end) if not is_host else null,
		"stages": _results,
	}
	var name: String = String(args.get("out", "bench_%s.json" % report.role))
	var path: String = "user://" + name
	var f := FileAccess.open(path, FileAccess.WRITE)
	if f:
		f.store_string(JSON.stringify(report, "  "))
		f.close()
	print("BENCH_RESULT ", JSON.stringify(report))
	print("Saved to ", ProjectSettings.globalize_path(path))
	_bench = false
	get_tree().quit()


static func _mean(a: PackedFloat32Array) -> float:
	if a.is_empty():
		return 0.0
	var s: float = 0.0
	for v: float in a:
		s += v
	return s / a.size()


static func _summary(a: PackedFloat32Array) -> Dictionary:
	if a.is_empty():
		return {}
	var sorted: Array = Array(a)
	sorted.sort()
	var n: int = sorted.size()
	return {
		"n": n,
		"avg": snappedf(_mean(a), 0.01),
		"p50": snappedf(sorted[n / 2], 0.01),
		"p95": snappedf(sorted[mini(n - 1, int(n * 0.95))], 0.01),
		"p99": snappedf(sorted[mini(n - 1, int(n * 0.99))], 0.01),
		"max": snappedf(sorted[n - 1], 0.01),
	}
