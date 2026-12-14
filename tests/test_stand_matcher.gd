extends "res://tests/awakening_test_base.gd"
## Fast parity tests: the GDScript port gives the Python reference sim's exact output.
## Run from the project folder:
##   godot --headless --import            (once, so class names are registered)
##   godot --headless --script res://tests/test_stand_matcher.gd


func _initialize() -> void:
	if load_common():
		_test_tree()
		_test_legality()
		_test_expanded_profiles()
		_test_py_random_builds()
		_test_canon_generator()
		_test_archetype_scores()
		_test_dictionary_api()
		_test_small_distribution()
		_test_calibrator()
		_test_archetype_search()
	finish("test_stand_matcher")


func _test_tree() -> void:
	check(tree_data.roots.size() == 10, "10 roots")
	check(tree_data.branches.size() == 21 and tree_data.branch_roots.size() == 21, "21 branches")
	check(tree_data.node_count() == 31, "31 nodes")
	check(roster.profiles.size() == 60, "60 Stand profiles")
	var counts: Dictionary[StringName, int] = {}
	for b: StringName in tree_data.branches:
		for r: String in tree_data.branch_roots[b]:
			check(tree_data.roots.has(StringName(r)), "branch %s parent %s is a root" % [b, r])
			counts[StringName(r)] = counts.get(StringName(r), 0) + 1
	for r: StringName in tree_data.roots:
		check(counts.get(r, 0) in [4, 5], "root %s connects to 4 or 5 branches" % r)
	for p: StandProfile in roster.profiles:
		var has_branch: bool = false
		for id: StringName in p.weights:
			check(tree_data.index_of(id) >= 0, "%s weight %s is a trait" % [p.stand_id, id])
			check(p.weights[id] >= 1 and p.weights[id] <= 3, "%s weight %s is 1 to 3" % [p.stand_id, id])
			if tree_data.is_branch(id) and p.weights[id] >= 2:
				has_branch = true
		check(has_branch, "%s has a branch at weight 2+" % p.stand_id)
		check(p.calibration >= 0.8 and p.calibration <= 1.2, "%s calibration in range" % p.stand_id)


func _test_legality() -> void:
	var ok: Dictionary = {&"resolve": 3, &"composure": 3, &"stoicism": 4}
	check(tree_data.is_legal_dictionary(ok), "Jotaro archetype is legal")
	check(not tree_data.is_legal_dictionary({&"resolve": 3, &"composure": 3, &"stoicism": 3}), "9 points is not legal")
	check(not tree_data.is_legal_dictionary({&"resolve": 6, &"composure": 4}), "root over cap is not legal")
	check(not tree_data.is_legal_dictionary({&"resolve": 5, &"composure": 1, &"stoicism": 4}), "locked branch is not legal")
	check(not tree_data.is_legal_dictionary({&"resolve": 2, &"composure": 2, &"stoicism": 5, &"fear": 1}), "branch over cap is not legal")
	check(not tree_data.is_legal_dictionary({&"made_up": 10}), "unknown trait is not legal")
	check(not tree_data.is_legal_dictionary({&"resolve": -1, &"composure": 5, &"pride": 5, &"fear": 1}), "negative points are not legal")


func _test_expanded_profiles() -> void:
	var matcher: StandMatcher = full_matcher()
	var expected: Dictionary = fixture["expanded"]
	for s: int in matcher.size():
		var id: StringName = matcher.stand_ids[s]
		var want: Array = expected[String(id)]
		var got: Dictionary[StringName, float] = matcher.expanded_profile(s)
		var same: bool = got.size() == want.size()
		for pair: Array in want:
			same = same and got.get(StringName(pair[0]), 0.0) == float(pair[1])
		check(same, "expanded profile of %s matches" % id)


func _test_py_random_builds() -> void:
	var rng := PyRandom.new(1)
	var expected: Array = fixture["legal_random_seed1"]
	var all_same: bool = true
	for i: int in expected.size():
		var got: PackedInt32Array = TraitSim.legal_random(tree_data, rng)
		if got != fixture_points(expected[i]):
			all_same = false
			printerr("legal_random build %d differs" % i)
			break
		if not tree_data.is_legal(got):
			all_same = false
			printerr("legal_random build %d is not legal" % i)
			break
	check(all_same, "first %d random builds (seed 1) match Python" % expected.size())


func _test_canon_generator() -> void:
	var matcher: StandMatcher = full_matcher()
	var expected: Dictionary = fixture["canon"]
	for p: StandProfile in roster.profiles:
		var want: Dictionary = expected[String(p.stand_id)]
		var build: PackedInt32Array = TraitSim.canon(tree_data, p.weights)
		check(build == fixture_points(want["build"]), "canon build of %s matches" % p.stand_id)
		check(String(matcher.stand_ids[matcher.best_index(build, 3)]) == want["match_p3"], "canon %s P3 winner matches" % p.stand_id)
		check(String(matcher.stand_ids[matcher.best_index(build, 4)]) == want["match_p4"], "canon %s P4 winner matches" % p.stand_id)
		var values: PackedFloat64Array = matcher.scores_for(build, 3)
		var want_scores: Array = want["scores_p3"]
		var same: bool = true
		for s: int in values.size():
			same = same and bits(values[s]) == want_scores[s]
		check(same, "canon %s P3 scores are bit-identical" % p.stand_id)


func _test_archetype_scores() -> void:
	var matcher: StandMatcher = full_matcher()
	var builds: CanonBuildSet = load("res://tests/canon_builds.tres") as CanonBuildSet
	check(builds != null and builds.builds.size() == 60, "canon_builds.tres has 60 builds")
	var expected: Dictionary = fixture["archetype"]
	for s: int in matcher.size():
		var id: StringName = matcher.stand_ids[s]
		var want: Dictionary = expected[String(id)]
		var points: PackedInt32Array = tree_data.to_array(builds.builds[id])
		var values: PackedFloat64Array = matcher.scores_for(points, int(want["era"]))
		var same: bool = true
		for i: int in values.size():
			same = same and bits(values[i]) == want["scores"][i]
		check(same, "archetype %s scores are bit-identical" % id)
		check(String(matcher.stand_ids[matcher.best_index(points, int(want["era"]))]) == want["winner"], "archetype %s winner matches" % id)


func _test_dictionary_api() -> void:
	var matcher: StandMatcher = full_matcher()
	check(matcher.match_points({&"resolve": 3, &"composure": 3, &"stoicism": 4}, 3) == &"star_platinum", "Jotaro build awakens Star Platinum")
	var scores: Dictionary[StringName, float] = matcher.scores({&"resolve": 3, &"composure": 3, &"stoicism": 4}, 3)
	check(scores.size() == 60 and scores[&"star_platinum"] > scores[&"crazy_diamond"], "scores() covers the pool")
	var pool: Array[StringName] = [&"star_platinum", &"magicians_red", &"hierophant_green", &"silver_chariot"]
	var small := StandMatcher.new(tree_data, tuning, roster.profiles_for(pool))
	check(small.size() == 4 and small.stand_ids == pool, "a pool keeps roster order")
	check(small.match_points({&"passion": 5, &"compassion": 2, &"resolve": 2, &"righteousness": 1}, 3) == &"magicians_red", "Avdol build awakens Magician's Red in the first pool")


func _test_small_distribution() -> void:
	var matcher: StandMatcher = full_matcher()
	var expected: Dictionary = fixture["shares_seed123_n2000"]
	var rng := PyRandom.new(123)
	for era_name: String in ["P3", "P4"]:
		var era: int = 3 if era_name == "P3" else 4
		var wins := PackedInt32Array()
		wins.resize(matcher.size())
		for _i: int in 2000:
			wins[matcher.best_index(TraitSim.legal_random(tree_data, rng), era)] += 1
		var same: bool = true
		for s: int in matcher.size():
			same = same and wins[s] == int(expected[era_name][String(matcher.stand_ids[s])])
		check(same, "%s win counts over 2000 builds match Python" % era_name)


func _test_calibrator() -> void:
	var matcher: StandMatcher = full_matcher()
	var factors: PackedFloat64Array = StandCalibrator.calibrate(matcher, 1500, 3, 7)
	var expected: Dictionary = fixture["calib_seed7_n1500_it3"]
	var exact: int = 0
	var close: bool = true
	for s: int in matcher.size():
		var want: Array = expected[String(matcher.stand_ids[s])]
		if bits(factors[s]) == want[1]:
			exact += 1
		close = close and absf(factors[s] - float(want[0])) < 1e-9
	check(close, "calibration factors match Python (%d of %d bit-identical)" % [exact, matcher.size()])
	if exact < matcher.size():
		print("note: %d calibration factors differ in the last bits (platform pow())" % (matcher.size() - exact))


func _test_archetype_search() -> void:
	var matcher: StandMatcher = full_matcher()
	var expected: Dictionary = fixture["reach_seed3_steps200"]
	var rng := PyRandom.new(3)
	for s: int in 3:
		var p: StandProfile = roster.profiles[s]
		var got: Dictionary = ArchetypeSearch.best_build(matcher, s, home_era(p), rng, 200)
		var want: Dictionary = expected[String(p.stand_id)]
		check(bits(got["margin"]) == want["margin"], "archetype search margin for %s matches" % p.stand_id)
		check(got["points"] == fixture_points(want["build"]), "archetype search build for %s matches" % p.stand_id)
