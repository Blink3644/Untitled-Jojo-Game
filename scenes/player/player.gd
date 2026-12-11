class_name Player
extends CharacterBody3D
## A duel player (placeholder capsule).
##
## The host simulates every player from its owner's inputs and broadcasts the result.
## The owning client predicts its own movement right away, then, when host state arrives,
## rewinds to it and replays the inputs the host hasn't processed yet. Any leftover error
## is faded out of the visual instead of snapping. Other players are interpolated.

const HOST_COLOR: Color = Color(0.25, 0.45, 0.95)
const CLIENT_COLOR: Color = Color(0.9, 0.3, 0.3)
## Voxel model per side. Drop <id>.vox into user://characters/ to swap one (see CharacterModel).
const HOST_MODEL_ID: String = "duelist_a"
const CLIENT_MODEL_ID: String = "duelist_b"
const MAX_SNAPSHOTS: int = 30
const STATS_INTERVAL_S: float = 5.0

@export var movement: MovementTuning
@export var net: NetTuning

var peer_id: int = 1
var display_name: String = ""
var spawn_position: Vector3 = Vector3.ZERO

var _facing_yaw: float = 0.0
## Whether the last simulated tick ended on the floor. Tracked by hand and sent with host state,
## because is_on_floor() keeps the client's predicted value after a rewind and broke jump replays.
var _grounded: bool = false
var _jump_buffer: float = 0.0

# Owning client: inputs sent but not yet confirmed by the host.
var _seq: int = 0
var _pending: Array[NetCodec.InputFrame] = []
var _visual_offset: Vector3 = Vector3.ZERO
## Newest host state for our own player, applied at the start of the next physics tick.
## Replays must run inside a physics tick: outside one, move_and_slide() uses the render
## frame's delta instead of the physics delta, which threw replays off by about a frame.
var _latest_state: Dictionary = {}

# Host: inputs received from the owning client.
var _server_queue: Array[NetCodec.InputFrame] = []
var _last_received_seq: int = 0
var _last_processed_seq: int = 0

# Other clients: recent host states, for interpolation.
var _snapshots: Array[Dictionary] = []

# Prediction stats, printed every few seconds on the owning client.
var _stats_elapsed: float = 0.0
var _stats_corrections: int = 0
var _stats_error_sum: float = 0.0
var _stats_error_max: float = 0.0
var _stats_states: int = 0

@onready var _visual: Node3D = $Visual
@onready var _model: CharacterModel = $Visual/Body
@onready var _nose: MeshInstance3D = $Visual/Nose
@onready var _name_label: Label3D = $Visual/NameLabel
@onready var _camera_rig: CameraRig = $CameraRig


func _ready() -> void:
	_name_label.text = display_name
	_model.model_id = HOST_MODEL_ID if peer_id == 1 else CLIENT_MODEL_ID
	var is_placeholder: bool = _model.loaded_path.is_empty()
	# The nose and team colour only matter on the placeholder capsule; voxel models carry their own.
	_nose.visible = is_placeholder
	print("[player] %s model: %s" % [display_name, "placeholder capsule" if is_placeholder else _model.loaded_path])
	if is_placeholder:
		var material := StandardMaterial3D.new()
		material.albedo_color = HOST_COLOR if peer_id == 1 else CLIENT_COLOR
		_model.material_override = material
	if is_local():
		_camera_rig.activate(_visual, self)
	else:
		_camera_rig.queue_free()
		_camera_rig = null


func is_local() -> bool:
	return peer_id == multiplayer.get_unique_id()


func _physics_process(delta: float) -> void:
	if multiplayer.is_server():
		_server_tick(delta)
	elif is_local():
		_client_predict_tick(delta)


func _process(delta: float) -> void:
	if not multiplayer.is_server() and not is_local():
		_interpolate_remote()
	_visual_offset *= exp(-net.correction_decay * delta)
	_visual.position = _visual_offset
	_visual.rotation.y = lerp_angle(_visual.rotation.y, _facing_yaw, 1.0 - exp(-movement.turn_speed * delta))
	if is_local() and not multiplayer.is_server():
		_update_stats(delta)


# --- Shared simulation -------------------------------------------------------

## Advances this player by one physics tick. Must give the same result on host and client.
## Returns true if the player jumped.
func _simulate(f: NetCodec.InputFrame) -> bool:
	var dt: float = get_physics_process_delta_time()
	var dir: Vector3 = Basis(Vector3.UP, f.yaw) * Vector3(f.move.x, 0.0, f.move.y)
	var speed: float = movement.sprint_speed if f.sprint else movement.walk_speed
	var accel: float = movement.ground_accel if _grounded else movement.air_accel
	var horizontal := Vector3(velocity.x, 0.0, velocity.z).move_toward(dir * speed, accel * dt)
	velocity.x = horizontal.x
	velocity.z = horizontal.z
	var jumped: bool = false
	if _grounded and f.jump:
		velocity.y = movement.jump_velocity
		jumped = true
	else:
		# Gravity applies on the ground too, so every tick pushes into the floor and move_and_slide
		# finds it. Otherwise floor detection would lean on CharacterBody3D's internal "was on floor"
		# flag, which a rewind can't reset, and replayed jumps got dropped.
		velocity.y -= movement.gravity * dt
	move_and_slide()
	_grounded = is_on_floor()
	if dir.length_squared() > 0.01:
		_facing_yaw = atan2(-dir.x, -dir.z)
	return jumped


func _gather_input(delta: float) -> NetCodec.InputFrame:
	_seq += 1
	var f := NetCodec.InputFrame.new()
	f.seq = _seq
	if Lobby.bot_mode:
		var t: float = _seq / 60.0
		f.move = Vector2(sin(t * 0.8), cos(t * 0.8))
		f.sprint = fmod(t, 6.0) > 3.0
		if _seq % 150 == 0:
			_jump_buffer = movement.input_buffer_time
	else:
		f.move = Input.get_vector(&"move_left", &"move_right", &"move_forward", &"move_back")
		f.sprint = Input.is_action_pressed(&"sprint")
		if Input.is_action_just_pressed(&"jump"):
			_jump_buffer = movement.input_buffer_time
	f.yaw = _camera_rig.yaw if _camera_rig != null else 0.0
	f.jump = _jump_buffer > 0.0
	_jump_buffer = maxf(0.0, _jump_buffer - delta)
	return f


# --- Host ----------------------------------------------------------------------

func _server_tick(delta: float) -> void:
	if is_local():
		var own: NetCodec.InputFrame = _gather_input(delta)
		if _simulate(own):
			_jump_buffer = 0.0
		_last_processed_seq = own.seq
	else:
		# Catch up if the client's inputs piled up (e.g. after a lag spike).
		while _server_queue.size() > net.max_input_backlog:
			_process_client_input(_server_queue.pop_front())
		# Simulate each client input exactly once, in order, so the host matches the client's
		# prediction. If no input arrived this tick, the player waits for it instead of guessing.
		if not _server_queue.is_empty():
			_process_client_input(_server_queue.pop_front())
	if global_position.y < movement.fall_respawn_y:
		global_position = spawn_position
		velocity = Vector3.ZERO
		_grounded = false
	_broadcast_state()


func _process_client_input(f: NetCodec.InputFrame) -> void:
	_simulate(f)
	_last_processed_seq = f.seq


func _broadcast_state() -> void:
	var arena := get_parent().get_parent() as Arena
	if arena == null:
		return
	for peer: int in arena.ready_peers:
		if peer != 1:
			Lobby.send(self, peer, &"_client_state", [_last_processed_seq, global_position, velocity, _grounded, _facing_yaw])


@rpc("any_peer", "call_remote", "unreliable_ordered")
func _server_input(frames: Array) -> void:
	if not multiplayer.is_server() or multiplayer.get_remote_sender_id() != peer_id:
		return
	if frames.size() > net.input_redundancy:
		return
	for data: Variant in frames:
		var f: NetCodec.InputFrame = NetCodec.unpack_input(data)
		if f == null:
			return
		if f.seq <= _last_received_seq:
			continue
		_last_received_seq = f.seq
		_server_queue.append(f)


# --- Owning client: prediction and reconciliation -------------------------------

func _client_predict_tick(delta: float) -> void:
	if not _latest_state.is_empty():
		var state: Dictionary = _latest_state
		_latest_state = {}
		_reconcile(state["ack"], state["pos"], state["vel"], state["grounded"])
	var f: NetCodec.InputFrame = _gather_input(delta)
	if _simulate(f):
		_jump_buffer = 0.0
	f.predicted_position = global_position
	_pending.append(f)
	if _pending.size() > net.max_pending_inputs:
		_pending.pop_front()
	var recent: Array = []
	for i: int in range(maxi(0, _pending.size() - net.input_redundancy), _pending.size()):
		recent.append(NetCodec.pack_input(_pending[i]))
	Lobby.send(self, 1, &"_server_input", [recent])


@rpc("authority", "call_remote", "unreliable_ordered")
func _client_state(ack_seq: int, pos: Vector3, vel: Vector3, grounded: bool, facing: float) -> void:
	if is_local():
		if _latest_state.is_empty() or ack_seq >= int(_latest_state["ack"]):
			_latest_state = {"ack": ack_seq, "pos": pos, "vel": vel, "grounded": grounded}
	else:
		_snapshots.append({"t": Time.get_ticks_usec() / 1_000_000.0, "pos": pos, "facing": facing})
		if _snapshots.size() > MAX_SNAPSHOTS:
			_snapshots.pop_front()


func _reconcile(ack_seq: int, pos: Vector3, vel: Vector3, grounded: bool) -> void:
	_stats_states += 1
	# Find what we predicted for the input the host just confirmed, and drop confirmed inputs.
	var acked: NetCodec.InputFrame = null
	while not _pending.is_empty() and _pending[0].seq <= ack_seq:
		acked = _pending.pop_front()
	# If our prediction for that input matches the host, keep predicting untouched. Rewinding and
	# replaying anyway adds its own small errors, because CharacterBody3D keeps hidden floor state
	# that a rewind can't restore.
	if acked != null and acked.seq == ack_seq and acked.predicted_position.distance_to(pos) <= net.reconcile_tolerance:
		return
	var predicted: Vector3 = global_position
	var predicted_facing: float = _facing_yaw
	global_position = pos
	velocity = vel
	_grounded = grounded
	for f: NetCodec.InputFrame in _pending:
		_simulate(f)
		f.predicted_position = global_position
	_facing_yaw = predicted_facing
	var error: Vector3 = predicted - global_position
	var error_len: float = error.length()
	if error_len > net.snap_distance:
		_visual_offset = Vector3.ZERO
	else:
		_visual_offset += error
	if Lobby.net_debug and error_len > 0.05:
		var other_distance: float = -1.0
		for sibling: Node in get_parent().get_children():
			if sibling != self and sibling is Node3D:
				other_distance = global_position.distance_to((sibling as Node3D).global_position)
		print("[net-debug] ack %d, %d inputs replayed, error %s, host pos %s, host grounded %s, host vel %s, distance to other player %.2f m" % [
			ack_seq, _pending.size(), error, pos, grounded, vel, other_distance])
	if error_len > 0.01:
		_stats_corrections += 1
		_stats_error_sum += error_len
		_stats_error_max = maxf(_stats_error_max, error_len)


func _update_stats(delta: float) -> void:
	_stats_elapsed += delta
	if _stats_elapsed < STATS_INTERVAL_S:
		return
	var avg: float = _stats_error_sum / _stats_corrections if _stats_corrections > 0 else 0.0
	print("[net] %d host states, %d corrections over 1 cm, avg %.3f m, max %.3f m, ping %d ms" % [
		_stats_states, _stats_corrections, avg, _stats_error_max, Lobby.pings.get(peer_id, 0)])
	_stats_elapsed = 0.0
	_stats_corrections = 0
	_stats_error_sum = 0.0
	_stats_error_max = 0.0
	_stats_states = 0


# --- Other clients: interpolation ------------------------------------------------

func _interpolate_remote() -> void:
	if _snapshots.is_empty():
		return
	var render_t: float = Time.get_ticks_usec() / 1_000_000.0 - net.interpolation_delay
	var newest: Dictionary = _snapshots[-1]
	if render_t >= float(newest["t"]) or _snapshots.size() == 1:
		global_position = newest["pos"]
		_facing_yaw = newest["facing"]
		return
	for i: int in range(_snapshots.size() - 1, 0, -1):
		var a: Dictionary = _snapshots[i - 1]
		var b: Dictionary = _snapshots[i]
		if float(a["t"]) <= render_t:
			var span: float = maxf(0.0001, float(b["t"]) - float(a["t"]))
			var w: float = clampf((render_t - float(a["t"])) / span, 0.0, 1.0)
			global_position = (a["pos"] as Vector3).lerp(b["pos"], w)
			_facing_yaw = lerp_angle(float(a["facing"]), float(b["facing"]), w)
			return
	global_position = _snapshots[0]["pos"]
