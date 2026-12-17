class_name VoxelPiece
extends RigidBody3D
## A loose piece of a voxel structure (layer 3, physics). Its own small VoxelGrid, a
## greedy mesh drawn with the map's voxel shaders in body space (so the stone pattern
## stays glued to it as it tumbles), and box collision built from its strain cells.
##
## On the host it is a real rigid body. It reports hard landings (to crumble) and hard
## hits on standing structure (to carve it, the chain reaction). On clients it is frozen
## and follows the host's snapshots, so every screen shows the same fall.
## Layer 2, gradual: a piece can hang from a hinge first, then let go.

signal landed_hard(piece: VoxelPiece, speed: float)
signal struck(piece: VoxelPiece, point: Vector3, speed: float)

var piece_id: int = 0
var grid: VoxelGrid
var tuning: VoxelDestructionTuning
var simulate: bool = true
var hinge: HingeJoint3D
var com_local := Vector3.ZERO

var _hinge_age: float = 0.0
var _hinge_rest := Basis()
var _prev_vel := Vector3.ZERO
var _rest_time: float = 0.0
var _mesh: MeshInstance3D
## Client-side snapshot interpolation: [time, Transform3D] pairs.
var _snaps: Array = []
var _strike_cooldown: float = 0.0


func setup(p_id: int, p_grid: VoxelGrid, p_tuning: VoxelDestructionTuning, materials: Dictionary, p_simulate: bool) -> void:
	piece_id = p_id
	grid = p_grid
	tuning = p_tuning
	simulate = p_simulate
	name = "Piece%d" % piece_id
	collision_layer = 1
	collision_mask = 1
	position = grid.origin
	var local := VoxelGrid.new(grid.size, grid.voxel_size, Vector3.ZERO)
	local.data = grid.data
	local.materials = grid.materials
	var surfaces: Dictionary = VoxelGreedyMesher.mesh(VoxelGreedyMesher.padded(local, Vector3i.ZERO, grid.size), grid.size, grid.voxel_size, Vector3.ZERO)
	_mesh = MeshInstance3D.new()
	_mesh.mesh = VoxelGreedyMesher.to_array_mesh(surfaces, grid, materials)
	_mesh.set_instance_shader_parameter("local_space", 1.0)
	_mesh.set_instance_shader_parameter("space_origin", grid.origin)
	_mesh.set_instance_shader_parameter("tint_amount", 1.0)
	add_child(_mesh)
	var weight: float = _build_shapes()
	mass = maxf(weight * tuning.mass_per_voxel, 0.5)
	center_of_mass_mode = RigidBody3D.CENTER_OF_MASS_MODE_CUSTOM
	center_of_mass = com_local
	physics_material_override = PhysicsMaterial.new()
	physics_material_override.friction = 0.9
	physics_material_override.bounce = 0.05
	continuous_cd = true
	contact_monitor = simulate
	max_contacts_reported = 4 if simulate else 0
	if not simulate:
		freeze = true
		freeze_mode = RigidBody3D.FREEZE_MODE_KINEMATIC
	else:
		body_entered.connect(_on_body_entered)


func voxel_count() -> int:
	return grid.count_solid()


## World position of the centre of mass.
func world_com() -> Vector3:
	return global_transform * com_local


## Hangs the piece from a hinge on the static world (layer 2): it swings down around
## the line where it snapped and lets go after hinge_release_deg or hinge_release_time.
func attach_hinge(point: Vector3, axis: Vector3) -> void:
	if not simulate:
		return
	hinge = HingeJoint3D.new()
	hinge.name = "Hinge"
	add_child(hinge)
	# Joint frame: its local Z is the hinge axis.
	var z := axis.normalized()
	var x := z.cross(Vector3.UP)
	if x.length() < 0.1:
		x = z.cross(Vector3.RIGHT)
	x = x.normalized()
	hinge.global_transform = Transform3D(Basis(x, z.cross(x), z), point)
	hinge.node_a = hinge.get_path_to(self)
	hinge.set_param(HingeJoint3D.PARAM_BIAS, 0.3)
	hinge.set_flag(HingeJoint3D.FLAG_USE_LIMIT, false)
	angular_damp = tuning.hinge_damp * 4.0
	_hinge_rest = global_basis
	_hinge_age = 0.0


func release_hinge() -> void:
	if hinge:
		hinge.queue_free()
		hinge = null
		angular_damp = 0.0


func push_snapshot(t: float, xf: Transform3D) -> void:
	_snaps.append([t, xf])
	if _snaps.size() > 8:
		_snaps.pop_front()


## Client: follows host snapshots `delay` seconds behind so it always interpolates.
func follow(now: float, delay: float) -> void:
	if _snaps.is_empty():
		return
	var t: float = now - delay
	var a: Array = _snaps[0]
	if t <= float(a[0]) or _snaps.size() == 1:
		global_transform = a[1]
		return
	for i: int in range(1, _snaps.size()):
		var b: Array = _snaps[i]
		if t <= float(b[0]):
			var w: float = (t - float(a[0])) / maxf(float(b[0]) - float(a[0]), 0.0001)
			global_transform = (a[1] as Transform3D).interpolate_with(b[1], w)
			return
		a = b
	global_transform = a[1]


func _physics_process(delta: float) -> void:
	if not simulate:
		return
	_strike_cooldown = maxf(_strike_cooldown - delta, 0.0)
	if hinge:
		_hinge_age += delta
		var swung: float = rad_to_deg((_hinge_rest.inverse() * global_basis).get_rotation_quaternion().get_angle())
		if swung > tuning.hinge_release_deg or _hinge_age > tuning.hinge_release_time:
			release_hinge()
	# A sudden drop in speed is a hard landing.
	var v: Vector3 = linear_velocity
	var dv: float = (_prev_vel - v).length()
	if dv > tuning.crumble_speed and _prev_vel.length() > tuning.crumble_speed:
		landed_hard.emit(self, dv)
	_prev_vel = v
	if v.length() < 0.15 and angular_velocity.length() < 0.2 and hinge == null:
		_rest_time += delta
		if _rest_time > tuning.sleep_freeze_time and not freeze:
			freeze = true   # rubble: stays put, costs nothing
	else:
		_rest_time = 0.0


func _on_body_entered(other: Node) -> void:
	if _strike_cooldown > 0.0:
		return
	var speed: float = _prev_vel.length()
	if speed < tuning.chain_speed:
		return
	if other is StaticBody3D and other.get_meta(&"voxel_structure", null) != null:
		_strike_cooldown = 0.3
		# The leading side of the piece, roughly where it struck.
		var lead: Vector3 = world_com() + _prev_vel.normalized() * _radius() * 0.8
		struck.emit(self, lead, speed)


func _radius() -> float:
	return (Vector3(grid.size) * grid.voxel_size).length() * 0.5


## Collision: one box per strain-sized cell that is at least a quarter full, merged
## into runs along x. Returns the piece's total weight (voxel weights).
func _build_shapes() -> float:
	var cell: int = maxi(1, tuning.cell_voxels)
	var vs: float = grid.voxel_size
	var dims := Vector3i(ceili(grid.size.x / float(cell)), ceili(grid.size.y / float(cell)), ceili(grid.size.z / float(cell)))
	if dims.x * dims.y * dims.z > 600:
		cell *= 2
		dims = Vector3i(ceili(grid.size.x / float(cell)), ceili(grid.size.y / float(cell)), ceili(grid.size.z / float(cell)))
	var weight: float = 0.0
	var com := Vector3.ZERO
	var full := PackedByteArray()
	full.resize(dims.x * dims.y * dims.z)
	var dens: Dictionary = {}
	for m: int in grid.materials.size():
		dens[m + 1] = float(tuning.density.get(grid.materials[m], 1.0))
	for z: int in grid.size.z:
		for y: int in grid.size.y:
			for x: int in grid.size.x:
				var b: int = grid.data[grid.index(x, y, z)]
				if b == 0:
					continue
				var w: float = float(dens.get(b & VoxelGrid.MAT_MASK, 1.0))
				weight += w
				com += (Vector3(x, y, z) + Vector3.ONE * 0.5) * vs * w
				var ci: int = (x / cell) + (y / cell) * dims.x + (z / cell) * dims.x * dims.y
				full[ci] = mini(full[ci] + 1, 255)
	com_local = com / maxf(weight, 0.001)
	var need: int = maxi(1, (cell * cell * cell) / 4)
	var shapes: int = 0
	var inset: float = vs * 0.4
	for z: int in dims.z:
		for y: int in dims.y:
			var x: int = 0
			while x < dims.x:
				if full[x + y * dims.x + z * dims.x * dims.y] < need:
					x += 1
					continue
				var x1: int = x
				while x1 + 1 < dims.x and full[(x1 + 1) + y * dims.x + z * dims.x * dims.y] >= need:
					x1 += 1
				var lo := Vector3(x, y, z) * cell * vs
				var hi := (Vector3(x1 + 1, y + 1, z + 1) * cell * vs).min(Vector3(grid.size) * vs)
				var cs := CollisionShape3D.new()
				var box := BoxShape3D.new()
				box.size = (hi - lo - Vector3.ONE * inset * 2.0).max(Vector3.ONE * vs * 0.5)
				cs.shape = box
				cs.position = (lo + hi) * 0.5
				add_child(cs)
				shapes += 1
				x = x1 + 1
	if shapes == 0:
		# A thin sliver: one box around its voxels.
		var cs := CollisionShape3D.new()
		var box := BoxShape3D.new()
		box.size = (Vector3(grid.size) * vs - Vector3.ONE * inset).max(Vector3.ONE * vs)
		cs.shape = box
		cs.position = Vector3(grid.size) * vs * 0.5
		add_child(cs)
	return weight
