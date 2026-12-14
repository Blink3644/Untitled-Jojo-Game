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
	_test_character_pack_paths()
	_test_crash_reporter()
	_test_updater_helpers()
	print("%d checks, %d failed" % [_checks, _failures])
	quit(1 if _failures > 0 else 0)


func _check(condition: bool, label: String) -> void:
	_checks += 1
	if not condition:
		_failures += 1
		printerr("FAIL: " + label)


func _test_input_roundtrip() -> void:
	var f := Codec.InputFrame.new()
	f.seq = 42
	f.move = Vector2(0.5, -1.0).limit_length(1.0)
	f.yaw = 1.25
	f.jump = true
	f.sprint = false
	var back: Codec.InputFrame = Codec.unpack_input(Codec.pack_input(f))
	_check(back != null, "roundtrip returns a frame")
	_check(back.seq == 42 and back.jump and not back.sprint, "roundtrip keeps seq and flags")
	_check(back.move.is_equal_approx(f.move) and is_equal_approx(back.yaw, 1.25), "roundtrip keeps move and yaw")


func _test_input_rejects_bad_data() -> void:
	_check(Codec.unpack_input("hello") == null, "rejects non-array")
	_check(Codec.unpack_input([1, 2, 3]) == null, "rejects wrong size")
	_check(Codec.unpack_input([1, Vector2.ZERO, NAN, 0]) == null, "rejects NaN yaw")
	var fast: Codec.InputFrame = Codec.unpack_input([1, Vector2(10, 0), 0.0, 0])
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


func _test_local_addresses() -> void:
	var addrs := PackedStringArray(["127.0.0.1", "fe80::1", "192.168.1.20", "100.101.5.9"])
	_check(LocalAddresses.tailscale_ip(addrs) == "100.101.5.9", "finds the Tailscale IP")
	_check(LocalAddresses.lan_ip(addrs) == "192.168.1.20", "finds the LAN IP")
	_check(LocalAddresses.tailscale_ip(PackedStringArray(["100.63.0.1", "100.128.0.1"])) == "", "100.x outside 100.64/10 isn't Tailscale")
	_check(LocalAddresses.lan_ip(PackedStringArray(["172.32.0.1", "8.8.8.8", "1.2.3"])) == "", "ignores public and malformed addresses")
	_check(LocalAddresses.lan_ip(PackedStringArray(["172.20.1.1"])) == "172.20.1.1", "172.16/12 counts as LAN")
	_check(LocalAddresses.share_ip(addrs) == "100.101.5.9", "share_ip prefers Tailscale")
	_check(LocalAddresses.share_ip(PackedStringArray(["10.0.0.4"])) == "10.0.0.4", "share_ip falls back to LAN")


func _test_menu_settings_roundtrip() -> void:
	var path: String = "user://test_menu.cfg"
	var s := MenuSettings.new()
	s.player_name = "Tester"
	s.last_address = "100.64.0.7"
	_check(s.save_to(path) == OK, "menu settings save")
	var back: MenuSettings = MenuSettings.load_from(path)
	_check(back.player_name == "Tester" and back.last_address == "100.64.0.7", "menu settings roundtrip")
	var missing: MenuSettings = MenuSettings.load_from("user://does_not_exist.cfg")
	_check(missing.player_name.is_empty() and missing.last_address.is_empty(), "missing settings give defaults")
	DirAccess.remove_absolute(ProjectSettings.globalize_path(path))


func _test_character_pack_paths() -> void:
	_check(CharacterPack.is_safe_relative("characters/duelist_a.vox"), "pack accepts a plain relative path")
	_check(not CharacterPack.is_safe_relative("../secrets.txt"), "pack rejects ..")
	_check(not CharacterPack.is_safe_relative("characters\\..\\..\\x"), "pack rejects backslash ..")
	_check(not CharacterPack.is_safe_relative("/etc/passwd"), "pack rejects absolute paths")
	_check(not CharacterPack.is_safe_relative("C:/x.vox"), "pack rejects drive paths")
	_check(CharacterPack.root().is_empty() or DirAccess.dir_exists_absolute(CharacterPack.root()), "pack root is empty or exists")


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
	for n: String in DirAccess.get_files_at(dir):
		DirAccess.remove_absolute(ProjectSettings.globalize_path(dir.path_join(n)))
	DirAccess.remove_absolute(ProjectSettings.globalize_path(dir))


func _test_updater_helpers() -> void:
	var U: GDScript = load("res://autoload/updater.gd")
	var releases: Array = [
		{"tag_name": "v1", "draft": false},
		{"tag_name": "playtest-draft", "draft": true},
		{"tag_name": "playtest-abc1234", "draft": false, "assets": [{"name": "notes.txt"}, {"name": "StandGame-abc1234.zip", "url": "u"}]},
		{"tag_name": "playtest-old", "draft": false},
	]
	var latest: Dictionary = U.pick_latest_playtest(releases)
	_check(latest.get("tag_name") == "playtest-abc1234", "picks the newest non-draft playtest release")
	_check(U.pick_zip_asset(latest).get("name") == "StandGame-abc1234.zip", "picks the StandGame zip asset")
	_check(U.pick_latest_playtest("junk").is_empty(), "ignores a bad API answer")
	_check(U.strip_top_folder("StandGame/character_pack/a.vox") == "character_pack/a.vox", "strips the zip's top folder")
	_check(U.strip_top_folder("StandGame/") == "", "top folder itself maps to nothing")
