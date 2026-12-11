class_name ZombieHorde
extends Node3D
## Many simple voxel zombies.
##
## Rendering: one MultiMesh per body part, so 200 zombies cost 6 draw calls, not 1,200.
## Simulation (host only): steer toward the nearest player with grid-based separation, or,
## with use_physics, one CharacterBody3D each against the voxel collision.
## Network: the host packs 8 bytes per zombie into MTU-sized snapshot parts; clients interpolate.

const SNAPSHOT_VERSION: int = 2
const BYTES_PER_ZOMBIE: int = 8
const HEADER_BYTES: int = 8
const MAX_PER_PACKET: int = 150   # 150 * 8 + 8 = 1,208 bytes, leaves room for RPC and player states
const CELL: float = 0.7
const STOP_DIST: float = 0.9
const RADIUS: float = 0.3

var settings: VoxelTestSettings
var use_physics: bool = false
var bounds_min := Vector3.ZERO      # walkable area, world space
var bounds_max := Vector3.ONE
var floor_y: float = 0.0
var targets: Array[Vector3] = []    # player positions, set by main every frame

var count: int = 0
var pos := PackedVector3Array()
var yaw := PackedFloat32Array()
var phase := PackedFloat32Array()
var _prev_pos := PackedVector3Array()  # client interpolation
var _next_pos := PackedVector3Array()
var _prev_yaw := PackedFloat32Array()
var _next_yaw := PackedFloat32Array()
var _interp_t: float = 1.0
var _snap_interval: float = 0.05
var _bodies: Array[CharacterBody3D] = []
var _mm: Array[MultiMesh] = []
var _rest: Array[Transform3D] = []
var _seq: int = 0

var sim_us: int = 0                 # last frame's simulation cost
var render_us: int = 0              # last frame's multimesh upload cost


func setup(p_settings: VoxelTestSettings, meshes: Dictionary) -> void:
	settings = p_settings
	for part: StringName in VoxelModel.PART_NAMES:
		var mm := MultiMesh.new()
		mm.transform_format = MultiMesh.TRANSFORM_3D
		mm.mesh = meshes[part]
		var mmi := MultiMeshInstance3D.new()
		mmi.name = "Zombies_" + String(part)
		mmi.multimesh = mm
		add_child(mmi)
		_mm.push_back(mm)
		_rest.push_back(VoxelModel.rest_transform(part))


func set_count(n: int, seed_value: int = 1) -> void:
	for b: CharacterBody3D in _bodies:
		b.queue_free()
	_bodies.clear()
	count = n
	pos.resize(n)
	yaw.resize(n)
	phase.resize(n)
	var rng := RandomNumberGenerator.new()
	rng.seed = seed_value
	for i: int in n:
		pos[i] = Vector3(rng.randf_range(bounds_min.x, bounds_max.x), floor_y, rng.randf_range(bounds_min.z, bounds_max.z))
		yaw[i] = rng.randf() * TAU
		phase[i] = rng.randf() * TAU
		if use_physics:
			var body := CharacterBody3D.new()
			var shape := CollisionShape3D.new()
			var cap := CapsuleShape3D.new()
			cap.radius = RADIUS
			cap.height = 1.7
			shape.shape = cap
			shape.position.y = 0.85
			body.add_child(shape)
			body.collision_layer = 2
			body.collision_mask = 1
			add_child(body)
			body.global_position = pos[i] + Vector3(0, 0.05, 0)
			_bodies.push_back(body)
	_prev_pos = pos.duplicate()
	_next_pos = pos.duplicate()
	_prev_yaw = yaw.duplicate()
	_next_yaw = yaw.duplicate()
	for mm: MultiMesh in _mm:
		mm.instance_count = n


## Host: move every zombie. Kinematic mode runs here; physics mode runs in step_physics.
func simulate(delta: float) -> void:
	var t0: int = Time.get_ticks_usec()
	if count == 0:
		sim_us = 0
		return
	if use_physics:
		for i: int in count:
			pos[i] = _bodies[i].global_position
	# Spatial hash for separation.
	var grid := {}
	for i: int in count:
		var key := Vector2i(floori(pos[i].x / CELL), floori(pos[i].z / CELL))
		if grid.has(key):
			(grid[key] as PackedInt32Array).push_back(i)
		else:
			grid[key] = PackedInt32Array([i])
	var speed: float = settings.zombie_speed
	for i: int in count:
		var p: Vector3 = pos[i]
		var want := Vector3.ZERO
		var best: float = INF
		var tgt: Vector3 = p
		for t: Vector3 in targets:
			var d2: float = (t.x - p.x) * (t.x - p.x) + (t.z - p.z) * (t.z - p.z)
			if d2 < best:
				best = d2
				tgt = t
		if best < INF and best > STOP_DIST * STOP_DIST:
			want = Vector3(tgt.x - p.x, 0, tgt.z - p.z).normalized()
		var push := Vector3.ZERO
		var cx: int = floori(p.x / CELL)
		var cz: int = floori(p.z / CELL)
		for gz: int in range(cz - 1, cz + 2):
			for gx: int in range(cx - 1, cx + 2):
				var bucket: Variant = grid.get(Vector2i(gx, gz))
				if bucket == null:
					continue
				for j: int in (bucket as PackedInt32Array):
					if j == i:
						continue
					var o: Vector3 = pos[j]
					var dx: float = p.x - o.x
					var dz: float = p.z - o.z
					var d2: float = dx * dx + dz * dz
					if d2 < 4.0 * RADIUS * RADIUS and d2 > 0.0001:
						var d: float = sqrt(d2)
						push += Vector3(dx / d, 0, dz / d) * (2.0 * RADIUS - d)
		var vel: Vector3 = want * speed + push * 4.0
		if want != Vector3.ZERO:
			yaw[i] = lerp_angle(yaw[i], atan2(want.x, want.z), minf(delta * 6.0, 1.0))
		phase[i] = fmod(phase[i] + delta * (2.0 + 4.0 * want.length()), TAU)
		if use_physics:
			_bodies[i].velocity = Vector3(vel.x, _bodies[i].velocity.y - 9.8 * delta, vel.z)
		else:
			p += vel * delta
			p.x = clampf(p.x, bounds_min.x, bounds_max.x)
			p.z = clampf(p.z, bounds_min.z, bounds_max.z)
			pos[i] = p
	sim_us = Time.get_ticks_usec() - t0


func step_physics() -> void:
	if not use_physics:
		return
	for b: CharacterBody3D in _bodies:
		b.move_and_slide()


## Host: snapshot of every zombie, split so each packet stays under the ENet MTU (1392 bytes).
## Each part: 8-byte header (version, 0, seq u16, total u16, start u16) + 8 bytes per zombie
## (centimetre positions, byte angles).
func encode_snapshot() -> Array[PackedByteArray]:
	_seq = (_seq + 1) & 0xFFFF
	var parts: Array[PackedByteArray] = []
	var start: int = 0
	while start < count or (count == 0 and parts.is_empty()):
		var n: int = mini(MAX_PER_PACKET, count - start)
		var out := PackedByteArray()
		out.resize(HEADER_BYTES + n * BYTES_PER_ZOMBIE)
		out.encode_u8(0, SNAPSHOT_VERSION)
		out.encode_u8(1, 0)
		out.encode_u16(2, _seq)
		out.encode_u16(4, count)
		out.encode_u16(6, start)
		var o: int = HEADER_BYTES
		for i: int in range(start, start + n):
			var p: Vector3 = pos[i]
			out.encode_s16(o, clampi(roundi(p.x * 100.0), -32768, 32767))
			out.encode_s16(o + 2, clampi(roundi(p.y * 100.0), -32768, 32767))
			out.encode_s16(o + 4, clampi(roundi(p.z * 100.0), -32768, 32767))
			out.encode_u8(o + 6, roundi(fposmod(yaw[i], TAU) / TAU * 255.0) & 0xFF)
			out.encode_u8(o + 7, roundi(phase[i] / TAU * 255.0) & 0xFF)
			o += BYTES_PER_ZOMBIE
		parts.push_back(out)
		start += maxi(n, 1)
	return parts


## Client: take one snapshot part. The first part (start 0) starts a new interpolation step.
func apply_snapshot(data: PackedByteArray, interval: float) -> void:
	if data.size() < HEADER_BYTES or data.decode_u8(0) != SNAPSHOT_VERSION:
		return
	var total: int = data.decode_u16(4)
	var start: int = data.decode_u16(6)
	var n: int = (data.size() - HEADER_BYTES) / BYTES_PER_ZOMBIE
	if total != count:
		set_count(total)
	if start + n > count:
		return
	if start == 0:
		_prev_pos = pos.duplicate()
		_prev_yaw = yaw.duplicate()
		_next_pos = pos.duplicate()
		_next_yaw = yaw.duplicate()
		_snap_interval = interval
		_interp_t = 0.0
	var o: int = HEADER_BYTES
	for i: int in range(start, start + n):
		_next_pos[i] = Vector3(data.decode_s16(o), data.decode_s16(o + 2), data.decode_s16(o + 4)) * 0.01
		_next_yaw[i] = data.decode_u8(o + 6) / 255.0 * TAU
		phase[i] = data.decode_u8(o + 7) / 255.0 * TAU
		o += BYTES_PER_ZOMBIE


func interpolate(delta: float) -> void:
	if _interp_t >= 1.0 or count == 0:
		return
	_interp_t = minf(_interp_t + delta / _snap_interval, 1.0)
	for i: int in count:
		pos[i] = _prev_pos[i].lerp(_next_pos[i], _interp_t)
		yaw[i] = lerp_angle(_prev_yaw[i], _next_yaw[i], _interp_t)


## Writes every part transform straight into the MultiMesh buffers.
func update_render() -> void:
	var t0: int = Time.get_ticks_usec()
	if count == 0:
		render_us = 0
		return
	for part_i: int in _mm.size():
		var buf := PackedFloat32Array()
		buf.resize(count * 12)
		var rest: Transform3D = _rest[part_i]
		var limb: int = part_i  # 0 torso,1 head,2 arm_l,3 arm_r,4 leg_l,5 leg_r
		var k: int = 0
		for i: int in count:
			var s: float = sin(phase[i])
			var rot := Vector3.ZERO
			match limb:
				2: rot = Vector3(-1.3 + s * 0.2, 0, 0)       # zombie arms reach forward
				3: rot = Vector3(-1.3 - s * 0.2, 0, 0)
				4: rot = Vector3(s * 0.6, 0, 0)
				5: rot = Vector3(-s * 0.6, 0, 0)
				1: rot = Vector3(0.2, 0, s * 0.1)
			var root := Transform3D(Basis(Vector3.UP, yaw[i]), pos[i])
			var tr: Transform3D = root * Transform3D(Basis.from_euler(rot), rest.origin)
			var b: Basis = tr.basis
			buf[k] = b.x.x; buf[k + 1] = b.y.x; buf[k + 2] = b.z.x; buf[k + 3] = tr.origin.x
			buf[k + 4] = b.x.y; buf[k + 5] = b.y.y; buf[k + 6] = b.z.y; buf[k + 7] = tr.origin.y
			buf[k + 8] = b.x.z; buf[k + 9] = b.y.z; buf[k + 10] = b.z.z; buf[k + 11] = tr.origin.z
			k += 12
		_mm[part_i].buffer = buf
	render_us = Time.get_ticks_usec() - t0
