extends SceneTree
## Searches, for each Stand, the legal build that wins it by the widest margin in its
## home era (Part 5+ Stands: Part 4), like reach.py. Use it to propose a canon build
## for a new Stand; check that the build fits the canon user before storing it.
##
##   godot --headless --script res://tools/find_archetype_builds.gd -- [--stands=id,id,...]
##       [--steps=1500] [--seed=3] [--threshold=2] [--write]
##
## With --write, builds with a positive margin are saved into tests/canon_builds.tres.


func _initialize() -> void:
	var args: Dictionary[String, String] = _parse_args(OS.get_cmdline_user_args())
	var tree_data: TraitTree = load("res://data/traits/trait_tree.tres")
	var tuning: AwakeningTuning = load("res://data/traits/awakening_tuning.tres")
	var roster: StandRoster = load("res://data/stands/stand_roster.tres")
	var builds: CanonBuildSet = load("res://tests/canon_builds.tres")
	var matcher := StandMatcher.new(tree_data, tuning, roster.profiles)
	var only: PackedStringArray = args.get("stands", "").split(",", false)
	var rng := PyRandom.new(int(args.get("seed", "3")))
	var fails: Array[StringName] = []
	for s: int in matcher.size():
		var p: StandProfile = roster.profiles[s]
		if not only.is_empty() and not only.has(String(p.stand_id)):
			continue
		var era: int = p.era if p.era in [3, 4] else 4
		var found: Dictionary = ArchetypeSearch.best_build(matcher, s, era, rng,
			int(args.get("steps", "1500")), int(args.get("threshold", "2")))
		var points: Dictionary[StringName, int] = tree_data.to_dictionary(found["points"])
		print("%-22s margin %.4f %s" % [p.stand_id, found["margin"], points])
		if found["margin"] <= 0.0:
			fails.append(p.stand_id)
		elif args.has("write"):
			builds.builds[p.stand_id] = points
	print("unreachable with a clear win: %d %s" % [fails.size(), fails])
	if args.has("write"):
		var err: Error = ResourceSaver.save(builds, builds.resource_path)
		if err != OK:
			printerr("could not save canon builds: " + error_string(err))
			quit(1)
			return
	quit(0)


static func _parse_args(raw: PackedStringArray) -> Dictionary[String, String]:
	var out: Dictionary[String, String] = {}
	for arg: String in raw:
		if arg.begins_with("--"):
			var parts: PackedStringArray = arg.substr(2).split("=", true, 1)
			out[parts[0]] = parts[1] if parts.size() > 1 else ""
	return out
