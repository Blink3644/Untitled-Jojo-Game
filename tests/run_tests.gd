extends SceneTree
## Headless unit tests. Run from the project folder:
##   godot --headless --import            (once, so class names are registered)
##   godot --headless --script res://tests/run_tests.gd

const Codec := preload("res://scripts/net/net_codec.gd")

var _failures: int = 0
var _checks: int = 0


func _initialize() -> void:
	_test_input_roundtrip()
	_test_input_rejects_bad_data()
	_test_sanitize_name()
	_test_parse_user_args()
	_test_tuning_resources_load()
	_test_local_addresses()
	_test_menu_settings_roundtrip()
	_test_menu_theme()
	_test_character_pack_paths()
	_test_crash_reporter()
	_test_updater_helpers()
	_test_fight_sim()
	_test_foot_planting()
	_test_hamon()
	_test_fight_state_packing()
	_test_perfect_block()
	_test_slow_time()
	_test_dash_attacks()
	_test_kicks()
	_test_barrage_clash()
	_test_grab()
	_test_donut()
	_test_cpu_brain()
	_test_hit_geometry()
	_test_hit_zones()
	_test_barrage_hold()
	_test_model_ids()
	_test_pause_menu()
	_test_guide()
	_test_changelog()
	_test_net_fingerprint()
	_test_net_recorder()
	_test_replay_clip_files()
	_test_mocap_tracks()


## Tests that need nodes inside the scene tree run on the first frame, once it is live.
func _process(_delta: float) -> bool:
	_test_loose_parts()
	_test_menu_panels()
	_test_mode_button()
	print("%d checks, %d failed" % [_checks, _failures])
	quit(1 if _failures > 0 else 0)
	return true


func _test_menu_panels() -> void:
	for size: Vector2 in [Vector2(1280, 720), Vector2(1920, 1080), Vector2(1024, 600)]:
		var panels: Dictionary = MangaBackdrop.panel_polygons(size, 16.0)
		var menu: PackedVector2Array = panels["menu"]
		var stage: PackedVector2Array = panels["stage"]
		var info: PackedVector2Array = panels["info"]
		_check(menu.size() == 4 and stage.size() == 4 and info.size() == 4, "menu has three panels at %s" % size)
		_check(Geometry2D.intersect_polygons(menu, stage).is_empty() and Geometry2D.intersect_polygons(menu, info).is_empty() and Geometry2D.intersect_polygons(stage, info).is_empty(), "menu panels don't overlap at %s" % size)
		var inside: bool = true
		for poly: PackedVector2Array in [menu, stage, info]:
			for p: Vector2 in poly:
				inside = inside and p.x >= 0.0 and p.y >= 0.0 and p.x <= size.x and p.y <= size.y
		_check(inside, "menu panels stay on screen at %s" % size)


func _test_mode_button() -> void:
	var button := ModeButton.new()
	button.text = "Join"
	button.hint = "Fight in a friend's world"
	root.add_child(button)
	var hint: Label = button.get_node_or_null("Hint") as Label
	_check(hint != null and hint.text == "Fight in a friend's world", "mode buttons show their hint")
	if hint != null:
		var idle: Color = hint.get_theme_color("font_color")
		button.grab_focus()
		button._process(0.0)
		_check(hint.get_theme_color("font_color") != idle, "a focused mode button recolours its hint")
		_check(button.has_theme_stylebox_override("normal"), "a focused mode button shows the selected box")
		button.disabled = true
		button._process(0.0)
		_check(hint.get_theme_color("font_color") == idle and not button.has_theme_stylebox_override("normal"), "a disabled mode button drops the selected look even with focus")
	button.free()


func _check(condition: bool, label: String) -> void:
	_checks += 1
	if not condition:
		_failures += 1
		printerr("FAIL: " + label)


func _test_hit_zones() -> void:
	var t: CombatTuning = load("res://data/combat/combat_tuning.tres")
	var moves: Array[MoveData] = t.jabs.duplicate()
	moves.append_array([t.heavy, t.dash_jab, t.dash_heavy, t.barrage, t.dash_barrage,
		t.barrage_finisher, t.hamon_strike, t.hamon_special, t.throw_knee, t.throw_finish, t.clash_finisher,
		t.front_kick, t.low_kick])
	for m: MoveData in moves:
		_check(m != null and not m.hit_zones.is_empty(), "every move says where it lands")
		if m != null:
			for z: StringName in m.hit_zones:
				_check(MoveData.ZONES.has(z), "%s lands on a known zone (%s)" % [m.resource_path.get_file(), z])
	# Tags follow where the limb really lands in the clip tool's [contact] log. Punches meet
	# the chest as authored; a jab or heavy tagged head or gut is aimed there by
	# aim_head_pose / aim_gut_pose (jab 1 ~1.5 m on a 1.55 m neck). A gut punch was too deep
	# to look real (Carsen, 2026-12-17): low hits are for kicks and knees.
	_check(t.jabs[0].zone_for_hit(0) == &"head", "the first jab is thrown at the head")
	_check(t.heavy.zone_for_hit(0) == &"chest", "the heavy lands at its natural chest height and rocks the chest back")
	_check(t.dash_heavy.zone_for_hit(0) == &"gut", "the knee goes to the gut")
	# Kicks are the low attacks: the front kick's heel meets the gut, the low kick the thigh.
	_check(t.front_kick.zone_for_hit(0) == &"gut", "the front kick lands in the gut")
	_check(t.low_kick.zone_for_hit(0) == &"legs", "the low kick lands on the legs")
	_check(not anim_t_kicks().hit_legs_pose.is_empty(), "a legs hit has its own flinch")
	var anim_t: RigAnimationTuning = load("res://data/animation/rig_animation_default.tres")
	_check(not anim_t.aim_head_pose.is_empty() and not anim_t.aim_gut_pose.is_empty(), "head and gut punches have aim poses")
	var b: MoveData = t.barrage
	_check(b.hit_index(b.startup) == 0 and b.hit_index(b.startup + b.hit_interval * 3) == 3, "barrage hits count up by hit_interval")
	_check(b.zone_for_hit(b.hit_zones.size()) == b.zone_for_hit(0), "a barrage starts its zone list over")
	var zs: Dictionary = {}
	for i: int in b.hit_zones.size():
		zs[b.zone_for_hit(i)] = true
		_check(b.zone_for_hit(i) != &"gut", "barrage hits never fold forward (read as a headbutt)")
	var odd := MoveData.new()
	odd.hit_zones = [&"elbow"]
	_check(odd.zone_for_hit(0) == &"head", "an unknown zone falls back to the head")
	odd.hit_zones = []
	_check(odd.zone_for_hit(5) == &"head", "an empty list falls back to the head")
	_check(MoveData.zone_from_index(2) == &"gut", "a hit message's zone index reads back")
	_check(MoveData.zone_from_index(99) == &"legs", "a zone past the end is clamped")
	_check(MoveData.zone_from_index(3) == &"legs", "the legs zone has its own index")
	_check(MoveData.zone_from_index("x") == &"head", "a malformed zone is the head")


func anim_t_kicks() -> RigAnimationTuning:
	return load("res://data/animation/rig_animation_default.tres")


func _test_kicks() -> void:
	var kick := _buttons()
	kick.kick = true
	var back_kick := _buttons()
	back_kick.kick = true
	back_kick.stick = Vector2(0.0, 1.0)
	var side_kick := _buttons()
	side_kick.kick = true
	side_kick.stick = Vector2(1.0, 0.2)
	var s := FighterState.new()
	var r: FighterSim.StepResult = FighterSim.step(s, kick, Combat)
	_check(s.action == FighterState.Action.FRONT_KICK and r.used_kick, "kick is the front kick")
	_check(s.is_attacking() and s.is_kick(), "a kick is an attack")
	s = FighterState.new()
	FighterSim.step(s, back_kick, Combat)
	_check(s.action == FighterState.Action.LOW_KICK, "kick with the stick back is the low kick")
	s = FighterState.new()
	FighterSim.step(s, side_kick, Combat)
	_check(s.action == FighterState.Action.FRONT_KICK, "kick with the stick to the side stays the front kick")
	# The kick track's curve never swings past its keys: the knee opens to its key and holds,
	# it never bends backwards (shin above 0) on the way.
	var keys: Array = anim_t_kicks().front_kick_keys
	var times: PackedFloat32Array = []
	var shins: Array = []
	for k: Dictionary in keys:
		times.append(float(k["u"]))
		shins.append((k["pose"] as Dictionary).get("shin_r", Vector3(-20, 0, 0)))
	var worst: float = -999.0
	for step: int in 301:
		worst = maxf(worst, RigAnimator._track_curve(times, shins, step / 100.0).x)
	_check(worst <= 0.5, "front kick knee never bends backwards (max shin %.1f)" % worst)
	# The front kick lands once on its startup frame, then ends after its recovery.
	s = FighterState.new()
	FighterSim.step(s, kick, Combat)
	var idle := _buttons()
	var hits: int = 0
	for i: int in Combat.front_kick.total_frames() + 2:
		if FighterSim.step(s, idle, Combat).hit_move == Combat.front_kick:
			hits += 1
	_check(hits == 1 and s.action == FighterState.Action.NONE, "the front kick hits once and ends")
	# Readable startup, punishable on block (the attacker recovers after the blocker).
	for m: MoveData in [Combat.front_kick, Combat.low_kick]:
		_check(m.startup >= Combat.jabs[0].startup, "%s is no faster than a jab" % m.resource_path.get_file())
		_check(m.active + m.recovery > m.blockstun, "%s is minus on block" % m.resource_path.get_file())
	_check(Combat.low_kick.startup < Combat.front_kick.startup, "the low kick comes out faster than the front kick")
	_check(not Combat.front_kick.guard_break and not Combat.low_kick.guard_break, "front and low kicks don't break guard")
	# Stick forward + kick: the heavy round kick, slower than the heavy, breaks guard, very minus.
	var fwd_kick := _buttons()
	fwd_kick.kick = true
	fwd_kick.stick = Vector2(0.0, -1.0)
	s = FighterState.new()
	FighterSim.step(s, fwd_kick, Combat)
	_check(s.action == FighterState.Action.ROUND_KICK and s.is_kick(), "kick with the stick forward is the round kick")
	var rk: MoveData = Combat.round_kick
	_check(rk.guard_break, "the round kick breaks guard")
	_check(rk.startup > Combat.heavy.startup and rk.damage >= Combat.heavy.damage, "the round kick is slower and at least as hard as the heavy")
	_check(rk.active + rk.recovery - rk.blockstun >= 15, "the round kick is very punishable on block")
	_check(not anim_t_kicks().round_kick_keys.is_empty(), "the round kick plays its mocap key track")
	s = FighterState.new()
	FighterSim.step(s, fwd_kick, Combat)
	hits = 0
	for i: int in rk.total_frames() + 2:
		if FighterSim.step(s, idle, Combat).hit_move == rk:
			hits += 1
	_check(hits == 1 and s.action == FighterState.Action.NONE, "the round kick hits once and ends")
	# A kick can't come out mid-jab.
	s = FighterState.new()
	var light := _buttons()
	light.light = true
	FighterSim.step(s, light, Combat)
	FighterSim.step(s, kick, Combat)
	_check(s.action == FighterState.Action.JAB, "a kick waits for the jab to end")


func _test_input_roundtrip() -> void:
	var f := Codec.InputFrame.new()
	f.seq = 42
	f.move = Vector2(0.5, -1.0).limit_length(1.0)
	f.yaw = 1.25
	f.jump = true
	f.sprint = false
	f.heavy = true
	f.guard = true
	f.breathe = true
	f.face = -2.0
	var back: Codec.InputFrame = Codec.unpack_input(Codec.pack_input(f))
	_check(back != null, "roundtrip returns a frame")
	_check(back.seq == 42 and back.jump and not back.sprint, "roundtrip keeps seq and flags")
	_check(back.move.is_equal_approx(f.move) and is_equal_approx(back.yaw, 1.25), "roundtrip keeps move and yaw")
	_check(back.heavy and back.guard and not back.light and not back.dash and not back.barrage, "roundtrip keeps fight buttons")
	_check(back.breathe, "roundtrip keeps breathe")
	_check(not back.grab, "roundtrip keeps grab off")
	_check(not back.kick, "roundtrip keeps kick off")
	f.kick = true
	_check(Codec.unpack_input(Codec.pack_input(f)).kick, "roundtrip keeps kick")
	f.grab = true
	_check(Codec.unpack_input(Codec.pack_input(f)).grab, "roundtrip keeps grab")
	_check(is_equal_approx(back.face, -2.0), "roundtrip keeps facing")


func _test_input_rejects_bad_data() -> void:
	_check(Codec.unpack_input("hello") == null, "rejects non-array")
	_check(Codec.unpack_input([1, 2, 3]) == null, "rejects wrong size")
	_check(Codec.unpack_input([1, Vector2.ZERO, NAN, 0, 0.0]) == null, "rejects NaN yaw")
	_check(Codec.unpack_input([1, Vector2.ZERO, 0.0, 0, INF]) == null, "rejects infinite facing")
	_check(Codec.unpack_input([1, Vector2.ZERO, 0.0, 0]) == null, "rejects the old 4-field layout")
	var fast: Codec.InputFrame = Codec.unpack_input([1, Vector2(10, 0), 0.0, 0, 0.0])
	_check(fast != null and is_equal_approx(fast.move.length(), 1.0), "clamps oversized move to length 1")


func _test_sanitize_name() -> void:
	_check(Codec.sanitize_name("   ") == "Player", "empty name becomes Player")
	_check(Codec.sanitize_name("  Jojo  ") == "Jojo", "trims spaces")
	_check(Codec.sanitize_name("abcdefghijklmnopqrstuvwxyz").length() == Codec.MAX_NAME_LENGTH, "caps length")
	_check(Codec.sanitize_name("a\nb") == "ab", "strips control characters")


func _test_parse_user_args() -> void:
	var args: Dictionary[String, String] = Codec.parse_user_args(PackedStringArray(["--host", "--name=Dio", "--sim-latency=100"]))
	_check(args.has("host") and args["name"] == "Dio" and args["sim-latency"] == "100", "parses flags and values")


func _test_tuning_resources_load() -> void:
	for path: String in ["res://data/movement_tuning.tres", "res://data/net_tuning.tres", "res://data/camera_tuning.tres"]:
		var res: Resource = load(path)
		_check(res != null, "loads " + path)
	var movement: Resource = load("res://data/movement_tuning.tres")
	_check(movement.get("sprint_speed") > movement.get("walk_speed"), "sprint is faster than walk")
	var fx: HitFxTuning = load("res://data/fx/hit_fx_default.tres") as HitFxTuning
	_check(fx != null, "loads the hit effect tuning")
	_check(fx != null and fx.core_size_heavy < 0.5, "the hit spark stays small enough not to hide the fighters")
	var jab: MoveData = load("res://data/combat/jab_1.tres") as MoveData
	var heavy: MoveData = load("res://data/combat/heavy.tres") as MoveData
	var barrage: MoveData = load("res://data/combat/barrage.tres") as MoveData
	_check(jab.hitstop < fx.heavy_hitstop and heavy.hitstop >= fx.heavy_hitstop, "jab hitstop reads light, heavy reads heavy")
	_check(barrage.hitstop < jab.hitstop, "barrage hits stop for less, so it keeps flowing")


func _test_local_addresses() -> void:
	var addrs := PackedStringArray(["127.0.0.1", "fe80::1", "192.168.1.20", "100.101.5.9"])
	_check(LocalAddresses.tailscale_ip(addrs) == "100.101.5.9", "finds the Tailscale IP")
	_check(LocalAddresses.lan_ip(addrs) == "192.168.1.20", "finds the LAN IP")
	_check(LocalAddresses.tailscale_ip(PackedStringArray(["100.63.0.1", "100.128.0.1"])) == "", "100.x outside 100.64/10 isn't Tailscale")
	_check(LocalAddresses.lan_ip(PackedStringArray(["172.32.0.1", "8.8.8.8", "1.2.3"])) == "", "ignores public and malformed addresses")
	_check(LocalAddresses.lan_ip(PackedStringArray(["172.20.1.1"])) == "172.20.1.1", "172.16/12 counts as LAN")
	_check(LocalAddresses.share_ip(addrs) == "100.101.5.9", "share_ip prefers Tailscale")
	_check(LocalAddresses.share_ip(PackedStringArray(["10.0.0.4"])) == "10.0.0.4", "share_ip falls back to LAN")


func _test_menu_theme() -> void:
	var style: MenuStyle = load("res://data/ui/menu_style.tres") as MenuStyle
	_check(style != null, "menu style loads")
	if style == null:
		return
	var theme: Theme = MangaTheme.build(style)
	for state: String in ["normal", "hover", "focus", "pressed", "disabled"]:
		_check(theme.has_stylebox(state, "Button"), "menu theme has a Button %s style" % state)
	var hover := theme.get_stylebox("hover", "Button") as StyleBoxFlat
	_check(hover != null and hover.bg_color == style.yellow, "hovered buttons turn yellow")
	var focus := theme.get_stylebox("focus", "Button") as StyleBoxFlat
	_check(focus != null and is_zero_approx(focus.bg_color.a), "the focus box is an outline, so disabled and pressed looks show through")
	_check(theme.get_stylebox("focus", "ModeButton") is StyleBoxEmpty, "mode buttons draw their own focus look")
	var typing := theme.get_stylebox("focus", "LineEdit") as StyleBoxFlat
	_check(typing != null and is_equal_approx(typing.bg_color.a, 1.0), "a text field stays solid while typing, so white text shows on the white panel")
	var normal := theme.get_stylebox("normal", "Button") as StyleBoxFlat
	_check(normal != null and not is_zero_approx(normal.skew.x), "menu buttons are slanted")
	_check(theme.get_font("font", "Button") == style.body_font, "buttons use the body font")
	_check(theme.get_type_variation_base("ModeButton") == &"Button", "ModeButton is a Button variation")


func _test_menu_settings_roundtrip() -> void:
	var path: String = "user://test_menu.cfg"
	var s := MenuSettings.new()
	s.player_name = "Tester"
	s.last_address = "100.64.0.7"
	s.character = "star_platinum"
	s.last_seen_version = "playtest-abc1234"
	_check(s.save_to(path) == OK, "menu settings save")
	var back: MenuSettings = MenuSettings.load_from(path)
	_check(back.player_name == "Tester" and back.last_address == "100.64.0.7", "menu settings roundtrip")
	_check(back.character == "star_platinum", "menu remembers the character")
	_check(back.last_seen_version == "playtest-abc1234" and back.existed, "menu remembers the last What's new it showed")
	var missing: MenuSettings = MenuSettings.load_from("user://does_not_exist.cfg")
	_check(missing.player_name.is_empty() and missing.last_address.is_empty(), "missing settings give defaults")
	_check(not missing.existed, "missing settings mark a brand new player")
	DirAccess.remove_absolute(ProjectSettings.globalize_path(path))


func _test_character_pack_paths() -> void:
	_check(CharacterPack.is_safe_relative("characters/josuke.vox"), "pack accepts a plain relative path")
	_check(not CharacterPack.is_safe_relative("../secrets.txt"), "pack rejects ..")
	_check(not CharacterPack.is_safe_relative("characters\\..\\..\\x"), "pack rejects backslash ..")
	_check(not CharacterPack.is_safe_relative("/etc/passwd"), "pack rejects absolute paths")
	_check(not CharacterPack.is_safe_relative("C:/x.vox"), "pack rejects drive paths")
	_check(CharacterPack.root().is_empty() or DirAccess.dir_exists_absolute(CharacterPack.root()), "pack root is empty or exists")
	# Every Dummy page health value has a matching behaviour (Infinite, Refill, Respawn).
	_check(DummyBrain.value_count(&"health") == DummyBrain.Health.size(), "dummy health row matches its modes")
	# The training dummy must wear an animated model when one exists (a partless one stands frozen).
	_check(not CharacterModel.has_rig("no_such_model"), "a missing model has no animation parts")
	var dummy_ids: PackedStringArray = CharacterModel.animated_models()
	var any_rigged: bool = false
	for id: String in CharacterModel.list_models():
		any_rigged = any_rigged or CharacterModel.has_rig(id)
	var all_rigged: bool = true
	for id: String in dummy_ids:
		all_rigged = all_rigged and CharacterModel.has_rig(id)
	_check(not dummy_ids.is_empty() and (all_rigged or not any_rigged), "dummy only offers animated models when there are any")


func _test_crash_reporter() -> void:
	var Reporter: GDScript = load("res://autoload/crash_reporter.gd")
	var dir: String = "user://test_logs"
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(dir))
	for n: String in ["godot.log", "godot2026-12-13T09.00.00.log", "godot2026-12-14T12.04.10.log", "other.txt"]:
		var f := FileAccess.open(dir.path_join(n), FileAccess.WRITE)
		f.store_string("line from " + n)
		f.close()
	_check(Reporter.newest_rotated_log(dir) == dir.path_join("godot2026-12-14T12.04.10.log"), "picks the newest rotated log, not godot.log")
	_check(Reporter.newest_rotated_log("user://no_such_dir") == "", "no log dir gives no log")
	var tail: String = Reporter.read_log_tail(dir.path_join("godot2026-12-14T12.04.10.log"), 6)
	_check(tail == "4.10.log".right(6), "reads only the end of a long log")
	var body: String = Reporter.build_multipart("B", "{}", "crash.log", "hello").get_string_from_utf8()
	_check(body.begins_with("--B\r\n") and body.contains("filename=\"crash.log\"") and body.contains("hello") and body.ends_with("--B--\r\n"), "multipart body has both parts")
	var bare: String = Reporter.build_multipart("B", "{}", "", "").get_string_from_utf8()
	_check(not bare.contains("filename") and bare.ends_with("--B--\r\n"), "multipart without a log has only the message")
	var helper: PackedStringArray = Reporter._helper_args(PackedStringArray(["--headless"]), "--crash-watch=42")
	_check(helper[0] == "--headless" and helper[1] == "--log-file" and helper[2].ends_with("crash_helper.log") \
		and helper[helper.size() - 2] == "--" and helper[helper.size() - 1] == "--crash-watch=42", "crash helpers log to their own file")
	for n: String in DirAccess.get_files_at(dir):
		DirAccess.remove_absolute(ProjectSettings.globalize_path(dir.path_join(n)))
	DirAccess.remove_absolute(ProjectSettings.globalize_path(dir))


func _test_updater_helpers() -> void:
	var U: GDScript = load("res://autoload/updater.gd")
	var releases: Array = [
		{"tag_name": "v1", "draft": false},
		{"tag_name": "playtest-draft", "draft": true},
		{"tag_name": "playtest-old", "draft": false, "published_at": "2026-12-15T12:44:43Z"},
		{"tag_name": "playtest-abc1234", "draft": false, "published_at": "2026-12-15T13:40:49Z", "assets": [{"name": "notes.txt"}, {"name": "StandGame-abc1234.zip", "url": "u"}]},
		{"tag_name": "playtest-older", "draft": false, "published_at": "2026-12-14T12:18:36Z"},
	]
	var latest: Dictionary = U.pick_latest_playtest(releases)
	_check(latest.get("tag_name") == "playtest-abc1234", "picks the newest non-draft playtest release")
	_check(U.pick_zip_asset(latest).get("name") == "StandGame-abc1234.zip", "picks the StandGame zip asset")
	_check(U.pick_latest_playtest("junk").is_empty(), "ignores a bad API answer")
	_check(U.strip_top_folder("StandGame/character_pack/a.vox") == "character_pack/a.vox", "strips the zip's top folder")
	_check(U.strip_top_folder("StandGame/") == "", "top folder itself maps to nothing")
	# Test builds: channels never cross.
	var mixed: Array = releases.duplicate()
	mixed.append({"tag_name": "test-combat-animations-1111111", "name": "Combat animations test", "draft": false, "published_at": "2026-12-16T09:00:00Z",
		"body": "Built on Update 8.\n\n**New**\n- Weightier punches.", "assets": [{"name": "StandGame-1111111.zip", "size": 39_000_000}]})
	mixed.append({"tag_name": "test-combat-animations-2222222", "name": "Combat animations test", "draft": false, "published_at": "2026-12-16T11:00:00Z",
		"body": "Built on Update 8.\n\n**New**\n- Weightier punches v2.", "assets": [{"name": "StandGame-2222222.zip", "size": 39_000_000}]})
	_check(U.is_release_tag("test-x-1") and U.is_release_tag("playtest-1") and not U.is_release_tag("abc1234"), "release tags: playtest-* and test-* only")
	_check(U.channel_of("playtest-abc1234") == "" and U.channel_of("test-combat-animations-2222222") == "combat-animations", "channel comes from the tag")
	_check(U.pick_for_channel(mixed, "").get("tag_name") == "playtest-abc1234", "main players are never moved onto a test build")
	_check(U.pick_for_channel(mixed, "combat-animations").get("tag_name") == "test-combat-animations-2222222", "test players get the newest build of their test")
	_check(U.pick_for_channel(mixed, "loose-parts").is_empty(), "an ended test has no release (falls back to main)")
	var entries: Array[Dictionary] = U.version_entries(mixed, "test-combat-animations-2222222", "Combat animations test")
	_check(entries.size() == 2 and entries[0].kind == "main" and entries[1].kind == "test", "Versions lists main, then one row per test")
	_check(entries[1].current and entries[1].title == "Combat animations test" and entries[1].detail == "Built on Update 8" \
		and entries[1].about == "Weightier punches v2." and entries[1].size_mb == 39, "test row: name, base, first note, size, current")


# --- Fight ---------------------------------------------------------------------

const Combat: CombatTuning = preload("res://data/combat/combat_tuning.tres")


func _buttons() -> FighterSim.Buttons:
	return FighterSim.Buttons.new()


## Steps a fighter n ticks with the same buttons; returns how many ticks checked a hit.
func _run(s: FighterState, b: FighterSim.Buttons, n: int) -> int:
	var hits: int = 0
	for i: int in n:
		if FighterSim.step(s, b, Combat).hit_move != null:
			hits += 1
	return hits


func _test_fight_sim() -> void:
	var jab: MoveData = Combat.jabs[0]
	var s := FighterState.new()
	var press := _buttons()
	press.light = true
	var r: FighterSim.StepResult = FighterSim.step(s, press, Combat)
	_check(s.action == FighterState.Action.JAB and s.combo == 0 and r.used_light, "a light press starts the first jab at once")
	_check(not r.can_jump and not r.can_sprint, "no jumping or sprinting mid-jab")
	var idle := _buttons()
	var hits: int = _run(s, idle, jab.total_frames() - 1)
	_check(hits == 1, "a jab checks its hit exactly once (got %d)" % hits)
	_check(s.action == FighterState.Action.JAB, "the jab lasts startup + active + recovery frames")
	FighterSim.step(s, idle, Combat)
	_check(s.action == FighterState.Action.NONE, "the jab ends after its frames")

	# Lunge: the jab steps forward over its startup, by its lunge distance, then stops.
	s = FighterState.new()
	var stepped: float = 0.0
	r = FighterSim.step(s, press, Combat)
	var lunge_ticks: int = 0
	while r.hit_move == null and lunge_ticks < 60:
		stepped += r.lunge_speed / Engine.physics_ticks_per_second
		lunge_ticks += 1
		r = FighterSim.step(s, idle, Combat)
	_check(jab.lunge > 0.0 and absf(stepped - jab.lunge) < 0.001, "a jab steps in by its lunge distance before the hit (%.3f m)" % stepped)
	_check(r.lunge_speed == 0.0, "the step stops when the hit comes out")

	# Chain: a press inside the cancel window starts the next jab.
	s = FighterState.new()
	FighterSim.step(s, press, Combat)
	_run(s, idle, Combat.combo_cancel_frame)
	FighterSim.step(s, press, Combat)
	_check(s.action == FighterState.Action.JAB and s.combo == 1, "a press in the cancel window chains jab 2")
	_run(s, idle, Combat.combo_cancel_frame)
	FighterSim.step(s, press, Combat)
	_check(s.combo == 2, "and jab 3")
	var serial: int = s.serial
	_run(s, idle, Combat.combo_cancel_frame)
	FighterSim.step(s, press, Combat)
	_check(s.serial == serial, "the combo stops after the last jab")

	# Guard, and heavy out of guard.
	s = FighterState.new()
	var guard := _buttons()
	guard.guard = true
	r = FighterSim.step(s, guard, Combat)
	_check(s.action == FighterState.Action.GUARD and is_equal_approx(r.speed_scale, Combat.guard_move_scale), "holding guard guards and slows you")
	var heavy := _buttons()
	heavy.heavy = true
	heavy.guard = true
	FighterSim.step(s, heavy, Combat)
	_check(s.action == FighterState.Action.HEAVY, "heavy comes out of guard")

	# Dash: a back-dash with no stick, i-frames, stamina.
	s = FighterState.new()
	var dash := _buttons()
	dash.dash = true
	dash.face = 0.0
	r = FighterSim.step(s, dash, Combat)
	_check(r.dashing and r.dash_velocity.z > 0.0, "a dash with no stick goes backward")
	_check(s.stamina == CombatTuning.stamina_units(Combat.max_stamina - Combat.dash_stamina), "a dash costs stamina")
	_run(s, idle, Combat.dash_iframe_start)
	_check(FighterSim.is_invulnerable(s, Combat), "hits pass through early in a dash")
	_check(FighterSim.apply_hit(s, jab, true, Combat)["result"] == FighterSim.HitResult.PERFECT_DODGE, "and are dodged, perfectly this early")
	_run(s, idle, Combat.perfect_dash_frames - Combat.dash_iframe_start)
	_check(FighterSim.is_invulnerable(s, Combat) and FighterSim.apply_hit(s, jab, true, Combat)["result"] == FighterSim.HitResult.DODGED,
		"later i-frames still dodge, without the perfect reward")
	_run(s, idle, Combat.dash_frames)
	_check(s.action == FighterState.Action.NONE and not FighterSim.is_invulnerable(s, Combat), "the dash ends")

	# Stamina: empty means no attacks or dashes; it comes back after a pause.
	s = FighterState.new()
	s.stamina = 0
	s.stamina_delay = Combat.stamina_regen_delay
	FighterSim.step(s, press, Combat)
	_check(s.action == FighterState.Action.NONE, "no attacking with no stamina")
	FighterSim.step(s, dash, Combat)
	_check(s.action == FighterState.Action.NONE, "no dashing with no stamina")
	_run(s, idle, Combat.stamina_regen_delay - 2)
	_check(s.stamina == 0, "stamina waits out its delay")
	_run(s, idle, 60)
	_check(s.stamina > CombatTuning.stamina_units(Combat.stamina_regen * 0.8), "then refills (%d tenths after 1 s)" % s.stamina)
	var sprint := _buttons()
	sprint.sprint = true
	sprint.move_dir = Vector3.FORWARD
	var before: int = s.stamina
	r = FighterSim.step(s, sprint, Combat)
	_check(s.stamina < before and r.can_sprint, "sprinting drains stamina")

	# Flow: a dash cuts an attack's recovery short, but not its startup.
	s = FighterState.new()
	FighterSim.step(s, press, Combat)
	FighterSim.step(s, dash, Combat)
	_check(s.action == FighterState.Action.JAB, "no dashing out of a jab's startup")
	_run(s, idle, jab.startup + jab.active)
	FighterSim.step(s, dash, Combat)
	_check(s.action == FighterState.Action.DASH, "a dash cancels a jab's recovery")

	# Committed swings: the attacker only turns during the first frames.
	s = FighterState.new()
	r = FighterSim.step(s, press, Combat)
	_check(r.can_turn, "a jab still tracks on its first frame")
	_run(s, idle, jab.tracking_frames)
	_check(not FighterSim.step(s, idle, Combat).can_turn, "then the swing is committed")

	# Barrage: hits every interval, stops when released, then cools down.
	s = FighterState.new()
	var hold := _buttons()
	hold.barrage = true
	hits = _run(s, hold, 40)
	_check(s.action == FighterState.Action.BARRAGE and hits > 3, "holding barrage keeps hitting (%d hits)" % hits)
	FighterSim.step(s, idle, Combat)
	_check(s.action == FighterState.Action.BARRAGE_FINISHER and s.barrage_cd > 0, "releasing ends the barrage in its finisher and starts its cooldown")
	s = FighterState.new()
	_run(s, hold, Combat.barrage_max_frames + 1)
	_check(s.action != FighterState.Action.BARRAGE, "a barrage stops at its maximum length")
	_test_barrage_finisher()

	# Host rulings.
	var target := FighterState.new()
	var out: Dictionary = FighterSim.apply_hit(target, jab, true, Combat)
	_check(out["result"] == FighterSim.HitResult.HIT and target.hp == Combat.max_hp - jab.damage, "a jab hit deals its damage")
	_check(target.action == FighterState.Action.HITSTUN and target.stun == jab.hitstun, "and stuns")
	_check(_run(target, press, jab.hitstun - 1) == 0 and target.action == FighterState.Action.HITSTUN, "no attacking out of hitstun")
	var guarding := FighterState.new()
	_run(guarding, guard, Combat.perfect_block_frames + 1)
	out = FighterSim.apply_hit(guarding, jab, true, Combat)
	_check(out["result"] == FighterSim.HitResult.BLOCKED and guarding.action == FighterState.Action.BLOCKSTUN, "a guard blocks a jab from the front")
	_check(bool(out["blocked"]), "and says it was blocked (for the reduced push)")
	guarding = FighterState.new()
	FighterSim.step(guarding, guard, Combat)
	out = FighterSim.apply_hit(guarding, jab, false, Combat)
	_check(out["result"] == FighterSim.HitResult.HIT, "but not from behind")
	guarding = FighterState.new()
	_run(guarding, guard, Combat.perfect_block_frames + 1)
	out = FighterSim.apply_hit(guarding, Combat.heavy, true, Combat)
	_check(out["result"] == FighterSim.HitResult.GUARD_BROKEN and guarding.stun == Combat.guard_broken_frames, "heavy breaks a guard")
	guarding = FighterState.new()
	_run(guarding, guard, Combat.perfect_block_frames + 1)
	var blocks: int = 0
	while guarding.action != FighterState.Action.GUARD_BROKEN and blocks < 50:
		guarding.action = FighterState.Action.GUARD
		FighterSim.apply_hit(guarding, jab, true, Combat)
		blocks += 1
	_check(blocks > 2 and blocks < 50 and guarding.stamina == 0, "blocking drains stamina until the guard breaks (%d jabs)" % blocks)
	var low := FighterState.new()
	low.hp = 3
	out = FighterSim.apply_hit(low, jab, true, Combat)
	_check(out["result"] == FighterSim.HitResult.KO and low.hp == 0 and low.action == FighterState.Action.KO, "a hit at low health knocks out")
	_check(FighterSim.apply_hit(low, jab, true, Combat)["result"] == FighterSim.HitResult.IGNORED, "a knocked-out fighter takes no more hits")
	FighterSim.reset(low, Combat)
	_check(low.hp == Combat.max_hp and low.action == FighterState.Action.NONE, "a new round restores health")

	# Data sanity: the jab combo connects (jab 2 lands while jab 1's hitstun lasts).
	var j2: MoveData = Combat.jabs[1]
	_check(Combat.combo_cancel_frame + j2.startup < jab.startup + jab.hitstun, "jab 2 lands inside jab 1's hitstun")
	_check(Combat.heavy.guard_break and not jab.guard_break, "only heavy breaks guard")


func _test_fight_state_packing() -> void:
	var s := FighterState.new()
	s.action = FighterState.Action.BARRAGE
	s.frame = 12
	s.combo = 1
	s.stamina = 4
	s.stamina_delay = 2
	s.barrage_cd = 9
	s.stun = 3
	s.serial = 77
	s.hp = 42
	s.dash_yaw = 1.5
	s.hamon = 4321
	s.breath_cd = 17
	s.guard_age = 5
	s.parry_window = 9
	s.guard_cd = 3
	s.slow = 11
	s.time_acc = 40
	s.dash_grace = 2
	s.clash_taps = 13
	var back: FighterState = FighterState.unpack(s.pack())
	_check(back != null and back.same_as(s) and back.hp == 42, "fight state survives packing")
	_check(FighterState.unpack([1, 2, 3]) == null, "fight state rejects the wrong size")
	_check(back != null and back.hamon == 4321 and back.breath_cd == 17, "packing keeps Hamon")
	_check(back != null and back.guard_age == 5 and back.parry_window == 9 and back.guard_cd == 3 and back.slow == 11 \
		and back.time_acc == 40 and back.dash_grace == 2 and back.clash_taps == 13, "packing keeps perfect block, slow time, dash and clash fields")
	var other_slow: FighterState = s.copy()
	other_slow.slow += 1
	_check(not other_slow.same_as(s), "same_as sees a different slow time")
	_check(FighterState.unpack([99, 0, 0, 0, 0, 0, 0, 0, 0, 0.0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0]) == null, "fight state rejects an unknown action")
	_check(FighterState.unpack([0, 0, 0, 0, 0, 0, 0, 0, 0, NAN, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0]) == null, "fight state rejects NaN")
	_check(FighterState.unpack([0, 0, 0, 0, 0, 0, 0, 0, 0, 0.0, 1.5, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0]) == null, "fight state rejects a non-integer Hamon")
	var other: FighterState = s.copy()
	other.hp = 1
	_check(other.same_as(s), "same_as ignores health (host-only)")
	other.frame += 1
	_check(not other.same_as(s), "same_as sees a different frame")


func _test_hit_geometry() -> void:
	var jab: MoveData = Combat.jabs[0]
	# Yaw 0 faces -Z.
	_check(FighterSim.in_reach(Vector3.ZERO, 0.0, jab, Vector3(0, 0, -1.5), Combat), "a target 1.5 m in front is in reach")
	_check(not FighterSim.in_reach(Vector3.ZERO, 0.0, jab, Vector3(0, 0, 2.0), Combat), "a target behind is not")
	_check(not FighterSim.in_reach(Vector3.ZERO, 0.0, jab, Vector3(0, 0, -3.5), Combat), "a target 3.5 m away is not")
	_check(not FighterSim.in_reach(Vector3.ZERO, 0.0, jab, Vector3(0, 2.5, -1.0), Combat), "a target high above is not")
	_check(FighterSim.in_reach(Vector3.ZERO, PI * 0.5, jab, Vector3(-1.5, 0, 0), Combat), "facing yaw turns the reach")
	_check(FighterSim.is_in_front(Vector3.ZERO, 0.0, Vector3(0, 0, -2), 100.0), "an attacker ahead is in front")
	_check(not FighterSim.is_in_front(Vector3.ZERO, 0.0, Vector3(0, 0, 2), 100.0), "an attacker behind is not")


func _test_model_ids() -> void:
	_check(Codec.sanitize_model_id("star_platinum") == "star_platinum", "model ids keep letters and _")
	_check(Codec.sanitize_model_id("duelist-a2") == "duelist-a2", "and - and digits")
	_check(Codec.sanitize_model_id("../secret") == "", "model ids can't climb folders")
	_check(Codec.sanitize_model_id("a b") == "", "or hold spaces")
	_check(CharacterModel.display_name_of("no_such_model") == "No Such Model", "a model with no sidecar shows its id in words")


## A synthetic leg rig: at walk and run speeds the planted foot should, on average,
## stay put on the ground while the body moves (no sliding).
func _test_foot_planting() -> void:
	var top := Node3D.new()
	var rig: Dictionary = {}
	var hips := Node3D.new()
	hips.position = Vector3(0.0, 1.0, 0.0)
	top.add_child(hips)
	rig["hips"] = hips
	for side: String in ["l", "r"]:
		var leg := Node3D.new()
		leg.position = Vector3(0.1 if side == "l" else -0.1, -0.05, 0.0)
		hips.add_child(leg)
		var shin := Node3D.new()
		shin.position = Vector3(0.0, -0.45, 0.0)
		leg.add_child(shin)
		var foot := Node3D.new()
		foot.position = Vector3(0.0, -0.45, 0.0)
		shin.add_child(foot)
		rig["leg_" + side] = leg
		rig["shin_" + side] = shin
		rig["foot_" + side] = foot
	var a := RigAnimator.new()
	a.set_process(false)
	a.setup(rig)
	_check(a.stride_walk > 0.0 and a.stride_run > a.stride_walk, "the animator measures the legs' stride (walk %.2f m, run %.2f m)" % [a.stride_walk, a.stride_run])
	var dt: float = 1.0 / 60.0
	for v: float in [a.tuning.walk_speed, a.tuning.run_speed]:
		a.set_move_speed(v)
		for i: int in 120:
			a.step(dt)
		var ys: Array[float] = []
		var zs: Array[float] = []
		for i: int in 240:
			a.step(dt)
			var t: Transform3D = Transform3D.IDENTITY
			var n: Node3D = rig["foot_l"]
			while n != null and n != top:
				t = n.transform * t
				n = n.get_parent() as Node3D
			ys.append(t.origin.y)
			zs.append(t.origin.z - v * dt * i)
		var low: float = ys.min()
		var drift: float = 0.0
		var count: int = 0
		for i: int in range(1, ys.size() - 1):
			if ys[i] <= low + 0.02:
				drift += (zs[i + 1] - zs[i - 1]) / (2.0 * dt)
				count += 1
		var bias: float = absf(drift / maxi(count, 1)) / v
		_check(count > 0 and bias < 0.1, "at %.1f m/s the planted foot doesn't slide (%.0f%% of speed)" % [v, bias * 100.0])
	a.free()
	top.free()


func _test_hamon() -> void:
	var A := FighterState.Action
	var tick: float = 1.0 / Engine.physics_ticks_per_second
	var s := FighterState.new()
	var breathe := _buttons()
	breathe.breathe = true
	var r: FighterSim.StepResult = FighterSim.step(s, breathe, Combat)
	_check(s.action == A.BREATHE and is_equal_approx(r.speed_scale, Combat.breathe_move_scale) and not r.can_jump, "holding breathe breathes and slows you")
	_run(s, breathe, Engine.physics_ticks_per_second - 1)
	var per_second: float = s.hamon / float(FighterState.HAMON_SCALE)
	_check(absf(per_second - Combat.hamon_charge_per_second) < 1.0, "breathing charges about %.0f Hamon a second (got %.1f)" % [Combat.hamon_charge_per_second, per_second])

	# Holding too long runs you out of breath.
	var held: int = Engine.physics_ticks_per_second
	while s.action == A.BREATHE and held < 1000:
		FighterSim.step(s, breathe, Combat)
		held += 1
	_check(held == Combat.breath_max_frames + 1 and s.breath_cd > 0, "breathing too long runs out of breath (after %d frames)" % held)
	_check(s.hamon == CombatTuning.hamon_units(Combat.max_hamon), "the meter tops out at max_hamon")
	FighterSim.step(s, breathe, Combat)
	_check(s.action != A.BREATHE, "winded: can't breathe again right away")
	_run(s, breathe, Combat.winded_frames - 1)
	_check(s.action == A.BREATHE, "and can once winded_frames pass")

	# Spend it: the meter banks, so a plain heavy = special (needs the most), a plain jab = strike.
	var special := _buttons()
	special.heavy = true
	r = FighterSim.step(s, special, Combat)
	_check(s.action == A.HAMON_SPECIAL and r.used_heavy, "a heavy with a full meter throws the Hamon special, no breathe held")
	_check(s.hamon < CombatTuning.hamon_units(Combat.max_hamon - Combat.hamon_special_cost + 1.0), "the special spends its cost")
	s = FighterState.new()
	s.hamon = CombatTuning.hamon_units(Combat.hamon_strike_cost + 1.0)
	var strike := _buttons()
	strike.light = true
	r = FighterSim.step(s, strike, Combat)
	_check(s.action == A.HAMON_STRIKE and r.used_light and s.hamon < CombatTuning.hamon_units(1.0), "a jab with enough banked Hamon becomes the Hamon strike")
	s = FighterState.new()
	s.hamon = CombatTuning.hamon_units(Combat.hamon_strike_cost + 1.0)
	var breathe_jab := _buttons()
	breathe_jab.breathe = true
	breathe_jab.light = true
	FighterSim.step(s, breathe_jab, Combat)
	_check(s.action == A.HAMON_STRIKE, "jabbing while still breathing works too")
	s = FighterState.new()
	s.hamon = CombatTuning.hamon_units(Combat.hamon_strike_cost + 1.0)
	FighterSim.step(s, special, Combat)
	_check(s.action == A.HEAVY and s.hamon >= CombatTuning.hamon_units(Combat.hamon_strike_cost), "a heavy without enough for the special is a plain heavy and keeps the meter")
	s = FighterState.new()
	s.hamon = CombatTuning.hamon_units(Combat.hamon_strike_cost - 1.0)
	FighterSim.step(s, strike, Combat)
	_check(s.action == A.JAB, "without enough Hamon, a jab is a plain jab")
	s = FighterState.new()
	FighterSim.step(s, strike, Combat)
	_run(s, _buttons(), Combat.combo_cancel_frame - 1)
	s.hamon = CombatTuning.hamon_units(Combat.max_hamon)
	FighterSim.step(s, strike, Combat)
	_check(s.action == A.JAB and s.combo == 1, "a chained jab stays a jab; only a fresh one spends Hamon")
	s = FighterState.new()
	s.hamon = CombatTuning.hamon_units(Combat.max_hamon)
	s.dash_grace = 2
	FighterSim.step(s, strike, Combat)
	_check(s.action == A.DASH_JAB and s.hamon > CombatTuning.hamon_units(Combat.max_hamon - 1.0), "a dash jab stays a dash jab and keeps the meter")
	var hits: int = 0
	s = FighterState.new()
	s.hamon = CombatTuning.hamon_units(Combat.hamon_strike_cost + 1.0)
	FighterSim.step(s, strike, Combat)
	hits = _run(s, _buttons(), Combat.hamon_strike.total_frames())
	_check(hits == 1 and s.action == A.NONE, "the Hamon strike hits once and ends")

	# A hit cuts breathing off; the meter fades when you stop.
	s = FighterState.new()
	_run(s, breathe, 30)
	var out: Dictionary = FighterSim.apply_hit(s, Combat.jabs[0], true, Combat)
	_check(out["result"] == FighterSim.HitResult.HIT and s.action == A.HITSTUN, "getting hit stops breathing")
	var before: int = s.hamon
	_run(s, _buttons(), Engine.physics_ticks_per_second)
	var faded: float = (before - s.hamon) / float(FighterState.HAMON_SCALE)
	_check(absf(faded - Combat.hamon_fade_per_second) < 0.01, "Hamon fades %.0f a second when not breathing (got %.2f)" % [Combat.hamon_fade_per_second, faded])
	FighterSim.reset(s, Combat)
	_check(s.hamon == 0, "a new round empties the meter")
	_check(Combat.hamon_special.guard_break and Combat.hamon_strike.chip > 0.0, "the special breaks guard; the strike chips through it")


func _test_pause_menu() -> void:
	var menu := PauseMenu.new()
	root.add_child(menu)
	var picks: Array[String] = []
	menu.character_picked.connect(func(id: String) -> void: picks.append(id))
	menu.setup(PackedStringArray(["a", "b", "c"]), "b", true)
	menu._step(1)
	menu._step(1)
	menu._step(-1)
	_check(picks == ["c", "a", "c"], "character cycler wraps both ways")
	menu.open()
	_check(PauseMenu.is_open, "opening the menu sets is_open")
	menu.close()
	_check(not PauseMenu.is_open, "closing the menu clears is_open")
	menu.open()
	menu.queue_free()
	await process_frame
	_check(not PauseMenu.is_open, "a freed menu doesn't leave input blocked")


func _test_guide() -> void:
	var entries: Array[GuideEntry] = GuideBook.load_entries()
	_check(entries.size() >= 15, "guide finds every mechanic file")
	var ids: Dictionary[StringName, bool] = {}
	var action_re := RegEx.create_from_string("\\[([a-z_0-9]+)\\]")
	var token_re := RegEx.create_from_string("\\{([^}|]+)(?:\\|s)?\\}")
	for e: GuideEntry in entries:
		_check(not ids.has(e.id), "guide id %s is unique" % e.id)
		ids[e.id] = true
		_check(not e.title.is_empty() and not e.summary.is_empty(), "guide %s has a title and summary" % e.id)
		var text: Array[String] = [e.summary, e.timeline_caption]
		text.append_array(Array(e.steps))
		text.append_array(Array(e.tips))
		for t: String in text:
			for tok: RegExMatch in token_re.search_all(t):
				_check(GuideBook.evaluate(tok.get_string(1)) != null, "guide %s: {%s} resolves" % [e.id, tok.get_string(1)])
			for m: RegExMatch in action_re.search_all(GuideBook.fill(t)):
				_check(InputMap.has_action(m.get_string(1)), "guide %s: input [%s] exists" % [e.id, m.get_string(1)])
		var spans: Array[Dictionary] = GuideBook.timeline_spans(e)
		_check(spans.size() == e.timeline.size(), "guide %s: every timing span has a positive length" % e.id)
	# Sections stay in the listed order.
	var last_rank: int = -1
	for e: GuideEntry in entries:
		_check(GuideBook.section_rank(e.section) >= last_rank, "guide sections in order at %s" % e.id)
		last_rank = GuideBook.section_rank(e.section)
	_check(GuideBook.fill("{perfect_block_frames|s}") == GuideBook.seconds(Combat.perfect_block_frames), "guide shows frames as seconds")
	_check(GuideBook.fill("{heavy.damage}") == str(Combat.heavy.damage), "guide reads move numbers")
	var columns: Array[Dictionary] = GuideBook.load_controls()
	_check(columns.size() == 3, "guide controls have three columns")
	var seen_actions: Dictionary[String, bool] = {}
	for col: Dictionary in columns:
		for row: GuideControl in col.rows:
			for a: String in row.actions:
				seen_actions[a] = true
				_check(InputMap.has_action(a), "guide control %s uses a real action" % row.label)
			for tok: RegExMatch in token_re.search_all(row.hint):
				_check(GuideBook.evaluate(tok.get_string(1)) != null, "guide control %s: {%s} resolves" % [row.label, tok.get_string(1)])
			_check(not InputGlyph.for_actions(row.actions, InputGlyph.Device.PAD).is_empty(), "guide control %s shows a controller button" % row.label)
	# Every gameplay action in the Input Map is listed, so a new control can't be forgotten.
	for a: StringName in InputMap.get_actions():
		if not String(a).begins_with("ui_"):
			_check(seen_actions.has(String(a)), "guide controls list the %s action" % a)
	# Glyphs: keyboard and pad bindings both resolve.
	var kb: Array[InputGlyph] = InputGlyph.for_actions(PackedStringArray(["heavy_attack"]), InputGlyph.Device.KEYBOARD)
	_check(kb.size() == 2 and kb[0].kind == "key" and kb[1].kind == "mouse", "heavy shows its key and mouse button")
	var pad: Array[InputGlyph] = InputGlyph.for_actions(PackedStringArray(["move_forward", "move_left"]), InputGlyph.Device.PAD)
	_check(pad.size() == 1 and pad[0].text == "L", "move collapses to one stick on a controller")
	# A page that needs an unlock only shows once it is unlocked.
	var locked := GuideEntry.new()
	locked.requires = &"some_stand"
	_check(GuideBook.passes(locked.requires, []) == false and GuideBook.passes(locked.requires, [&"some_stand"]), "locked guide pages wait for their unlock")
	var panel := GuidePanel.new()
	root.add_child(panel)
	panel.show_tab(GuidePanel.Tab.MECHANICS)
	panel.select_entry(1)
	_check(panel._detail.get_child_count() > 0, "guide shows a mechanic page")
	panel.queue_free()


func _test_perfect_block() -> void:
	var jab: MoveData = Combat.jabs[0]
	var guard := _buttons()
	guard.guard = true
	var idle := _buttons()
	# A fresh guard press just before the hit blocks it perfectly.
	var s := FighterState.new()
	_run(s, guard, Combat.perfect_block_frames)
	var stamina: int = s.stamina
	var out: Dictionary = FighterSim.apply_hit(s, jab, true, Combat)
	_check(out["result"] == FighterSim.HitResult.PERFECT_BLOCK and int(out["damage"]) == 0, "a guard pressed just before the hit is a perfect block")
	_check(s.action == FighterState.Action.GUARD and s.hp == Combat.max_hp and s.stamina >= stamina, "a perfect block costs nothing and keeps guarding")
	# Even a guard break is beaten by perfect timing.
	s = FighterState.new()
	_run(s, guard, 2)
	_check(FighterSim.apply_hit(s, Combat.heavy, true, Combat)["result"] == FighterSim.HitResult.PERFECT_BLOCK, "perfect timing beats a guard break")
	# Not from behind.
	s = FighterState.new()
	_run(s, guard, 2)
	_check(FighterSim.apply_hit(s, jab, false, Combat)["result"] == FighterSim.HitResult.HIT, "no perfect block from behind")
	# Holding guard through a stun doesn't count as a fresh press.
	s = FighterState.new()
	FighterSim.apply_hit(s, jab, true, Combat)
	_run(s, guard, jab.hitstun + 1)
	_check(s.action == FighterState.Action.GUARD and not FighterSim.is_perfect_guard(s), "a guard held through hitstun isn't a perfect block")
	# Mashing guard shrinks the window.
	s = FighterState.new()
	_run(s, guard, 3)
	_run(s, idle, 2)
	_run(s, guard, Combat.perfect_block_spam_frames + 1)
	_check(s.action == FighterState.Action.GUARD and not FighterSim.is_perfect_guard(s), "re-pressing guard right away gets the short window")
	s = FighterState.new()
	_run(s, guard, 3)
	_run(s, idle, Combat.guard_spam_frames + 1)
	_run(s, guard, Combat.perfect_block_spam_frames + 1)
	_check(FighterSim.is_perfect_guard(s), "after a pause the full window is back")
	# The attacker staggers, open to a jab.
	var attacker := FighterState.new()
	var press := _buttons()
	press.light = true
	FighterSim.step(attacker, press, Combat)
	FighterSim.apply_parried(attacker, Combat)
	_check(attacker.action == FighterState.Action.STAGGERED and attacker.is_stunned(), "a perfectly blocked attacker staggers")
	_check(_run(attacker, press, Combat.parry_stagger_frames - 1) == 0 and attacker.action == FighterState.Action.STAGGERED, "and can't act during the stagger")
	_check(Combat.parry_stagger_frames > jab.startup + 2, "the stagger is long enough to punish with a jab")
	# A perfect dash ends the attacker's move, even a barrage, and leaves time to punish.
	attacker = FighterState.new()
	var rush := _buttons()
	rush.barrage = true
	_run(attacker, rush, Combat.barrage.startup + 2)
	_check(attacker.is_barrage(), "(a barrage is going)")
	var dodger := FighterState.new()
	var side_dash := _buttons()
	side_dash.dash = true
	side_dash.move_dir = Vector3.RIGHT
	FighterSim.step(dodger, side_dash, Combat)
	_run(dodger, _buttons(), Combat.dash_iframe_start)
	_check(FighterSim.apply_hit(dodger, Combat.barrage, true, Combat)["result"] == FighterSim.HitResult.PERFECT_DODGE, "dashing into a barrage dodges it perfectly")
	FighterSim.apply_dodged(attacker, Combat)
	_check(attacker.action == FighterState.Action.STAGGERED and attacker.barrage_cd > 0, "a perfect dash ends the attacker's barrage")
	_check(_run(attacker, rush, Combat.perfect_dodge_stagger_frames - 1) == 0 and attacker.action == FighterState.Action.STAGGERED, "and the attacker can't act or barrage again during the stagger")
	# The dodger's punish: dash attack as soon as allowed, from the latest perfect frame.
	var latest: int = Combat.perfect_dash_frames - 1
	var dash_jab_lands: int = (Combat.dash_attack_from - latest) + Combat.dash_jab.startup
	var dash_heavy_lands: int = (Combat.dash_attack_from - latest) + Combat.dash_heavy.startup
	_check(dash_jab_lands < Combat.perfect_dodge_stagger_frames and dash_heavy_lands < Combat.perfect_dodge_stagger_frames,
		"a dash jab or dash knee lands before the stagger ends")
	# And reaches: a sideways dash from barrage range, then the dash jab's lunge.
	var start_gap: float = Combat.barrage.reach + Combat.barrage.radius
	var slid: float = Combat.dash_speed * mini(Combat.dash_attack_from, Combat.dash_move_frames) / FighterSim.TICK_RATE
	var gap: float = sqrt(start_gap * start_gap + slid * slid)
	var dj: MoveData = Combat.dash_jab
	_check(gap <= dj.lunge + dj.reach + dj.radius + Combat.body_radius, "a dash jab reaches after a sideways perfect dash (%.2f m)" % gap)


## The barrage ends in one harder punch: it hits once, harder than a barrage hit, can be
## blocked (never breaks a guard by itself) and leaves the attacker open on block.
func _test_barrage_finisher() -> void:
	var fin: MoveData = Combat.barrage_finisher
	_check(fin != null, "the barrage has a finisher")
	if fin == null:
		return
	_check(fin.damage > Combat.barrage.damage and fin.knockback > Combat.barrage.knockback and fin.hitstop > Combat.barrage.hitstop,
		"the finisher hits harder than a barrage hit")
	_check(not fin.guard_break and fin.hit_interval == 0, "the finisher is one blockable hit, not a guard break")
	_check(fin.blockstun < fin.active + fin.recovery, "a blocked finisher leaves the attacker open")
	# Held to the end, it comes out too, and lands once.
	var hold := _buttons()
	hold.barrage = true
	var s := FighterState.new()
	_run(s, hold, Combat.barrage_max_frames + 1)
	_check(s.action == FighterState.Action.BARRAGE_FINISHER and s.is_attacking() and not s.is_barrage(), "a barrage held to its end finishes too")
	var hits: int = _run(s, hold, fin.total_frames())
	_check(hits == 1 and s.action != FighterState.Action.BARRAGE, "the finisher hits once and doesn't restart the barrage")
	# Out of stamina: no finisher.
	s = FighterState.new()
	_run(s, hold, Combat.barrage.startup + 2)
	s.stamina = 0
	FighterSim.step(s, hold, Combat)
	_check(s.action == FighterState.Action.NONE, "a barrage that runs out of stamina has no finisher")
	# Blocked with stamina to spare: blockstun, not a guard break.
	var guard := _buttons()
	guard.guard = true
	var d := FighterState.new()
	_run(d, guard, 30)
	var res: Dictionary = FighterSim.apply_hit(d, fin, true, Combat)
	_check(res["result"] == FighterSim.HitResult.BLOCKED and d.action == FighterState.Action.BLOCKSTUN, "a guard blocks the finisher")
	# Unblocked it knocks down: hits pass over the fallen, no grab, then back up.
	d = FighterState.new()
	res = FighterSim.apply_hit(d, fin, true, Combat)
	_check(fin.knockdown and res["result"] == FighterSim.HitResult.HIT and d.action == FighterState.Action.KNOCKDOWN, "an unblocked finisher knocks down")
	_check(FighterSim.apply_hit(d, Combat.jabs[0], true, Combat)["result"] == FighterSim.HitResult.IGNORED, "hits pass over a knocked-down fighter")
	_check(not FighterSim.can_be_grabbed(d, Combat), "a knocked-down fighter can't be grabbed")
	var press := _buttons()
	press.light = true
	_run(d, press, Combat.knockdown_frames - 2)
	_check(d.action == FighterState.Action.KNOCKDOWN, "and can't act while down")
	_run(d, _buttons(), 3)
	_check(d.action == FighterState.Action.NONE, "then gets back up")
	_check(Combat.knockdown_rise_frames < Combat.knockdown_frames, "getting up fits in the knockdown")
	var kd: FighterState = FighterState.unpack(FighterState.new().pack())
	kd.action = FighterState.Action.KNOCKDOWN
	_check(FighterState.unpack(kd.pack()) != null, "a knockdown survives packing for the network")
	# The knockout blow still knocks out.
	d = FighterState.new()
	d.hp = 1
	_check(FighterSim.apply_hit(d, fin, true, Combat)["result"] == FighterSim.HitResult.KO and d.action == FighterState.Action.KO, "a finisher that empties health is a knockout")
	# Packed state carries the new action.
	s = FighterState.new()
	_run(s, hold, 20)
	FighterSim.step(s, _buttons(), Combat)
	var back: FighterState = FighterState.unpack(s.pack())
	_check(back != null and back.action == FighterState.Action.BARRAGE_FINISHER, "the finisher survives packing for the network")


func _test_slow_time() -> void:
	var idle := _buttons()
	var s := FighterState.new()
	var press := _buttons()
	press.light = true
	FighterSim.step(s, press, Combat)
	FighterSim.start_slow(s, Combat)
	_check(is_equal_approx(FighterSim.time_rate(s, Combat), Combat.slow_rate_percent / 100.0), "slow time slows the fighter")
	var frame: int = s.frame
	var hits: int = 0
	var slowest: float = 1.0
	for i: int in Combat.slow_ticks:
		var r: FighterSim.StepResult = FighterSim.step(s, idle, Combat)
		slowest = minf(slowest, r.time_rate)
		if r.hit_move != null:
			hits += 1
	var advanced: int = s.frame - frame
	_check(advanced == roundi(Combat.slow_ticks * Combat.slow_rate_percent / 100.0), "only rate x ticks of fight time pass in slow time (%d frames)" % advanced)
	_check(slowest < 1.0, "steps report the slowed time rate")
	_check(s.slow == 0 and is_equal_approx(FighterSim.time_rate(s, Combat), 1.0), "slow time ends after its ticks")
	frame = s.frame
	FighterSim.step(s, idle, Combat)
	_check(s.frame == frame + 1, "and then every tick is a frame again")
	# Held back online: starts after the delay, then runs its full length.
	s = FighterState.new()
	FighterSim.start_slow(s, Combat, 5)
	_run(s, idle, 4)
	_check(s.slow == 0 and is_equal_approx(FighterSim.time_rate(s, Combat), 1.0), "delayed slow time waits")
	FighterSim.step(s, idle, Combat)
	_check(s.slow == Combat.slow_ticks - 1, "then starts")
	_check(FighterSim.slow_time_delay([0], Combat) == 1, "no latency: slow time starts next tick")
	_check(FighterSim.slow_time_delay([0, 100], Combat) == 7, "100 ms round trip: held back 7 ticks")
	_check(FighterSim.slow_time_delay([0, 900], Combat) == roundi(Combat.slow_max_delay * 60), "and capped")
	# Two fighters slowed on the same tick stay in step (the host slows everyone at once).
	var a := FighterState.new()
	var b := FighterState.new()
	FighterSim.start_slow(a, Combat)
	FighterSim.start_slow(b, Combat)
	b.action = FighterState.Action.GUARD
	for i: int in 10:
		FighterSim.step(a, idle, Combat)
		FighterSim.step(b, idle, Combat)
	_check(a.time_acc == b.time_acc and a.slow == b.slow, "fighters slowed together keep the same clock")


func _test_dash_attacks() -> void:
	var dash := _buttons()
	dash.dash = true
	var idle := _buttons()
	var light := _buttons()
	light.light = true
	var heavy := _buttons()
	heavy.heavy = true
	# Shorter end lag.
	_check(Combat.dash_frames - Combat.dash_move_frames <= 2, "the dash recovers in 2 frames or less")
	# A press buffered during the dash comes out as the dash jab once allowed.
	var s := FighterState.new()
	FighterSim.step(s, dash, Combat)
	_run(s, light, Combat.dash_attack_from - 2)
	_check(s.action == FighterState.Action.DASH, "attacks wait for the late part of the dash")
	_run(s, light, 2)
	_check(s.action == FighterState.Action.DASH_JAB, "a buffered jab comes out of the dash as the dash jab")
	# Just after the dash: the knee.
	s = FighterState.new()
	FighterSim.step(s, dash, Combat)
	_run(s, idle, Combat.dash_frames)
	_check(s.action == FighterState.Action.NONE and s.dash_grace > 0, "the dash ends with a short dash-attack window")
	FighterSim.step(s, heavy, Combat)
	_check(s.action == FighterState.Action.DASH_HEAVY, "heavy just after a dash is the dash knee")
	_check(Combat.dash_heavy.guard_break, "the dash knee breaks guard")
	# Too late: the normal jab.
	s = FighterState.new()
	FighterSim.step(s, dash, Combat)
	_run(s, idle, Combat.dash_frames + Combat.dash_attack_grace + 1)
	FighterSim.step(s, light, Combat)
	_check(s.action == FighterState.Action.JAB, "after the window it's the normal jab")
	# The dash barrage drives forward over its lunge frames, past its startup.
	s = FighterState.new()
	var barrage := _buttons()
	barrage.barrage = true
	FighterSim.step(s, dash, Combat)
	_run(s, barrage, Combat.dash_attack_from)
	_check(s.action == FighterState.Action.DASH_BARRAGE and s.is_barrage(), "holding barrage out of a dash is the dash barrage")
	_run(s, barrage, Combat.dash_barrage.startup + 2)
	var r: FighterSim.StepResult = FighterSim.step(s, barrage, Combat)
	_check(r.lunge_speed > 0.0 and s.frame > Combat.dash_barrage.startup, "the dash barrage keeps driving forward while it hits")
	var jab_hits: int = _run(s, barrage, 30)
	_check(jab_hits > 3, "and keeps hitting (%d)" % jab_hits)


func _test_barrage_clash() -> void:
	var barrage := _buttons()
	barrage.barrage = true
	var a := FighterState.new()
	var b := FighterState.new()
	_run(a, barrage, Combat.barrage.startup + 2)
	_run(b, barrage, Combat.barrage.startup + 2)
	# Facing each other 1.5 m apart (yaw 0 faces -Z).
	var pa := Vector3(0, 0, 0)
	var pb := Vector3(0, 0, -1.5)
	_check(FighterSim.can_clash(a, pa, 0.0, b, pb, PI, Combat), "two barrages face to face clash")
	_check(not FighterSim.can_clash(a, pa, PI, b, pb, PI, Combat), "not when one faces away")
	_check(not FighterSim.can_clash(a, pa, 0.0, b, Vector3(0, 0, -4.0), PI, Combat), "not from far away")
	FighterSim.start_clash(a)
	FighterSim.start_clash(b)
	var tap := _buttons()
	tap.barrage = true
	var idle := _buttons()
	var r: FighterSim.StepResult = FighterSim.step(a, idle, Combat)
	FighterSim.step(b, idle, Combat)
	_check(not r.input_moves and r.hit_move == null, "a clash holds both fighters in place")
	for i: int in Combat.clash_frames:
		# a taps every 8 ticks, b every 12; held down for half of each.
		FighterSim.step(a, tap if i % 8 < 4 else idle, Combat)
		FighterSim.step(b, tap if i % 12 < 6 else idle, Combat)
	_check(FighterSim.clash_done(a, Combat) and FighterSim.clash_done(b, Combat), "the clash runs its length")
	_check(a.clash_taps > b.clash_taps and a.clash_taps >= 10, "taps are counted on each press (%d vs %d)" % [a.clash_taps, b.clash_taps])
	# Holding or toggling every tick doesn't beat the tap limit.
	var cheat := FighterState.new()
	FighterSim.start_clash(cheat)
	for i: int in Combat.clash_frames:
		FighterSim.step(cheat, tap if i % 2 == 0 else idle, Combat)
	_check(cheat.clash_taps <= ceili(float(Combat.clash_frames) / Combat.clash_tap_min_ticks), "taps are capped (%d)" % cheat.clash_taps)
	var holder := FighterState.new()
	FighterSim.start_clash(holder)
	_run(holder, tap, Combat.clash_frames)
	_check(holder.clash_taps <= 1, "holding the button is one tap")
	var winner: int = FighterSim.rule_clash(a, b, Combat)
	_check(winner == 1 and a.action == FighterState.Action.NONE and a.barrage_cd > 0, "more taps wins the clash")
	var out: Dictionary = FighterSim.apply_clash_loss(b, Combat)
	_check(b.action == FighterState.Action.HITSTUN and b.hp == Combat.max_hp - Combat.clash_finisher.damage and int(out["damage"]) > 0, "the loser takes the finisher")
	# Answering a blocked barrage: a barrage can start out of its blockstun.
	var blocker := FighterState.new()
	var guard := _buttons()
	guard.guard = true
	_run(blocker, guard, Combat.perfect_block_frames + 1)
	var bo: Dictionary = FighterSim.apply_hit(blocker, Combat.barrage, true, Combat)
	_check(bo["result"] == FighterSim.HitResult.BLOCKED and blocker.rush_answer > 0, "a blocked barrage hit can be answered")
	FighterSim.step(blocker, barrage, Combat)
	_check(blocker.action == FighterState.Action.BARRAGE, "holding barrage in its blockstun starts your own")
	var jabbed := FighterState.new()
	_run(jabbed, guard, Combat.perfect_block_frames + 1)
	FighterSim.apply_hit(jabbed, Combat.jabs[0], true, Combat)
	FighterSim.step(jabbed, barrage, Combat)
	_check(jabbed.action == FighterState.Action.BLOCKSTUN, "but not out of a blocked jab")
	# A barrage still in startup clashes too (otherwise the first hit would always win).
	var late := FighterState.new()
	FighterSim.step(late, barrage, Combat)
	var early := FighterState.new()
	_run(early, barrage, Combat.barrage.startup + 2)
	_check(FighterSim.can_clash(early, pa, 0.0, late, pb, PI, Combat), "a barrage in startup clashes with one already hitting")
	# A near tie pushes both apart.
	var c := FighterState.new()
	var d := FighterState.new()
	FighterSim.start_clash(c)
	FighterSim.start_clash(d)
	c.clash_taps = 10
	d.clash_taps = 11
	_check(FighterSim.rule_clash(c, d, Combat) == 0, "a one-tap lead is a tie")
	FighterSim.apply_clash_tie(c, Combat)
	r = FighterSim.step(c, idle, Combat)
	_check(c.action == FighterState.Action.BLOCKSTUN and not r.input_moves, "a tie throws both back so the push slides out")
	# Dash-cancelling a barrage starts its cooldown (no endless dash barrages).
	var dc := FighterState.new()
	_run(dc, tap, Combat.barrage.startup + 3)
	var dash_tap := _buttons()
	dash_tap.dash = true
	dash_tap.barrage = true
	FighterSim.step(dc, dash_tap, Combat)
	_check(dc.action == FighterState.Action.DASH and dc.barrage_cd > 0, "a dash out of a barrage starts the barrage cooldown")
	_run(dc, tap, Combat.dash_frames + 2)
	_check(dc.action != FighterState.Action.DASH_BARRAGE, "so it can't chain into a dash barrage")
	# Without the host's ruling a clash lets go by itself.
	var e := FighterState.new()
	FighterSim.start_clash(e)
	_run(e, idle, Combat.clash_frames + Combat.clash_ruling_timeout)
	_check(e.action == FighterState.Action.NONE, "a clash with no ruling lets go")


## Steps a CpuBrain's own fighter through `ticks` ticks against an opponent whose state
## each tick comes from `their_at` (already delayed by the CPU's reaction, as it sees it).
## Returns the CPU's state on the last tick.
func _cpu_run(brain: CpuBrain, my: FighterState, their_at: Callable, ticks: int, dist: float = 1.5) -> FighterState:
	for k: int in ticks:
		var f := Codec.InputFrame.new()
		var stick: Vector2 = brain.decide(my, their_at.call(k), dist, Vector2(0, -1), Combat, f)
		brain.take_presses(f)
		var b := _buttons()
		b.light = f.light
		b.heavy = f.heavy
		b.dash = f.dash
		b.grab = f.grab
		b.guard = f.guard
		b.barrage = f.barrage
		b.breathe = f.breathe
		b.move_dir = Vector3(stick.x, 0, stick.y)
		brain.used(FighterSim.step(my, b, Combat))
	return my


## The state of a fighter `frame` ticks into `action` (NONE before frame 0).
func _cpu_seen(action: FighterState.Action, frame: int, serial: int = 1) -> FighterState:
	var s := FighterState.new()
	FighterSim.reset(s, Combat)
	if frame >= 0:
		s.action = action
		s.frame = frame
		s.serial = serial
	return s


func _test_cpu_brain() -> void:
	var tuning: CpuTuning = load("res://data/cpu_tuning.tres")
	_check(tuning != null and tuning.reaction_ticks.size() == CpuBrain.DIFFICULTY_NAMES.size(), "cpu tuning loads, one value per difficulty")
	var clamp_brain := CpuBrain.new(7)
	_check(clamp_brain.difficulty == CpuBrain.Difficulty.HARD, "cpu difficulty is clamped")
	# A heavy (a guard break) coming: a plain guard loses, so a good answer is a perfect
	# block, a dodge, or a jab before it lands. Hard finds one far more often than Easy.
	var heavy: MoveData = Combat.heavy
	var good: Array[int] = [0, 0, 0]
	var plain_guard_hard: int = 0
	for level: int in 3:
		for trial: int in 200:
			var brain := CpuBrain.new(level, trial)
			var r: int = tuning.reaction_ticks[level]
			var my := FighterState.new()
			FighterSim.reset(my, Combat)
			my = _cpu_run(brain, my, func(k: int) -> FighterState: return _cpu_seen(FighterState.Action.HEAVY, k - r), heavy.startup)
			var jab_out: bool = my.action == FighterState.Action.JAB and my.frame >= Combat.jabs[0].startup
			if FighterSim.is_perfect_guard(my) or FighterSim.is_invulnerable(my, Combat) or jab_out:
				good[level] += 1
			elif level == CpuBrain.Difficulty.HARD and my.is_guarding():
				plain_guard_hard += 1
	_check(good[2] > 100 and good[2] > good[1] and good[1] >= good[0], "cpu answers a heavy well, more often on harder levels (%s)" % str(good))
	_check(plain_guard_hard * 3 < good[2], "hard cpu mostly answers a guard break with more than a guard (%d guarded, %d answered)" % [plain_guard_hard, good[2]])
	# A staggered opponent in reach gets punished, mostly with the heavy.
	var punished: int = 0
	for trial: int in 50:
		var brain := CpuBrain.new(CpuBrain.Difficulty.HARD, trial)
		var my := FighterState.new()
		FighterSim.reset(my, Combat)
		var stagger := func(k: int) -> FighterState:
			var s: FighterState = _cpu_seen(FighterState.Action.STAGGERED, k)
			s.stun = Combat.perfect_dodge_stagger_frames
			return s
		my = _cpu_run(brain, my, stagger, 6)
		if my.action == FighterState.Action.HEAVY or my.action == FighterState.Action.JAB:
			punished += 1
	_check(punished >= 35, "hard cpu punishes a stagger (%d of 50)" % punished)
	# Easy never punishes; Normal punishes a whiffed heavy but not a jab's short recovery.
	var punish_counts: Dictionary = {"easy": 0, "normal_heavy": 0, "normal_jab": 0}
	for level: int in [0, 1]:
		for kind: int in 2:
			for trial: int in 40:
				var brain := CpuBrain.new(level, trial)
				var my := FighterState.new()
				FighterSim.reset(my, Combat)
				var action: FighterState.Action = FighterState.Action.HEAVY if kind == 0 else FighterState.Action.JAB
				var m: MoveData = Combat.heavy if kind == 0 else Combat.jabs[0]
				var whiff := func(k: int) -> FighterState: return _cpu_seen(action, m.startup + m.active + k)
				my = _cpu_run(brain, my, whiff, 4)
				if my.is_attacking():
					var key: String = "easy" if level == 0 else ("normal_heavy" if kind == 0 else "normal_jab")
					punish_counts[key] += 1
	_check(punish_counts["easy"] == 0, "easy cpu never punishes (%d)" % punish_counts["easy"])
	_check(punish_counts["normal_heavy"] >= 15 and punish_counts["normal_jab"] == 0, "normal cpu punishes a whiffed heavy (%d of 40), not a jab (%d)" % [punish_counts["normal_heavy"], punish_counts["normal_jab"]])
	# Caught in a grab: it presses grab to break inside the window, Hard more than Easy.
	var broke: Array[int] = [0, 0, 0]
	for level: int in [0, 2]:
		for trial: int in 100:
			var brain := CpuBrain.new(level, trial)
			var my := FighterState.new()
			FighterSim.reset(my, Combat)
			var thrower := FighterState.new()
			FighterSim.reset(thrower, Combat)
			FighterSim.start_throw(thrower, my, Combat)
			for k: int in Combat.throw_break_frames + 2:
				var f := Codec.InputFrame.new()
				brain.decide(my, thrower, 0.9, Vector2(0, -1), Combat, f)
				brain.take_presses(f)
				var b := _buttons()
				b.grab = f.grab
				var res: FighterSim.StepResult = FighterSim.step(my, b, Combat)
				brain.used(res)
				if res.broke_free:
					broke[level] += 1
					break
	_check(broke[2] > broke[0] and broke[2] > 50, "cpu breaks grabs, hard more than easy (%s)" % str(broke))
	# Knocked you out of reach: Hard breathes for Hamon, Easy never does.
	var breathed: Array[int] = [0, 0, 0]
	for level: int in [0, 2]:
		for trial: int in 50:
			var brain := CpuBrain.new(level, trial)
			var my := FighterState.new()
			FighterSim.reset(my, Combat)
			var knocked := func(k: int) -> FighterState:
				var s: FighterState = _cpu_seen(FighterState.Action.HITSTUN, k)
				s.stun = 40
				return s
			my = _cpu_run(brain, my, knocked, 10, 5.0)
			if my.action == FighterState.Action.BREATHE:
				breathed[level] += 1
	_check(breathed[2] >= 15 and breathed[0] == 0, "hard cpu breathes when you're knocked back (%s)" % str(breathed))
	# Hard with the meter for the special spends it on the heavy, not on a jab's strike.
	var spent_special: int = 0
	for trial: int in 50:
		var brain := CpuBrain.new(CpuBrain.Difficulty.HARD, trial)
		var my := FighterState.new()
		FighterSim.reset(my, Combat)
		my.hamon = CombatTuning.hamon_units(Combat.hamon_special_cost + 10.0)
		for k: int in 200:
			my = _cpu_run(brain, my, func(_k: int) -> FighterState: return _cpu_seen(FighterState.Action.NONE, -1), 1, 1.5)
			if my.action == FighterState.Action.HAMON_SPECIAL or my.action == FighterState.Action.HAMON_STRIKE:
				break
		if my.action == FighterState.Action.HAMON_SPECIAL:
			spent_special += 1
	_check(spent_special >= 30, "hard cpu saves a full meter for the Hamon special (%d of 50)" % spent_special)
	# A guard held while knocked down is up on the first frame back on your feet.
	var downed := FighterState.new()
	FighterSim.reset(downed, Combat)
	downed.action = FighterState.Action.KNOCKDOWN
	downed.stun = Combat.knockdown_frames
	var hold_guard := _buttons()
	hold_guard.guard = true
	_run(downed, hold_guard, Combat.knockdown_frames)
	_check(downed.action == FighterState.Action.GUARD, "a guard held through a knockdown is up as you rise")
	# You're knocked down (no hits land): Hard never swings at you on the ground, and
	# times its jab to land just after you get up, leaving time to guard.
	var early: int = 0
	var on_rise: int = 0
	var jab0: MoveData = Combat.jabs[0]
	for trial: int in 50:
		var brain := CpuBrain.new(CpuBrain.Difficulty.HARD, trial)
		var r: int = tuning.reaction_ticks[2]
		var my := FighterState.new()
		FighterSim.reset(my, Combat)
		var down := func(k: int) -> FighterState:
			var s: FighterState = _cpu_seen(FighterState.Action.KNOCKDOWN, k - r)
			s.stun = Combat.knockdown_frames
			if k - r >= Combat.knockdown_frames:
				s = _cpu_seen(FighterState.Action.NONE, -1)
			return s
		for k: int in Combat.knockdown_frames + tuning.wakeup_delay[2] + 12:
			my = _cpu_run(brain, my, func(_k: int) -> FighterState: return down.call(k), 1, 1.4)
			if my.is_attacking() and my.frame == jab0.startup:
				var delay: int = tuning.wakeup_delay[2]
				if k < Combat.knockdown_frames + delay:
					early += 1
				elif k <= Combat.knockdown_frames + delay + 4:
					on_rise += 1
				break
	_check(early == 0, "hard cpu's wake-up jab leaves time to guard (%d too early)" % early)
	_check(on_rise >= 25, "hard cpu times a jab to land as you get up (%d of 50)" % on_rise)
	# In a clash it mashes barrage at its difficulty's pace.
	var masher := CpuBrain.new(CpuBrain.Difficulty.NORMAL, 1)
	var clash := FighterState.new()
	FighterSim.reset(clash, Combat)
	FighterSim.start_clash(clash)
	var presses: int = 0
	var was: bool = false
	for k: int in 60:
		var f := Codec.InputFrame.new()
		masher.decide(clash, clash, 1.0, Vector2(0, -1), Combat, f)
		if f.barrage and not was:
			presses += 1
		was = f.barrage
	_check(presses == ceili(60.0 / tuning.clash_mash_period[1]), "cpu mashes in a clash (%d presses a second)" % presses)


func _test_grab() -> void:
	var idle := _buttons()
	var grab := _buttons()
	grab.grab = true
	var g: MoveData = Combat.grab
	_check(g != null and Combat.throw_knee != null and Combat.throw_finish != null, "grab moves load")
	# Pressing grab starts the reach; it checks a catch on each active frame.
	var s := FighterState.new()
	FighterSim.reset(s, Combat)
	var stamina: int = s.stamina
	var r: FighterSim.StepResult = FighterSim.step(s, grab, Combat)
	_check(s.action == FighterState.Action.GRAB and r.used_grab and s.stamina < stamina, "grab starts and costs stamina")
	var checks: int = _run(s, idle, g.startup + g.active)
	_check(checks == g.active, "a grab checks a catch on each active frame (%d)" % checks)
	_run(s, idle, g.recovery)
	_check(s.action == FighterState.Action.NONE, "a whiffed grab recovers after its recovery")
	# What a grab can catch: guards (perfect ones too), idle, breathing, whiff recovery.
	var target := FighterState.new()
	FighterSim.reset(target, Combat)
	var guard := _buttons()
	guard.guard = true
	FighterSim.step(target, guard, Combat)
	_check(FighterSim.is_perfect_guard(target) and FighterSim.can_be_grabbed(target, Combat), "a grab catches a perfect guard")
	var jabbing := FighterState.new()
	FighterSim.reset(jabbing, Combat)
	var light := _buttons()
	light.light = true
	FighterSim.step(jabbing, light, Combat)
	_check(not FighterSim.can_be_grabbed(jabbing, Combat), "a strike in startup slips a grab")
	_run(jabbing, idle, Combat.jabs[0].startup + Combat.jabs[0].active)
	_check(jabbing.action == FighterState.Action.JAB and FighterSim.can_be_grabbed(jabbing, Combat), "a jab's recovery can be grabbed")
	var dashing := FighterState.new()
	FighterSim.reset(dashing, Combat)
	var dash := _buttons()
	dash.dash = true
	FighterSim.step(dashing, dash, Combat)
	FighterSim.step(dashing, idle, Combat)
	_check(not FighterSim.can_be_grabbed(dashing, Combat), "the dash's i-frames slip a grab")
	var reaching := FighterState.new()
	FighterSim.reset(reaching, Combat)
	FighterSim.step(reaching, grab, Combat)
	_check(FighterSim.is_reaching(reaching, Combat) and not FighterSim.can_be_grabbed(reaching, Combat), "a grab in its reach isn't caught (it's a break)")
	# Caught: the thrower knees, then throws, at fixed frames; the victim can't act.
	var thrower := FighterState.new()
	FighterSim.reset(thrower, Combat)
	var victim := FighterState.new()
	FighterSim.reset(victim, Combat)
	FighterSim.start_throw(thrower, victim, Combat)
	_check(thrower.action == FighterState.Action.THROWING and victim.action == FighterState.Action.GRABBED and victim.is_stunned(), "a catch holds both")
	var knee_at: int = -1
	var throw_at: int = -1
	for i: int in Combat.throw_total_frames:
		var tr: FighterSim.StepResult = FighterSim.step(thrower, idle, Combat)
		if tr.hit_move == Combat.throw_knee:
			knee_at = i + 1
		elif tr.hit_move == Combat.throw_finish:
			throw_at = i + 1
		FighterSim.step(victim, idle, Combat)
	_check(knee_at == Combat.throw_knee_frame and throw_at == Combat.throw_frame, "the knee and throw land on their frames (%d, %d)" % [knee_at, throw_at])
	_check(thrower.action == FighterState.Action.NONE, "the thrower is free after the throw")
	_check(victim.action == FighterState.Action.NONE, "a victim whose throw never came is let go")
	var hp: int = victim.hp
	FighterSim.start_throw(thrower, victim, Combat)
	FighterSim.apply_throw_hit(victim, Combat.throw_knee, false)
	_check(victim.action == FighterState.Action.GRABBED and victim.hp == hp - Combat.throw_knee.damage, "the knee hurts but keeps them held")
	FighterSim.apply_throw_hit(victim, Combat.throw_finish, true)
	_check(victim.action == FighterState.Action.HITSTUN and victim.stun == Combat.throw_finish.hitstun, "the throw leaves them in hitstun")
	_check(victim.hp == hp - Combat.throw_knee.damage - Combat.throw_finish.damage, "a throw deals knee + throw damage")
	# Breaking free: grab pressed within the window.
	FighterSim.reset(victim, Combat)
	FighterSim.start_throw(thrower, victim, Combat)
	_run(victim, idle, Combat.throw_break_frames - 1)
	var br: FighterSim.StepResult = FighterSim.step(victim, grab, Combat)
	_check(br.broke_free and victim.action == FighterState.Action.BLOCKSTUN, "grab pressed in the window breaks free")
	FighterSim.reset(victim, Combat)
	FighterSim.start_throw(thrower, victim, Combat)
	_run(victim, idle, Combat.throw_break_frames)
	br = FighterSim.step(victim, grab, Combat)
	_check(not br.broke_free and victim.action == FighterState.Action.GRABBED, "too late to break")
	# New actions pack and unpack.
	var back: FighterState = FighterState.unpack(victim.pack())
	_check(back != null and back.action == FighterState.Action.GRABBED, "GRABBED packs")


func _test_donut() -> void:
	var idle := _buttons()
	var special := _buttons()
	special.special = true
	var d: MoveData = Combat.donut
	_check(d != null and Combat.donut_impale != null and Combat.donut_rip != null, "Donut moves load")
	# Pressing special starts the lunge and the cooldown; it checks a catch each active frame.
	var s := FighterState.new()
	FighterSim.reset(s, Combat)
	var r: FighterSim.StepResult = FighterSim.step(s, special, Combat)
	_check(s.action == FighterState.Action.DONUT and r.used_special and s.special_cd > 0, "Donut starts and goes on cooldown")
	_check(FighterSim.is_reaching(s, Combat), "Donut in its lunge counts as a grab reaching (a grab meeting it breaks)")
	var checks: int = _run(s, idle, d.startup + d.active)
	_check(checks == d.active, "Donut checks a catch on each active frame (%d)" % checks)
	_run(s, idle, d.recovery)
	_check(s.action == FighterState.Action.NONE, "a whiffed Donut ends after its recovery")
	FighterSim.step(s, special, Combat)
	_check(s.action == FighterState.Action.NONE, "Donut can't be used again while on cooldown")
	_run(s, idle, Combat.donut_cooldown)
	FighterSim.step(s, special, Combat)
	_check(s.action == FighterState.Action.DONUT, "Donut is back after its cooldown")
	# Caught: impale, then rip, on their frames; the victim can't break out.
	var attacker := FighterState.new()
	FighterSim.reset(attacker, Combat)
	var victim := FighterState.new()
	FighterSim.reset(victim, Combat)
	FighterSim.start_impale(attacker, victim, Combat)
	_check(attacker.action == FighterState.Action.DONUT_HOLD and victim.action == FighterState.Action.IMPALED and victim.is_stunned(), "a Donut catch impales")
	var grab := _buttons()
	grab.grab = true
	var vr: FighterSim.StepResult = FighterSim.step(victim, grab, Combat)
	_check(not vr.broke_free and victim.action == FighterState.Action.IMPALED, "Donut can't be broken like a grab")
	_check(not FighterSim.can_be_grabbed(victim, Combat) and not FighterSim.can_be_grabbed(attacker, Combat), "nobody in a Donut can be grabbed")
	var impale_at: int = -1
	var rip_at: int = -1
	for i: int in Combat.donut_end_tick():
		var ar: FighterSim.StepResult = FighterSim.step(attacker, idle, Combat)
		if ar.hit_move == Combat.donut_impale:
			impale_at = i + 1
		elif ar.hit_move == Combat.donut_rip:
			rip_at = i + 1
	_check(impale_at == Combat.donut_impale_frame and rip_at == Combat.donut_rip_tick() and Combat.donut_rip_tick() > Combat.donut_rip_frame, "impale and rip (after the impale freeze) land on their frames (%d, %d)" % [impale_at, rip_at])
	_check(attacker.action == FighterState.Action.NONE, "the attacker is free after the rip")
	var hp: int = victim.hp
	FighterSim.apply_throw_hit(victim, Combat.donut_impale, false)
	FighterSim.apply_throw_hit(victim, Combat.donut_rip, true, Combat.knockdown_frames)
	_check(victim.hp == hp - Combat.donut_impale.damage - Combat.donut_rip.damage and victim.action == FighterState.Action.KNOCKDOWN, "Donut deals impale + rip and knocks them down")
	_check(is_equal_approx(Combat.donut_draw_frame(float(Combat.donut_impale_frame + Combat.donut_impale_freeze())), float(Combat.donut_impale_frame)), "Donut's drawn frame holds on the impale through its freeze")
	_check(is_equal_approx(Combat.donut_draw_frame(float(Combat.donut_end_tick())), float(Combat.donut_total_frames)), "Donut's drawn frames end with the hold")
	var back: FighterState = FighterState.unpack(attacker.pack())
	_check(back != null and back.special_cd == attacker.special_cd, "special cooldown packs")
	_check(FighterState.unpack(victim.pack()) != null, "IMPALED packs")
	# Switched off: the button does nothing.
	var off: CombatTuning = Combat.duplicate()
	off.donut_enabled = false
	var o := FighterState.new()
	FighterSim.reset(o, off)
	FighterSim.step(o, special, off)
	_check(o.action == FighterState.Action.NONE, "Donut switched off does nothing")
	# The hole: a front-to-back tunnel through a solid block, rim recoloured.
	var block := PackedByteArray()
	for x: int in 8:
		for y: int in 10:
			for z: int in 10:
				block.append_array([x, y, z, 1])
	var pal := PackedColorArray()
	pal.resize(256)
	var model: Dictionary = {"size": Vector3i(8, 10, 10), "voxels": block, "palette": pal}
	var line: Vector2 = CharacterModel._hole_line(model, 0.5)
	_check(is_equal_approx(line.x, 5.0) and is_equal_approx(line.y, 5.0), "the hole is centred on the body (%s)" % line)
	var carved: Dictionary = CharacterModel.carve_hole(model, line, 2.0, 1.0, Color.RED)
	var left: int = (carved["voxels"] as PackedByteArray).size() / 4
	_check(left < 800 and left > 600 and left % 8 == 0, "the hole goes all the way through (%d of 800 left)" % left)
	var rim: int = 0
	for i: int in left:
		if (carved["voxels"] as PackedByteArray)[i * 4 + 3] != 1:
			rim += 1
	_check(rim > 0 and (carved["palette"] as PackedColorArray)[254] == Color.RED, "the hole has a rim")
	var gore: Dictionary = CharacterModel.carve_hole(model, line, 2.0, 1.0, Color.RED, true)
	var shades: Dictionary = {}
	for i: int in (gore["voxels"] as PackedByteArray).size() / 4:
		shades[(gore["voxels"] as PackedByteArray)[i * 4 + 3]] = true
	_check(shades.size() >= 4, "the gory hole mixes blood and flesh shades (%d colours)" % shades.size())
	_check(CharacterModel.carve_hole(model, line, 2.0, 1.0, Color.RED, true)["voxels"] == gore["voxels"], "the gory hole is the same every time (every peer sees one wound)")


func _test_changelog() -> void:
	var note: Dictionary = Changelog.parse_note("# comment\nNew: A thing\n\nfixed:  Another  \nRelease: playtest-x\n")
	_check(note.release == "playtest-x" and note.items.size() == 2 and note.errors.is_empty(), "changelog note parses")
	_check(note.items[1].kind == "fixed" and note.items[1].text == "Another", "changelog note kinds are case-insensitive")
	_check(Changelog.parse_note("Added a thing").errors.size() == 1, "changelog note flags a line with no kind")
	# Every note in the repo must parse, so a typo fails here instead of at release time.
	for file: String in DirAccess.get_files_at("res://changes"):
		if file.ends_with(".md") and file.to_lower() != "readme.md":
			var n: Dictionary = Changelog.parse_note(FileAccess.get_file_as_string("res://changes".path_join(file)))
			_check(n.errors.is_empty() and not n.items.is_empty(), "changes/%s has valid notes" % file)
	var entries: Array[Dictionary] = [
		{"version": "playtest-c", "title": "Update 3", "items": [{"kind": "new", "text": "c"}]},
		{"version": "playtest-b", "title": "Update 2", "items": [{"kind": "new", "text": "b"}]},
		{"version": "playtest-a", "title": "Update 1", "items": [{"kind": "new", "text": "a"}]},
	]
	_check(Changelog.unseen(entries, "playtest-a").size() == 2, "What's new shows every update since the last one seen")
	_check(Changelog.unseen(entries, "playtest-c").is_empty(), "What's new shows nothing when up to date")
	_check(Changelog.unseen(entries, "").size() == 1, "What's new shows only the newest update when the last one is unknown")
	_check(Changelog.short_date("2026-12-16") == "Dec 16" and Changelog.short_date("soon") == "soon", "changelog short dates")
	var md: String = Changelog.to_markdown({"items": [{"kind": "fixed", "text": "f"}, {"kind": "new", "text": "n"}]})
	_check(md == "**New**\n- n\n\n**Fixed**\n- f", "release notes group by kind")
	var path: String = "user://test_changelog.json"
	var f := FileAccess.open(path, FileAccess.WRITE)
	f.store_string(JSON.stringify({"format": Changelog.FORMAT_VERSION, "entries": entries}))
	f.close()
	_check(Changelog.load_entries(path).size() == 3, "changelog.json loads")
	_check(Changelog.load_entries("user://no_changelog.json").is_empty(), "missing changelog.json gives no entries")
	DirAccess.remove_absolute(ProjectSettings.globalize_path(path))
## A box body with a skirt band: the band is cut into front and back pieces on springs,
## which sit at rest when still, swing on a hard stop, settle again, and hold during
## hitstop.
func _test_loose_parts() -> void:
	var dir: String = CharacterModel.USER_DIR
	DirAccess.make_dir_recursive_absolute(dir + "zz_loose_test_parts")
	var size := Vector3i(8, 8, 60)
	var pal := PackedColorArray()
	pal.resize(256)
	pal.fill(Color(0.3, 0.3, 0.5))
	var hips := PackedByteArray()
	var torso := PackedByteArray()
	for z: int in range(20, 50):
		for y: int in range(1, 7):
			for x: int in range(1, 7):
				(hips if z < 30 else torso).append_array([x, y, z, 1])
	var body := hips.duplicate()
	body.append_array(torso)
	VoxWriter.write_vox(dir + "zz_loose_test.vox", {"size": size, "voxels": body, "palette": pal})
	VoxWriter.write_vox(dir + "zz_loose_test_parts/hips.vox", {"size": size, "voxels": hips, "palette": pal})
	VoxWriter.write_vox(dir + "zz_loose_test_parts/torso.vox", {"size": size, "voxels": torso, "palette": pal})
	var side := {"voxel_size": 0.03, "parts": {
		"hips": {"file": "zz_loose_test_parts/hips.vox", "pivot": [0.0, 0.75, 0.0]},
		"torso": {"file": "zz_loose_test_parts/torso.vox", "pivot": [0.0, 0.9, 0.0]}},
		"loose": [{"name": "skirt", "from": ["hips"], "parent": "hips",
			"box": [[-1, 0.0, -1], [1, 0.85, 1]], "shell": 1, "split": "fb"}]}
	var f := FileAccess.open(dir + "zz_loose_test.json", FileAccess.WRITE)
	f.store_string(JSON.stringify(side))
	f.close()

	var holder := Node3D.new()
	root.add_child(holder)
	var model := CharacterModel.new()
	model.model_id = "zz_loose_test"
	holder.add_child(model)
	model.reload()
	var lp: LooseParts = model.get_loose()
	_check(lp != null and lp._pieces.size() == 2, "a skirt band split front/back makes two loose pieces")
	if lp == null or lp._pieces.size() != 2:
		return
	lp.set_process(false)
	var hips_mesh: MeshInstance3D = model.get_part("hips").get_node("Mesh") as MeshInstance3D
	_check(hips_mesh.mesh != null and hips_mesh.mesh.get_surface_count() == 1, "the hips keep their core under the skirt")
	var front: Dictionary = lp._pieces[0] if (lp._pieces[0]["node"] as Node3D).name.ends_with("f") else lp._pieces[1]
	var swing := func() -> float:
		return rad_to_deg((front["node"] as Node3D).basis.get_rotation_quaternion().get_angle())
	var dt: float = 1.0 / 60.0
	for i: int in 60:
		lp._process(dt)
	_check(swing.call() < 0.5, "standing still, the skirt hangs at rest (%.2f deg)" % swing.call())
	# Run forward (-Z) at 5 m/s, then stop dead: the front piece swings out.
	for i: int in 30:
		holder.position.z -= 5.0 * dt
		lp._process(dt)
	var peak: float = 0.0
	for i: int in 20:
		lp._process(dt)
		peak = maxf(peak, swing.call())
	_check(peak > 5.0, "a hard stop swings the front of the skirt out (%.1f deg)" % peak)
	# Hitstop: the animator's freeze holds the cloth still.
	var anim := RigAnimator.new()
	anim.set_process(false)
	model.add_child(anim)
	lp.animator = anim
	anim.freeze(0.5)
	var held: float = swing.call()
	for i: int in 10:
		lp._process(dt)
	_check(absf(swing.call() - held) < 0.01, "hitstop freezes the cloth")
	anim._freeze_left = 0.0
	for i: int in 240:
		lp._process(dt)
	_check(swing.call() < 1.0, "then it settles back to rest (%.2f deg)" % swing.call())
	holder.queue_free()
	for file: String in ["zz_loose_test.vox", "zz_loose_test.json", "zz_loose_test_parts/hips.vox", "zz_loose_test_parts/torso.vox"]:
		DirAccess.remove_absolute(dir + file)
	DirAccess.remove_absolute(dir + "zz_loose_test_parts")


func _test_net_fingerprint() -> void:
	var fp: String = NetFingerprint.compute()
	_check(fp.length() == NetFingerprint.LENGTH and fp.is_valid_hex_number(), "fingerprint is %d hex digits" % NetFingerprint.LENGTH)
	_check(NetFingerprint.compute() == fp, "fingerprint is stable")
	_check(NetFingerprint.current() == fp, "run from source, current() hashes the source")
	var a: Dictionary[String, String] = {"res://a.gd": "var x = 1\n", "res://b.tres": "[res]\n"}
	var b: Dictionary[String, String] = {"res://b.tres": "[res]\r\n", "res://a.gd": "var x = 1\r\n"}
	_check(NetFingerprint.digest(a) == NetFingerprint.digest(b), "fingerprint ignores file order and CRLF line endings")
	var c: Dictionary[String, String] = {"res://a.gd": "var x = 2\n", "res://b.tres": "[res]\n"}
	_check(NetFingerprint.digest(a) != NetFingerprint.digest(c), "a changed number changes the fingerprint")
	var d: Dictionary[String, String] = {"res://c.gd": "var x = 1\n", "res://b.tres": "[res]\n"}
	_check(NetFingerprint.digest(a) != NetFingerprint.digest(d), "a renamed file changes the fingerprint")


## The barrage reaches only as far as its fists, and each hit slides the victim to the
## hold distance instead of pushing them out of it.
func _test_barrage_hold() -> void:
	var t: CombatTuning = load("res://data/combat/combat_tuning.tres") as CombatTuning
	var m: MoveData = load("res://data/combat/barrage.tres") as MoveData
	_check(FighterSim.in_reach(Vector3.ZERO, 0.0, m, Vector3(0, 0, -1.2), t), "barrage reaches 1.2 m ahead")
	_check(not FighterSim.in_reach(Vector3.ZERO, 0.0, m, Vector3(0, 0, -1.6), t), "barrage misses at 1.6 m")
	for start: float in [0.6, 1.0, 1.3]:
		var v: Vector3 = FighterSim.knockback_push(Vector3(0, 0, -start), m, false, t)
		var z: float = -start
		for i: int in 120:  # slide to a stop the way the player does, at 60 ticks a second
			v = v.move_toward(Vector3.ZERO, t.knockback_friction / 60.0)
			z += v.z / 60.0
		_check(absf(absf(z) - m.hold_distance) < 0.06, "barrage hit from %.1f m settles at the hold distance (%.2f)" % [start, absf(z)])
	var blocked: Vector3 = FighterSim.knockback_push(Vector3(0, 0, -0.8), m, true, t)
	_check(blocked.z < 0.0, "a blocked barrage still pushes away")


func _test_net_recorder() -> void:
	_check(NetRecorder.FIGHT_FIELDS.size() == FighterState.PACKED_SIZE, "netlog names every packed fight field")
	var id: String = NetRecorder.new_session_id()
	_check(NetRecorder.valid_session_id(id), "netlog session ids are valid folder names: " + id)
	_check(not NetRecorder.valid_session_id("../../evil"), "netlog rejects a path as session id")
	_check(not NetRecorder.valid_session_id(id + "/x"), "netlog rejects trailing junk in a session id")
	var a := FighterState.new()
	var b := a.copy()
	_check(NetRecorder.fight_diff(a, b) == "-", "netlog fight diff is empty for equal states")
	b.action = FighterState.Action.HITSTUN
	b.hp = 90
	_check(NetRecorder.fight_diff(a, b) == "action:0>6,hp:100>90", "netlog fight diff names changed fields: " + NetRecorder.fight_diff(a, b))
	_check(NetRecorder.fight_diff(null, b) == "?", "netlog fight diff copes with no prediction")


func _test_replay_clip_files() -> void:
	# AviWriter: three real JPEG frames give a valid RIFF/AVI with an index.
	var frames: Array[PackedByteArray] = []
	for i: int in 3:
		var img := Image.create(64, 36, false, Image.FORMAT_RGB8)
		img.fill(Color(i / 3.0, 0.5, 0.2))
		frames.append(img.save_jpg_to_buffer(0.8))
	var root: String = "user://test_clips"
	DirAccess.make_dir_recursive_absolute(root)
	var path: String = root.path_join("t.avi")
	_check(AviWriter.write(path, frames, 64, 36, 30) == OK, "avi: writes")
	var bytes: PackedByteArray = FileAccess.get_file_as_bytes(path)
	_check(bytes.slice(0, 4).get_string_from_ascii() == "RIFF" and bytes.slice(8, 12).get_string_from_ascii() == "AVI ", "avi: RIFF AVI header")
	_check(bytes.decode_u32(4) == bytes.size() - 8, "avi: RIFF size matches file")
	_check(bytes.decode_u32(48) == 3, "avi: frame count in avih")
	var idx: int = bytes.size() - 8 - 3 * 16
	_check(bytes.slice(idx, idx + 4).get_string_from_ascii() == "idx1", "avi: index at the end")
	var movi: int = -1
	for i: int in bytes.size() - 4:
		if bytes[i] == 0x6D and bytes.slice(i, i + 4).get_string_from_ascii() == "movi":
			movi = i
			break
	var first: int = movi + bytes.decode_u32(idx + 8 + 8)
	_check(bytes.slice(first, first + 4).get_string_from_ascii() == "00dc", "avi: index points at the first frame")
	_check(bytes[first + 8] == 0xFF and bytes[first + 9] == 0xD8, "avi: frame holds a JPEG")
	# prune keeps the newest folders only (names sort by date).
	for name: String in ["2026-01-01_00-00-01", "2026-01-01_00-00-02", "2026-01-01_00-00-03"]:
		DirAccess.make_dir_recursive_absolute(root.path_join(name))
		FileAccess.open(root.path_join(name).path_join("x.txt"), FileAccess.WRITE).store_string("x")
	ClipFolders.prune(root, 2)
	var left: PackedStringArray = DirAccess.get_directories_at(root)
	_check(left.size() == 2 and not left.has("2026-01-01_00-00-01"), "clips: prune drops the oldest")
	for name: String in left:
		DirAccess.remove_absolute(root.path_join(name).path_join("x.txt"))
		DirAccess.remove_absolute(root.path_join(name))
	DirAccess.remove_absolute(path)
	DirAccess.remove_absolute(root)


## Every mocap key track (tools/mocap/retarget.py) loads and plays as a kick track would:
## keys sorted on u from 0 to 3, every pose part a real rig part, a credit for the data.
func _test_mocap_tracks() -> void:
	var dir: String = "res://data/animation/mocap"
	var files: PackedStringArray = DirAccess.get_files_at(dir)
	var n: int = 0
	for file: String in files:
		if not file.ends_with(".tres"):
			continue
		n += 1
		var t: KeyTrack = load(dir.path_join(file)) as KeyTrack
		_check(t != null and t.keys.size() >= 4, "mocap %s: loads as a KeyTrack with keys" % file)
		if t == null:
			continue
		var last: float = -1.0
		var ok_parts: bool = true
		var ok_values: bool = true
		for k: Dictionary in t.keys:
			var u: float = float(k.get("u", -1.0))
			_check(u > last and u >= 0.0 and u <= 3.0, "mocap %s: keys rise on u inside 0..3" % file)
			last = u
			for part: String in k.get("pose", {}):
				ok_parts = ok_parts and CharacterModel.PART_NODES.has(part)
				ok_values = ok_values and k["pose"][part] is Vector3
			ok_values = ok_values and k.get("hips", Vector3.ZERO) is Vector3
		_check(ok_parts, "mocap %s: every pose part is a rig part" % file)
		_check(ok_values, "mocap %s: rotations and hips are Vector3" % file)
		_check(is_equal_approx(float(t.keys[0]["u"]), 0.0) and is_equal_approx(float(t.keys[-1]["u"]), 3.0), "mocap %s: track spans the whole move" % file)
		_check(t.license != "" and t.credit != "" and t.source != "", "mocap %s: source, licence and credit noted" % file)
		_check(t.mocap_frames.size() == 4, "mocap %s: records its four mocap cut frames" % file)
	_check(n > 0, "mocap: the library has tracks")
