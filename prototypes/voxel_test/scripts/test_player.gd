class_name TestPlayer
extends CharacterBody3D
## A player in the tech test: a voxel hero on a capsule. Local players read input (or run a bot
## script in benchmark mode); remote players just show the last state the network gave them.
## Movement is client-owned here on purpose: the real host-authoritative netcode belongs to M1.

signal punch_requested(origin: Vector3, dir: Vector3, radius_scale: float)

const STATE_BYTES: int = 16
const SPEED: float = 4.0
const PUNCH_RANGE: float = 2.5

var peer_id: int = 1
var is_local: bool = false
var is_bot: bool = false
var character: VoxelCharacter
var settings: VoxelTestSettings
var room_center := Vector3.ZERO
var bot_wall_points: Callable       # () -> Vector3, a random point on a wall

var _cam_yaw: float = 0.0
var _cam_pitch: float = -0.35
var _barrage_left: float = 0.0
var _barrage_tick: float = 0.0
var _pose_left: float = 0.0
var _bot_t: float = 0.0
var _bot_punch_t: float = 0.0
var _rng := RandomNumberGenerator.new()
var camera: Camera3D


func setup(p_settings: VoxelTestSettings, meshes: Dictionary, local: bool, bot: bool, tint: Color) -> void:
	settings = p_settings
	is_local = local
	is_bot = bot
	_rng.seed = peer_id * 977
	_bot_t = float(peer_id % 7)
	var shape := CollisionShape3D.new()
	var cap := CapsuleShape3D.new()
	cap.radius = 0.3
	cap.height = 1.8
	shape.shape = cap
	shape.position.y = 0.9
	add_child(shape)
	collision_layer = 4
	collision_mask = 1
	character = VoxelCharacter.new()
	character.barrage_rate = settings.barrage_hits_per_second
	add_child(character)
	character.setup(meshes, tint)
	if local and not bot:
		camera = Camera3D.new()
		camera.current = true
		add_child(camera)


func _physics_process(delta: float) -> void:
	if not is_local:
		return
	var input := Vector2.ZERO
	if is_bot:
		input = _bot_update(delta)
	else:
		input = Input.get_vector(&"move_left", &"move_right", &"move_forward", &"move_back")
		if Input.is_action_just_pressed(&"punch"):
			_punch(1.0)
		if Input.is_action_just_pressed(&"barrage"):
			_barrage_left = 2.0
		if Input.is_action_just_pressed(&"pose"):
			_pose_left = 2.5
	var dir := Vector3(input.x, 0, input.y).rotated(Vector3.UP, _cam_yaw)
	velocity.x = dir.x * SPEED
	velocity.z = dir.z * SPEED
	velocity.y = 0.0 if is_on_floor() else velocity.y - 9.8 * delta
	if not is_bot and is_on_floor() and Input.is_action_just_pressed(&"jump"):
		velocity.y = 5.0
	move_and_slide()
	if dir.length() > 0.1 and _barrage_left <= 0.0:
		rotation.y = lerp_angle(rotation.y, atan2(dir.x, dir.z), minf(delta * 12.0, 1.0))
	# Animation choice.
	_pose_left -= delta
	if _barrage_left > 0.0:
		_barrage_left -= delta
		_barrage_tick += delta
		var every: float = 1.0 / settings.barrage_hits_per_second
		while _barrage_tick >= every:
			_barrage_tick -= every
			_punch(0.5)
		character.play(VoxelCharacter.Anim.BARRAGE)
	elif _pose_left > 0.0:
		character.play(VoxelCharacter.Anim.POSE)
	else:
		character.play(VoxelCharacter.Anim.WALK)
	character.move_speed = Vector2(velocity.x, velocity.z).length()
	if camera:
		var back := Vector3(0, 0, 4.0).rotated(Vector3.RIGHT, _cam_pitch).rotated(Vector3.UP, _cam_yaw)
		camera.global_position = global_position + Vector3(0, 1.6, 0) + back
		camera.look_at(global_position + Vector3(0, 1.4, 0))


func _unhandled_input(event: InputEvent) -> void:
	if not is_local or is_bot:
		return
	if event is InputEventMouseMotion and Input.mouse_mode == Input.MOUSE_MODE_CAPTURED:
		var m: InputEventMouseMotion = event
		_cam_yaw -= m.relative.x * 0.005
		_cam_pitch = clampf(_cam_pitch - m.relative.y * 0.005, -1.2, 0.4)


func _punch(radius_scale: float) -> void:
	var origin: Vector3 = global_position + Vector3(0, 1.3, 0)
	var dir := Vector3(sin(rotation.y), 0, cos(rotation.y))
	if is_bot:
		var target: Vector3 = bot_wall_points.call()
		dir = (target - origin).normalized()
		rotation.y = atan2(dir.x, dir.z)
	punch_requested.emit(origin, dir, radius_scale)


## Benchmark bot: circles the room, punches a wall every 0.25 s, barrages and poses now and then.
func _bot_update(delta: float) -> Vector2:
	_bot_t += delta
	_bot_punch_t += delta
	if _bot_punch_t >= 0.25 and _barrage_left <= 0.0:
		_bot_punch_t = 0.0
		_punch(1.0)
	var cycle: float = fmod(_bot_t, 10.0)
	if cycle < delta * 1.5 and _barrage_left <= 0.0:
		_barrage_left = 2.0
	if absf(cycle - 5.0) < delta * 0.75:
		_pose_left = 1.5
	if _barrage_left > 0.0 or _pose_left > 0.0:
		return Vector2.ZERO
	var target: Vector3 = room_center + Vector3(cos(_bot_t * 0.4), 0, sin(_bot_t * 0.4)) * 2.2
	var to := Vector2(target.x - global_position.x, target.z - global_position.z)
	return to.normalized() if to.length() > 0.2 else Vector2.ZERO


func encode_state() -> PackedByteArray:
	var out := PackedByteArray()
	out.resize(STATE_BYTES)
	out.encode_u32(0, peer_id)
	out.encode_s16(4, clampi(roundi(global_position.x * 100.0), -32768, 32767))
	out.encode_s16(6, clampi(roundi(global_position.y * 100.0), -32768, 32767))
	out.encode_s16(8, clampi(roundi(global_position.z * 100.0), -32768, 32767))
	out.encode_u8(10, roundi(fposmod(rotation.y, TAU) / TAU * 255.0) & 0xFF)
	out.encode_u8(11, character.anim)
	out.encode_u16(12, roundi(character.move_speed * 100.0))
	out.encode_u16(14, 0)
	return out


func apply_state(data: PackedByteArray, offset: int) -> void:
	var target := Vector3(data.decode_s16(offset + 4), data.decode_s16(offset + 6), data.decode_s16(offset + 8)) * 0.01
	global_position = global_position.lerp(target, 0.5)
	rotation.y = data.decode_u8(offset + 10) / 255.0 * TAU
	character.play(data.decode_u8(offset + 11) as VoxelCharacter.Anim)
	character.move_speed = data.decode_u16(offset + 12) / 100.0
