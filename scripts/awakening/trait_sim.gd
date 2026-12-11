class_name TraitSim
extends RefCounted
## Build generators from the Python reference sim (allsim.py), for the coverage
## test and the tuning tools. Points are node-order PackedInt32Array (TraitTree).


## A uniformly built random legal allocation: each point goes to a random node that
## can still take it (allsim.legal_random).
static func legal_random(tree: TraitTree, rng: PyRandom) -> PackedInt32Array:
	var points: PackedInt32Array = tree.blank_points()
	var n: int = tree.node_count()
	var options := PackedInt32Array()
	for _step: int in tree.budget:
		options.clear()
		for i: int in n:
			if points[i] >= tree.cap_of_index(i):
				continue
			if tree.is_branch_index(i):
				var parents: Vector2i = tree.parents_of_index(i)
				if points[parents.x] < tree.unlock_threshold or points[parents.y] < tree.unlock_threshold:
					continue
			options.append(i)
		points[options[rng.choice_index(options.size())]] += 1
	return points


## A greedy build that follows a profile's raw weights (allsim.canon): first unlock
## every weighted branch, then spend the rest on the node with the highest
## weight / (1 + points), ties going to the later display name as in Python.
static func canon(tree: TraitTree, weights: Dictionary[StringName, int]) -> PackedInt32Array:
	var points: PackedInt32Array = tree.blank_points()
	var left: int = tree.budget
	for id: StringName in weights:
		var i: int = tree.index_of(id)
		if tree.is_branch_index(i):
			var parents: Vector2i = tree.parents_of_index(i)
			for r: int in [parents.x, parents.y]:
				while points[r] < tree.unlock_threshold:
					points[r] += 1
					left -= 1
	while left > 0:
		var best_id: StringName = &""
		var best_value: float = -INF
		var best_name: String = ""
		for id: StringName in weights:
			var i: int = tree.index_of(id)
			if points[i] >= tree.cap_of_index(i):
				continue
			if tree.is_branch_index(i):
				var parents: Vector2i = tree.parents_of_index(i)
				if points[parents.x] < tree.unlock_threshold or points[parents.y] < tree.unlock_threshold:
					continue
			var value: float = float(weights[id]) / float(1 + points[i])
			var display: String = tree.display_names[id]
			if value > best_value or (value == best_value and display > best_name):
				best_id = id
				best_value = value
				best_name = display
		if best_id == &"":
			break
		points[tree.index_of(best_id)] += 1
		left -= 1
	return points
