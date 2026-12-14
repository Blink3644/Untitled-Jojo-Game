class_name TraitTree
extends Resource
## The personality trait tree: roots, branches between two roots, caps and the
## creation budget. Values live in data/traits/trait_tree.tres.
## Trait points are passed around as Dictionary[StringName, int] (id -> points);
## the sim tools use PackedInt32Array in node order (roots, then branches).

## Bump when nodes change (docs/stand-awakening.md, "Growing the Tree").
@export var tree_version: int = 1
## Root ids, in node order.
@export var roots: Array[StringName] = []
## Branch ids, in node order. Arrays keep their order when Godot saves a resource;
## dictionaries get their keys sorted, so order never comes from a dictionary.
@export var branches: Array[StringName] = []
## Branch id -> its two parent root ids.
@export var branch_roots: Dictionary[StringName, PackedStringArray] = {}
## Node id -> display name.
@export var display_names: Dictionary[StringName, String] = {}
@export var root_cap: int = 5
@export var branch_cap: int = 4
## Points each parent root needs before a branch can hold points.
@export var unlock_threshold: int = 2
## Total points a character holds (creation budget).
@export var budget: int = 10

var _node_ids: Array[StringName] = []
var _node_index: Dictionary[StringName, int] = {}
var _caps: PackedInt32Array = PackedInt32Array()
## For node i >= root count: the indices of its two parent roots at 2*(i - root count).
var _parent_index: PackedInt32Array = PackedInt32Array()


## Root ids then branch ids. This order is the trait vector's order everywhere.
func node_ids() -> Array[StringName]:
	_ensure_index()
	return _node_ids


func node_count() -> int:
	_ensure_index()
	return _node_ids.size()


func index_of(id: StringName) -> int:
	_ensure_index()
	return _node_index.get(id, -1)


func is_branch(id: StringName) -> bool:
	return branch_roots.has(id)


func is_branch_index(i: int) -> bool:
	return i >= roots.size()


func cap_of_index(i: int) -> int:
	_ensure_index()
	return _caps[i]


## Parent root indices of the branch at node index i.
func parents_of_index(i: int) -> Vector2i:
	_ensure_index()
	var base: int = 2 * (i - roots.size())
	return Vector2i(_parent_index[base], _parent_index[base + 1])


func blank_points() -> PackedInt32Array:
	var points := PackedInt32Array()
	points.resize(node_count())
	return points


## Converts id -> points into node order. Unknown ids return an empty array.
func to_array(points: Dictionary) -> PackedInt32Array:
	var out: PackedInt32Array = blank_points()
	for id: Variant in points:
		var i: int = index_of(StringName(str(id)))
		if i < 0:
			return PackedInt32Array()
		out[i] = int(points[id])
	return out


## Node-order points back to id -> points, leaving out zeros.
func to_dictionary(points: PackedInt32Array) -> Dictionary[StringName, int]:
	var out: Dictionary[StringName, int] = {}
	var ids: Array[StringName] = node_ids()
	for i: int in points.size():
		if points[i] != 0:
			out[ids[i]] = points[i]
	return out


## True if the points spend exactly the budget, respect every cap, and every branch
## with points has both parent roots at the threshold (default: unlock_threshold).
func is_legal(points: PackedInt32Array, threshold: int = -1) -> bool:
	if points.size() != node_count():
		return false
	var th: int = unlock_threshold if threshold < 0 else threshold
	var total: int = 0
	for i: int in points.size():
		var x: int = points[i]
		if x < 0 or x > _caps[i]:
			return false
		if x > 0 and is_branch_index(i):
			var parents: Vector2i = parents_of_index(i)
			if points[parents.x] < th or points[parents.y] < th:
				return false
		total += x
	return total == budget


## Same check for id -> points (what the host validates before accepting a Stand).
func is_legal_dictionary(points: Dictionary) -> bool:
	var arr: PackedInt32Array = to_array(points)
	return not arr.is_empty() and is_legal(arr)


func _ensure_index() -> void:
	if not _node_ids.is_empty():
		return
	_node_ids.assign(roots)
	_node_ids.append_array(branches)
	for i: int in _node_ids.size():
		_node_index[_node_ids[i]] = i
	_caps.resize(_node_ids.size())
	for i: int in _node_ids.size():
		_caps[i] = branch_cap if is_branch_index(i) else root_cap
	_parent_index.resize(2 * branches.size())
	for b: int in branches.size():
		var parents: PackedStringArray = branch_roots[branches[b]]
		_parent_index[2 * b] = _node_index[StringName(parents[0])]
		_parent_index[2 * b + 1] = _node_index[StringName(parents[1])]
