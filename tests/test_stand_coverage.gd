extends "res://tests/awakening_test_base.gd"
## Coverage test from docs/stand-awakening.md, on the full 60-Stand roster:
## random legal builds per era (seed 123, same stream as evalc.py), win-rate rules,
## canon check, and win counts identical to the Python reference. Prints the table.
## Takes a while. Run from the project folder:
##   godot --headless --script res://tests/test_stand_coverage.gd

const SAMPLES_PER_ERA: int = 30000
const SEED: int = 123


func _initialize() -> void:
	if load_common():
		_run()
	finish("test_stand_coverage")


func _run() -> void:
	var matcher: StandMatcher = full_matcher()
	var n: int = matcher.size()
	var expected: Dictionary = fixture["shares_seed123_n30000"]
	var rng := PyRandom.new(SEED)
	var table: Dictionary[String, PackedInt32Array] = {}
	for era_name: String in ["P3", "P4"]:
		var era: int = 3 if era_name == "P3" else 4
		var wins := PackedInt32Array()
		wins.resize(n)
		for _i: int in SAMPLES_PER_ERA:
			wins[matcher.best_index(TraitSim.legal_random(tree_data, rng), era)] += 1
		table[era_name] = wins
		var cap: float = minf(3.0 / n, 0.35)
		for s: int in n:
			var id: StringName = matcher.stand_ids[s]
			var share: float = float(wins[s]) / SAMPLES_PER_ERA
			if matcher.eras[s] == era:
				check(share >= 0.5 / n, "%s: %s wins at least 0.5/N (%.2f%%)" % [era_name, id, 100.0 * share])
			else:
				check(wins[s] > 0, "%s: cross-era %s can win" % [era_name, id])
			check(share <= cap, "%s: %s wins at most min(3/N, 35%%) (%.2f%%)" % [era_name, id, 100.0 * share])
			check(wins[s] == int(expected[era_name][String(id)]), "%s: %s win count matches Python" % [era_name, id])
	var builds: CanonBuildSet = load("res://tests/canon_builds.tres") as CanonBuildSet
	for s: int in n:
		var p: StandProfile = roster.profiles[s]
		check(builds.builds.has(p.stand_id), "%s has a canon build" % p.stand_id)
		var points: PackedInt32Array = tree_data.to_array(builds.builds.get(p.stand_id, {}))
		check(tree_data.is_legal(points), "%s canon build is legal" % p.stand_id)
		check(matcher.best_index(points, home_era(p)) == s, "%s canon build lands on it in era %d" % [p.stand_id, home_era(p)])
	_print_table(matcher, table)


func _print_table(matcher: StandMatcher, table: Dictionary[String, PackedInt32Array]) -> void:
	print("%-22s %4s %8s %8s" % ["Stand", "Part", "P3 %", "P4 %"])
	for s: int in matcher.size():
		print("%-22s %4d %8.2f %8.2f" % [matcher.stand_ids[s], matcher.eras[s],
			100.0 * table["P3"][s] / SAMPLES_PER_ERA, 100.0 * table["P4"][s] / SAMPLES_PER_ERA])
