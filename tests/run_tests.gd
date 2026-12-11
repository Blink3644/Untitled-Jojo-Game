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
