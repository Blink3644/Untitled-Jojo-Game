class_name StandMatcher
extends RefCounted
## Picks a Stand from trait points (docs/stand-awakening.md, "Matching").
## Score = cosine(player vector, expanded profile) * calibration * era bonus; the
## highest score wins, the earliest Stand in roster order on an exact tie.
## Pure logic: no scenes, nodes or networking. Port of the Python reference
## (allsim3.cos and evalc.match in docs/reference/trait_sim/), including Python's
## compensated float sum, so scores match it bit for bit. Sums run in node order,
## not the dictionary's order, because Godot sorts keys when it re-saves a profile.
##
## Not yet built (open in the spec, not in the reference sim): hidden factor
## bonuses and the "top two within 2%" fallback.

var tree: TraitTree
var tuning: AwakeningTuning
var stand_ids: Array[StringName] = []
var eras: PackedInt32Array = PackedInt32Array()
## Per-Stand calibration factor; the calibration tool rewrites these while it runs.
var calibration: PackedFloat64Array = PackedFloat64Array()

## Expanded profile per Stand: nonzero node indices and weights, in node order.
var _profile_nodes: Array[PackedInt32Array] = []
var _profile_weights: Array[PackedFloat64Array] = []
var _profile_norms: PackedFloat64Array = PackedFloat64Array()


func _init(p_tree: TraitTree, p_tuning: AwakeningTuning, profiles: Array[StandProfile]) -> void:
	tree = p_tree
	tuning = p_tuning
	for profile: StandProfile in profiles:
		_add_profile(profile)


func size() -> int:
	return stand_ids.size()


## Expanded weights of Stand i as node id -> weight, in node order.
func expanded_profile(i: int) -> Dictionary[StringName, float]:
	var out: Dictionary[StringName, float] = {}
	var ids: Array[StringName] = tree.node_ids()
	for j: int in _profile_nodes[i].size():
		out[ids[_profile_nodes[i][j]]] = _profile_weights[i][j]
	return out


func expanded_nodes(i: int) -> PackedInt32Array:
	return _profile_nodes[i]


func expanded_weights(i: int) -> PackedFloat64Array:
	return _profile_weights[i]


## The Stand id for id -> points. Callers validate the points first (TraitTree.is_legal).
func match_points(points: Dictionary, era: int) -> StringName:
	var arr: PackedInt32Array = tree.to_array(points)
	assert(not arr.is_empty(), "unknown trait id in points")
	return stand_ids[best_index(arr, era)]


## Every Stand's score for id -> points.
func scores(points: Dictionary, era: int) -> Dictionary[StringName, float]:
	var values: PackedFloat64Array = scores_for(tree.to_array(points), era)
	var out: Dictionary[StringName, float] = {}
	for i: int in values.size():
		out[stand_ids[i]] = values[i]
	return out


## Index of the winning Stand for node-order points.
func best_index(points: PackedInt32Array, era: int) -> int:
	var values: PackedFloat64Array = scores_for(points, era)
	var best: int = 0
	for i: int in range(1, values.size()):
		if values[i] > values[best]:
			best = i
	return best


## Every Stand's score for node-order points, in roster order.
func scores_for(points: PackedInt32Array, era: int) -> PackedFloat64Array:
	var vec := PackedFloat64Array()
	vec.resize(points.size())
	var norm := NeumaierSum.new()
	for i: int in points.size():
		if points[i] != 0:
			var x: float = float(points[i]) / float(tree.cap_of_index(i))
			vec[i] = x
			norm.add(x * x)
	var player_norm: float = sqrt(norm.total())
	if player_norm == 0.0:
		player_norm = 1.0
	var out := PackedFloat64Array()
	out.resize(stand_ids.size())
	for s: int in stand_ids.size():
		var nodes: PackedInt32Array = _profile_nodes[s]
		var weights: PackedFloat64Array = _profile_weights[s]
		var dot := NeumaierSum.new()
		for j: int in nodes.size():
			var x: float = vec[nodes[j]]
			if x != 0.0:
				dot.add(x * weights[j])
		var score: float = dot.total() / (player_norm * _profile_norms[s])
		score *= calibration[s]
		if eras[s] == era:
			score *= tuning.era_bonus
		out[s] = score
	return out


func _add_profile(profile: StandProfile) -> void:
	# Dense expanded weights in node order. Node order (not the dictionary's order)
	# keeps scores identical after Godot re-saves a profile, since saving sorts keys.
	var dense := PackedFloat64Array()
	dense.resize(tree.node_count())
	for id: StringName in profile.weights:
		var i: int = tree.index_of(id)
		assert(i >= 0, "unknown trait %s in %s" % [id, profile.stand_id])
		dense[i] += float(profile.weights[id])
	for i: int in range(tree.roots.size(), tree.node_count()):
		var w: float = float(profile.weights.get(tree.node_ids()[i], 0))
		if w != 0.0:
			var parents: Vector2i = tree.parents_of_index(i)
			dense[parents.x] += tuning.implied_root_share * w
			dense[parents.y] += tuning.implied_root_share * w
	var nodes := PackedInt32Array()
	var weights := PackedFloat64Array()
	for i: int in dense.size():
		if dense[i] != 0.0:
			nodes.append(i)
			weights.append(dense[i])
	var norm := NeumaierSum.new()
	for w: float in weights:
		norm.add(w * w)
	stand_ids.append(profile.stand_id)
	eras.append(profile.era)
	calibration.append(profile.calibration)
	_profile_nodes.append(nodes)
	_profile_weights.append(weights)
	_profile_norms.append(sqrt(norm.total()))


## Python 3.12+ sum() over floats (Neumaier compensated summation). Using the same
## sum keeps scores bit-identical to the reference (the parity tests check this).
class NeumaierSum:
	var _sum: float = 0.0
	var _c: float = 0.0

	func add(x: float) -> void:
		var t: float = _sum + x
		if absf(_sum) >= absf(x):
			_c += (_sum - t) + x
		else:
			_c += (x - t) + _sum
		_sum = t

	func total() -> float:
		if _c != 0.0 and is_finite(_c):
			return _sum + _c
		return _sum
