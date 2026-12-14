extends SceneTree
## Shared helpers for the Stand Awakening tests (parity with the Python reference).

const FIXTURE_PATH: String = "res://tests/fixtures/trait_sim_reference.json"

var tree_data: TraitTree
var tuning: AwakeningTuning
var roster: StandRoster
var fixture: Dictionary
var _failures: int = 0
var _checks: int = 0


func load_common() -> bool:
	tree_data = load("res://data/traits/trait_tree.tres") as TraitTree
	tuning = load("res://data/traits/awakening_tuning.tres") as AwakeningTuning
	roster = load("res://data/stands/stand_roster.tres") as StandRoster
	var text: String = FileAccess.get_file_as_string(FIXTURE_PATH)
	var parsed: Variant = JSON.parse_string(text)
	check(tree_data != null and tuning != null and roster != null, "data resources load")
	check(parsed is Dictionary, "reference fixture loads")
	if parsed is Dictionary:
		fixture = parsed
	return tree_data != null and tuning != null and roster != null and parsed is Dictionary


func full_matcher() -> StandMatcher:
	return StandMatcher.new(tree_data, tuning, roster.profiles)


func check(condition: bool, label: String) -> bool:
	_checks += 1
	if not condition:
		_failures += 1
		printerr("FAIL: " + label)
	return condition


func finish(name: String) -> void:
	print("%s: %d checks, %d failed" % [name, _checks, _failures])
	quit(1 if _failures > 0 else 0)


## Hex of a float's 64-bit pattern, as the fixture stores it.
static func bits(x: float) -> String:
	var bytes := PackedByteArray()
	bytes.resize(8)
	bytes.encode_double(0, x)
	return "%08x%08x" % [bytes.decode_u32(4), bytes.decode_u32(0)]


## Fixture build (trait id -> points, floats from JSON) to node-order points.
func fixture_points(build: Dictionary) -> PackedInt32Array:
	return tree_data.to_array(build)


## Home era used by the canon check: the Stand's era, or Part 4 for later parts.
static func home_era(profile: StandProfile) -> int:
	return profile.era if profile.era in [3, 4] else 4
