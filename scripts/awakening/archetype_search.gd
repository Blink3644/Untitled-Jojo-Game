class_name ArchetypeSearch
extends RefCounted
## Hill-climbs a legal build that wins a given Stand by the widest margin
## (port of docs/reference/trait_sim/reach.py). Used to find canon builds.


## Returns {"margin": float, "points": PackedInt32Array}. A margin above 0 means
## the build clearly wins the Stand in that era.
static func best_build(matcher: StandMatcher, stand: int, era: int, rng: PyRandom,
		steps: int = 1500, threshold: int = 2, restarts: int = 4) -> Dictionary:
	var tree: TraitTree = matcher.tree
	var n: int = tree.node_count()
	var roots: Array[int] = _roots_by_weight(matcher, stand)
	var best_margin: float = 0.0
	var best_points := PackedInt32Array()
	for _restart: int in restarts:
		var points: PackedInt32Array = tree.blank_points()
		var spent: int = 0
		var i: int = 0
		while spent < tree.budget:
			var r: int = roots[i % roots.size()]
			if points[r] < tree.root_cap:
				points[r] += 1
				spent += 1
			i += 1
			if i > 100:
				break
		var m: float = margin(matcher, points, stand, era)
		for _step: int in steps:
			var a: int = rng.choice_index(n)
			var b: int = rng.choice_index(n)
			if points[a] == 0:
				continue
			var trial: PackedInt32Array = points.duplicate()
			trial[a] -= 1
			trial[b] += 1
			if not tree.is_legal(trial, threshold):
				continue
			var mt: float = margin(matcher, trial, stand, era)
			if mt >= m:
				points = trial
				m = mt
		if best_points.is_empty() or m > best_margin:
			best_margin = m
			best_points = points
	return {"margin": best_margin, "points": best_points}


## Stand's score minus the best other Stand's score.
static func margin(matcher: StandMatcher, points: PackedInt32Array, stand: int, era: int) -> float:
	var values: PackedFloat64Array = matcher.scores_for(points, era)
	var other: float = -INF
	for s: int in values.size():
		if s != stand and values[s] > other:
			other = values[s]
	return values[stand] - other


## Root nodes of the expanded profile, highest weight first, stable on ties.
static func _roots_by_weight(matcher: StandMatcher, stand: int) -> Array[int]:
	var nodes: PackedInt32Array = matcher.expanded_nodes(stand)
	var weights: PackedFloat64Array = matcher.expanded_weights(stand)
	var order: Array[int] = []
	for j: int in nodes.size():
		order.append(j)
	order.sort_custom(func(x: int, y: int) -> bool:
		return weights[x] > weights[y] or (weights[x] == weights[y] and x < y))
	var out: Array[int] = []
	for j: int in order:
		if not matcher.tree.is_branch_index(nodes[j]):
			out.append(nodes[j])
	return out
