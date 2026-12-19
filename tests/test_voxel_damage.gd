extends SceneTree
## Hit damage: crush, organic cracks, chunks of the wall's own stone breaking out, cracks
## weakening the strain, and the debris garnish. Builds small walls and columns in code:
##   godot --headless --script res://tests/test_voxel_damage.gd

var failures: int = 0
var _seed: int = 1


func check(cond: bool, what: String) -> void:
	if cond:
		print("PASS ", what)
	else:
		failures += 1
		print("FAIL ", what)


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	_test_chips_capped()
	print("voxel damage: %d failure(s)" % failures)
	quit(1 if failures > 0 else 0)


func _make(g: VoxelGrid, mats: Dictionary = {}, tuning: VoxelDestructionTuning = null) -> VoxelStructure:
	var s := VoxelStructure.new()
	s.threaded = false
	root.add_child(s)
	s.build(g, mats, tuning if tuning else VoxelDestructionTuning.new())
	return s


## A 1 m stone wall on an anchored floor.
func _thick_wall() -> VoxelGrid:
	var g := VoxelGrid.new(Vector3i(64, 64, 32), 0.05, Vector3.ZERO)
	g.fill_box(AABB(Vector3(0, 0, 0), Vector3(3.2, 0.2, 1.6)), &"stone", true)
	g.fill_box(AABB(Vector3(0, 0.2, 0.3), Vector3(3.2, 2.8, 1.0)), &"stone")
	return g


func _debris(s: VoxelStructure) -> Array:
	var out: Array = []
	for c: Node in s.get_children():
		if c is VoxelDebris:
			out.append(c)
	return out


## One 35-damage hit throws at most 8 chips, drawn with the stone's own material.
func _test_chips_capped() -> void:
	var stone := ShaderMaterial.new()
	stone.shader = load("res://scripts/map/voxel_surface.gdshader")
	var s := _make(_thick_wall(), {&"stone": stone})
	var at := Vector3(1.6, 1.4, 0.3)
	s.apply_command(s.make_carve(at, s.radius_for_damage(35.0), Vector3.BACK, _seed), false)
	var ds: Array = _debris(s)
	var most: int = 0
	var same_look: bool = not ds.is_empty()
	for d: VoxelDebris in ds:
		most = maxi(most, d.multimesh.instance_count)
		same_look = same_look and d.material_override == stone
	check(not ds.is_empty() and most <= 8, "chips: one hit throws at most 8 chips per cloud (%d clouds, most %d)" % [ds.size(), most])
	check(same_look, "chips: drawn with the stone's own material")
	s.queue_free()
