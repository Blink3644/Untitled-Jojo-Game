extends SceneTree
## Re-tunes Stand calibration factors so every Stand in the pool wins a fair share
## (docs/stand-awakening.md). Re-run whenever the pool changes, then run
## tests/test_stand_coverage.gd. Full roster defaults match calib.py (~minutes).
##
##   godot --headless --script res://tools/calibrate_stands.gd -- [--pool=id,id,...]
##       [--samples=30000] [--iterations=18] [--seed=7] [--write]
##
## Without --write it only prints the factors. With --write it saves each factor,
## rounded to 3 decimals, into data/stands/<id>/profile.tres.


func _initialize() -> void:
	var args: Dictionary[String, String] = _parse_args(OS.get_cmdline_user_args())
	var tree_data: TraitTree = load("res://data/traits/trait_tree.tres")
	var tuning: AwakeningTuning = load("res://data/traits/awakening_tuning.tres")
	var roster: StandRoster = load("res://data/stands/stand_roster.tres")
	var profiles: Array[StandProfile] = roster.profiles
	if args.has("pool"):
		var ids: Array[StringName] = []
		for id: String in args["pool"].split(",", false):
			ids.append(StringName(id.strip_edges()))
		profiles = roster.profiles_for(ids)
		if profiles.size() != ids.size():
			printerr("unknown Stand id in --pool")
			quit(1)
			return
	var matcher := StandMatcher.new(tree_data, tuning, profiles)
	var factors: PackedFloat64Array = StandCalibrator.calibrate(matcher,
		int(args.get("samples", "30000")), int(args.get("iterations", "18")), int(args.get("seed", "7")))
	for s: int in matcher.size():
		var rounded: float = ("%.3f" % factors[s]).to_float()
		print("%-22s %.3f" % [matcher.stand_ids[s], rounded])
		if args.has("write"):
			profiles[s].calibration = rounded
			var err: Error = ResourceSaver.save(profiles[s], profiles[s].resource_path)
			if err != OK:
				printerr("could not save %s: %s" % [profiles[s].resource_path, error_string(err)])
				quit(1)
				return
	print("factor range %.3f-%.3f" % [Array(factors).min(), Array(factors).max()])
	quit(0)


static func _parse_args(raw: PackedStringArray) -> Dictionary[String, String]:
	var out: Dictionary[String, String] = {}
	for arg: String in raw:
		if arg.begins_with("--"):
			var parts: PackedStringArray = arg.substr(2).split("=", true, 1)
			out[parts[0]] = parts[1] if parts.size() > 1 else ""
	return out
