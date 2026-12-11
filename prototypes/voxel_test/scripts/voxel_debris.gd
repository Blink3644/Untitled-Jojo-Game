class_name VoxelDebris
extends Node3D
## Turns pieces the world cut loose into short-lived rigid bodies.
## Cosmetic in this prototype: each peer simulates its own debris, so pieces can land in
## different places on host and client. Gameplay-relevant debris would need host sync.

const LIFETIME: float = 6.0
const MAX_PIECES: int = 48

var world: VoxelWorld
var last_spawn_ms: float = 0.0
var spawned: int = 0
var _pieces: Array[Dictionary] = []  # {body, t}


func setup(p_world: VoxelWorld) -> void:
	world = p_world
	world.islands_detached.connect(_on_island)


func _on_island(isl: Dictionary) -> void:
	var t0: int = Time.get_ticks_usec()
	var lo: Vector3i = isl.lo
	var hi: Vector3i = isl.hi
	var dims: Vector3i = hi - lo + Vector3i.ONE
	var grid := PackedByteArray()
	grid.resize(dims.x * dims.y * dims.z)
	var sx: int = world.size.x
	var sxy: int = world.size.x * world.size.y
	var idx: PackedInt32Array = isl.idx
	var ids: PackedByteArray = isl.ids
	for k: int in idx.size():
		var j: int = idx[k]
		var v := Vector3i(j % sx, (j / sx) % world.size.y, j / sxy) - lo
		grid[v.x + v.y * dims.x + v.z * dims.x * dims.y] = ids[k]
	var vs: float = world.settings.voxel_size
	var half: Vector3 = Vector3(dims) * vs * 0.5
	var arrays: Array = GreedyMesher.mesh_padded(GreedyMesher.pad_grid(grid, dims), dims, world.palette, vs, -half)
	var body := RigidBody3D.new()
	body.collision_layer = 8
	body.collision_mask = 1 | 8
	body.mass = maxf(idx.size() * 0.002, 0.2)
	var shape := CollisionShape3D.new()
	var box := BoxShape3D.new()
	box.size = Vector3(dims) * vs
	shape.shape = box
	body.add_child(shape)
	var mi := MeshInstance3D.new()
	mi.mesh = GreedyMesher.arrays_to_mesh(arrays, world.material)
	body.add_child(mi)
	add_child(body)
	body.global_position = world.position + Vector3(lo) * vs + half
	_pieces.push_back({"body": body, "t": 0.0})
	if _pieces.size() > MAX_PIECES:
		(_pieces.pop_front().body as Node).queue_free()
	spawned += 1
	last_spawn_ms = (Time.get_ticks_usec() - t0) / 1000.0


func _process(delta: float) -> void:
	var i: int = 0
	while i < _pieces.size():
		_pieces[i].t += delta
		if _pieces[i].t > LIFETIME:
			(_pieces[i].body as Node).queue_free()
			_pieces.remove_at(i)
		else:
			i += 1


func live_count() -> int:
	return _pieces.size()
