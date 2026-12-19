class_name Player
extends CharacterBody3D
## A duel player: movement plus the fight moves (FighterSim).
##
## The host simulates every player from its owner's inputs and broadcasts the result,
## fight state included. The owning client predicts its own movement and moves right
## away, then, when host state arrives, rewinds to it and replays the inputs the host
## hasn't processed yet. Any leftover error is faded out of the visual instead of
## snapping. Other players are interpolated. Hits are only ever decided by the host
## (Arena.resolve_hit), with lag compensation.

const HOST_COLOR: Color = Color(0.25, 0.45, 0.95)
const CLIENT_COLOR: Color = Color(0.9, 0.3, 0.3)
## Voxel model per side when nobody picked one. Drop <id>.vox into user://characters/ to swap one (see CharacterModel).
const HOST_MODEL_ID: String = "duelist_a"
const CLIENT_MODEL_ID: String = "duelist_b"
## The training dummy's player id. Real peer ids are random, so this one is just reserved.
const DUMMY_ID: int = 999_999_999
## The CPU opponent's id (host-driven by CpuBrain, like the dummy, but it fights for real).
const CPU_ID: int = 999_999_998
const MAX_SNAPSHOTS: int = 30
const STATS_INTERVAL_S: float = 5.0
## Host: positions kept for lag compensation, one per physics tick (0.5 s).
const HISTORY_SIZE: int = 30
## A host-confirmed hit this soon after a hold we already showed doesn't hold again.
const CONFIRM_WINDOW_MS: int = 500
const A := FighterState.Action

@export var movement: MovementTuning
@export var net: NetTuning
@export var combat: CombatTuning

var peer_id: int = 1
## Host only: drives the training dummy (see DummyBrain). Null for real players.
var brain: FighterBrain = null
## Host: physics ticks this player has simulated, and the tick of its latest fresh guard
## or dash press (for the dummy's timing readout).
var sim_ticks: int = 0
var last_guard_press: int = -1000
var last_dash_press: int = -1000
var _prev_guard: bool = false
var _prev_dash: bool = false
var display_name: String = ""
var model_id: String = ""
var spawn_position: Vector3 = Vector3.ZERO
## Where to face at spawn (world yaw).
var spawn_face: float = 0.0
## Fight state: predicted on the owning client, authoritative on the host, and the
## newest received copy on other clients (see display_fight for what is drawn).
var fight := FighterState.new()
## The fight state being drawn: the interpolated one for remote players on a client.
var display_fight: FighterState = fight
## Local player: the player we're locked on to, or null.
var lock_target: Player = null

var _facing_yaw: float = 0.0
## Whether the last simulated tick ended on the floor. Tracked by hand and sent with host state,
## because is_on_floor() keeps the client's predicted value after a rewind and broke jump replays.
var _grounded: bool = false
var _jump_buffer: float = 0.0
var _light_buffer: float = 0.0
var _heavy_buffer: float = 0.0
var _dash_buffer: float = 0.0
var _grab_buffer: float = 0.0
var _special_buffer: float = 0.0
var _kick_buffer: float = 0.0
## Where the local player last chose to face (kept while the stick is idle).
var _input_face: float = 0.0

# Owning client: inputs sent but not yet confirmed by the host.
var _seq: int = 0
var _pending: Array[NetCodec.InputFrame] = []
var _visual_offset: Vector3 = Vector3.ZERO
## Drawing only: how far the body is moved to hang from a thrower's hand, and how much.
var _pin_offset: Vector3 = Vector3.ZERO
var _pin_w: float = 0.0
## --bot-focus=grab: the last opponent grab seen, and how many so far.
var _demo_serial: int = -1
var _demo_count: int = 0
var _demo_broke: int = -1
## Hitstop hold: where the body is drawn, for how long, and whether it shakes.
var _hold_at: Vector3 = Vector3.ZERO
var _hold_left: float = 0.0
var _hold_total: float = 0.0
var _hold_shake: bool = false
var _shake_flip: float = 1.0
var _hold_started_ms: int = -100000
## Knockout hop: seconds since the knockout (-1 once it has landed), and whether we've
## seen this knockout yet.
var _ko_t: float = -1.0
var _ko_seen: bool = false
## Newest host state for our own player, applied at the start of the next physics tick.
## Replays must run inside a physics tick: outside one, move_and_slide() uses the render
## frame's delta instead of the physics delta, which threw replays off by about a frame.
var _latest_state: Dictionary = {}

# Host: inputs received from the owning client.
var _server_queue: Array[NetCodec.InputFrame] = []
var _last_received_seq: int = 0
var _last_processed_seq: int = 0
## Host: [physics frame, position] for the last HISTORY_SIZE ticks, oldest first.
var _history: Array = []

# Other clients: recent host states, for interpolation.
var _snapshots: Array[Dictionary] = []
var _remote_speed: float = 0.0
## Other players look at an opponent this close (m); see _update_look.
const LOOK_RANGE: float = 12.0
## Drawn horizontal velocity (smoothed) and vertical speed, for the animator.
var _draw_vel: Vector3 = Vector3.ZERO
var _draw_vy: float = 0.0
var _draw_air: bool = false
var _last_draw_pos: Vector3 = Vector3.ZERO

# Animation: the fight serial last shown, so each move starts its animation once.
var _anim_serial: int = -1
var _anim_action: FighterState.Action = A.NONE

# --bot: the opponent swing last answered, how many answers so far, and guard held left.
var _bot_answered: int = -1
var _bot_answers: int = 0
var _bot_guard_ticks: int = 0
var _bot_dash_out: bool = false

# Owning client: impacts shown before the host confirmed them (see _predict_impact),
# swing key -> time shown.
var _predicted_swings: Dictionary[int, float] = {}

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
@onready var _animator: RigAnimator = $Visual/RigAnimator
## Hamon shown on the body (breathing, charge, strikes); purely visual.
var _hamon_fx: HamonFx


func _ready() -> void:
	_name_label.text = display_name
	fight.hp = combat.max_hp
	fight.stamina = CombatTuning.stamina_units(combat.max_stamina)
	_facing_yaw = spawn_face
	_input_face = spawn_face
	_visual.rotation.y = spawn_face
	_hamon_fx = HamonFx.new()
	_visual.add_child(_hamon_fx)
	_load_model()
	# Your own name would only sit in your way.
	_name_label.visible = not is_local()
	if is_local():
		_camera_rig.activate(_visual, self)
		_camera_rig.film_side = Lobby.film_side
		_camera_rig.yaw = spawn_face
	else:
		_camera_rig.queue_free()
		_camera_rig = null
	_last_draw_pos = global_position


func is_local() -> bool:
	return peer_id == multiplayer.get_unique_id()


func is_dummy() -> bool:
	return peer_id == DUMMY_ID


func is_cpu() -> bool:
	return peer_id == CPU_ID


## Driven by the host's computer (dummy or CPU): no client, no ping, no lag compensation.
func is_bot() -> bool:
	return peer_id == DUMMY_ID or peer_id == CPU_ID


func facing_yaw() -> float:
	return _facing_yaw


func camera_rig() -> CameraRig:
	return _camera_rig


func _physics_process(delta: float) -> void:
	if multiplayer.is_server():
		_server_tick(delta)
	elif is_local():
		_client_predict_tick(delta)


func _process(delta: float) -> void:
	if not multiplayer.is_server() and not is_local():
		_interpolate_remote()
	else:
		display_fight = fight
	if is_local():
		_update_lock_on()
	_visual_offset *= exp(-net.correction_decay * delta)
	_apply_hold(delta)
	_visual.position = _visual_offset + Vector3.UP * (_ko_hop(delta) + _donut_bounce(delta))
	_turn_body(delta)
	_animate(delta)
	_pin_to_thrower(delta)
	if is_local() and not multiplayer.is_server():
		_update_stats(delta)


# --- Shared simulation -------------------------------------------------------

## Advances this player by one physics tick. Must give the same result on host and client.
func _simulate(f: NetCodec.InputFrame) -> FighterSim.StepResult:
	var dt: float = get_physics_process_delta_time()
	var dir: Vector3 = Basis(Vector3.UP, f.yaw) * Vector3(f.move.x, 0.0, f.move.y)
	var b := FighterSim.Buttons.new()
	b.light = f.light
	b.heavy = f.heavy
	b.dash = f.dash
	b.grab = f.grab
	b.special = f.special
	b.kick = f.kick
	b.stick = f.move
	b.barrage = f.barrage
	b.guard = f.guard
	b.breathe = f.breathe
	b.sprint = f.sprint
	b.move_dir = dir
	b.face = f.face
	sim_ticks += 1
	if f.guard and not _prev_guard:
		last_guard_press = sim_ticks
	if f.dash and not _prev_dash:
		last_dash_press = sim_ticks
	_prev_guard = f.guard
	_prev_dash = f.dash
	var r: FighterSim.StepResult = FighterSim.step(fight, b, combat)
	if r.can_turn:
		_facing_yaw = f.face
	# Slow time: velocity stays in fight time; accelerations use the slowed clock and the
	# body moves `rate` as far (see the move below).
	var rate: float = r.time_rate
	var fdt: float = dt * rate
	var horizontal := Vector3(velocity.x, 0.0, velocity.z)
	if r.dashing:
		horizontal = r.dash_velocity
	elif r.lunge_speed > 0.0:
		horizontal = Basis(Vector3.UP, _facing_yaw) * Vector3(0.0, 0.0, -r.lunge_speed)
	elif r.input_moves:
		var speed: float = (movement.sprint_speed if f.sprint and r.can_sprint else movement.walk_speed) * r.speed_scale
		var accel: float = movement.ground_accel if _grounded else movement.air_accel
		horizontal = horizontal.move_toward(dir * speed, accel * fdt)
	else:
		# Knocked back or knocked out: slide to a stop. Knocked down: fly, then land and stop.
		var friction: float = combat.knockback_friction
		if fight.action == FighterState.Action.KNOCKDOWN:
			friction = combat.knockdown_land_friction if _grounded else combat.knockdown_air_friction
		horizontal = horizontal.move_toward(Vector3.ZERO, friction * fdt)
	horizontal = _keep_apart(horizontal)
	velocity.x = horizontal.x
	velocity.z = horizontal.z
	if _grounded and f.jump and r.can_jump:
		velocity.y = movement.jump_velocity
		r.jumped = true
	else:
		# Gravity applies on the ground too, so every tick pushes into the floor and move_and_slide
		# finds it. Otherwise floor detection would lean on CharacterBody3D's internal "was on floor"
		# flag, which a rewind can't reset, and replayed jumps got dropped.
		velocity.y -= movement.gravity * fdt
	if rate < 1.0:
		velocity *= rate
		move_and_slide()
		velocity /= rate
	else:
		move_and_slide()
	_grounded = is_on_floor()
	return r


## Fighters don't collide (a hard collision made predictions disagree, see
## docs/progress.md), but walking into someone stops at their body: inside
## `personal_space` metres, the part of our velocity that heads toward them is removed.
## Nothing is ever pushed.
func _keep_apart(horizontal: Vector3) -> Vector3:
	# The host stops a client's player where that client saw the other player (lag
	# compensated, like hits), so fast lunges and dash attacks stop at the same spot on
	# both and don't get pulled back.
	var rewind: float = 0.0
	if multiplayer.is_server() and not is_local() and _arena() != null:
		rewind = _arena().view_rewind(self, false)
	for sibling: Node in get_parent().get_children():
		var p := sibling as Player
		if p == null or p == self:
			continue
		var other: Vector3 = p.position_at(rewind) if rewind > 0.0 else p.global_position
		var away := Vector3(global_position.x - other.x, 0.0, global_position.z - other.z)
		var d: float = away.length()
		# Donut's lunge drives in to its hold distance, where the rising fist meets the gut,
		# and stops on it (not a step past), so the catch lands at the same spacing.
		var donut: bool = fight != null and fight.action == A.DONUT
		var space: float = combat.donut_hold_distance if donut else combat.personal_space
		if donut and d >= space and d < space + 0.5:
			var n_in: Vector3 = away / d
			var closing: float = -horizontal.dot(n_in) / float(FighterSim.TICK_RATE)
			if closing > d - space:
				horizontal += n_in * (closing - (d - space)) * float(FighterSim.TICK_RATE)
			continue
		if d >= space or d < 0.0001:
			continue
		var n: Vector3 = away / d
		var into: float = horizontal.dot(n)
		if into < 0.0:
			horizontal -= n * into
	return horizontal


func _gather_input(delta: float) -> NetCodec.InputFrame:
	_seq += 1
	var f := NetCodec.InputFrame.new()
	f.seq = _seq
	if PauseMenu.is_open:
		pass  # Menu open: stand still, so a menu click never swings.
	elif Lobby.bot_mode:
		_bot_input(f)
	else:
		f.move = Input.get_vector(&"move_left", &"move_right", &"move_forward", &"move_back")
		f.sprint = Input.is_action_pressed(&"sprint")
		f.barrage = Input.is_action_pressed(&"barrage")
		f.guard = Input.is_action_pressed(&"guard")
		f.breathe = Input.is_action_pressed(&"breathe")
		if Input.is_action_just_pressed(&"jump"):
			_jump_buffer = movement.input_buffer_time
		if Input.is_action_just_pressed(&"light_attack"):
			_light_buffer = combat.attack_buffer_time
		if Input.is_action_just_pressed(&"heavy_attack"):
			_heavy_buffer = combat.attack_buffer_time
		if Input.is_action_just_pressed(&"dash"):
			_dash_buffer = combat.attack_buffer_time
		if Input.is_action_just_pressed(&"grab"):
			_grab_buffer = combat.attack_buffer_time
		if Input.is_action_just_pressed(&"special"):
			_special_buffer = combat.attack_buffer_time
		if Input.is_action_just_pressed(&"kick"):
			_kick_buffer = combat.attack_buffer_time
	f.yaw = _camera_rig.yaw if _camera_rig != null else 0.0
	f.jump = _jump_buffer > 0.0
	f.light = _light_buffer > 0.0
	f.heavy = _heavy_buffer > 0.0
	f.dash = _dash_buffer > 0.0
	f.grab = _grab_buffer > 0.0
	f.special = _special_buffer > 0.0
	f.kick = _kick_buffer > 0.0
	_jump_buffer = maxf(0.0, _jump_buffer - delta)
	_light_buffer = maxf(0.0, _light_buffer - delta)
	_heavy_buffer = maxf(0.0, _heavy_buffer - delta)
	_dash_buffer = maxf(0.0, _dash_buffer - delta)
	_grab_buffer = maxf(0.0, _grab_buffer - delta)
	_special_buffer = maxf(0.0, _special_buffer - delta)
	_kick_buffer = maxf(0.0, _kick_buffer - delta)
	# Face the lock-on target, else the way we move, else keep the last facing.
	if lock_target != null and not is_instance_valid(lock_target):
		lock_target = null
	if lock_target != null:
		var to: Vector3 = lock_target.global_position - global_position
		if Vector2(to.x, to.z).length_squared() > 0.0001:
			_input_face = atan2(-to.x, -to.z)
	else:
		var dir: Vector3 = Basis(Vector3.UP, f.yaw) * Vector3(f.move.x, 0.0, f.move.y)
		if dir.length_squared() > 0.01:
			_input_face = atan2(-dir.x, -dir.z)
	f.face = _input_face
	return f


## --bot: locks on, closes in and throws a scripted mix of every move, so a headless
## host + client run exercises the whole fight loop. Deterministic per input number.
func _bot_input(f: NetCodec.InputFrame) -> void:
	if not is_instance_valid(lock_target) or lock_target.is_queued_for_deletion():
		lock_target = _find_opponent()
	if Lobby.bot_focus == "grab" and lock_target != null:
		_bot_grab_demo(f)
		return
	if Lobby.bot_focus == "donut" and lock_target != null:
		_bot_donut_demo(f)
		return
	var t: int = _seq
	if lock_target == null:
		f.move = Vector2(sin(t / 48.0), cos(t / 48.0))
		return
	var to: Vector3 = lock_target.global_position - global_position
	var cam_yaw: float = _camera_rig.yaw if _camera_rig != null else 0.0
	# Move toward the target when far, circle it when close (in camera space).
	var local: Vector3 = Basis(Vector3.UP, -cam_yaw) * Vector3(to.x, 0.0, to.z)
	var toward := Vector2(local.x, local.z).normalized()
	if Vector2(to.x, to.z).length() > 1.8:
		f.move = toward
		f.sprint = Vector2(to.x, to.z).length() > 5.0
	else:
		f.move = Vector2(-toward.y, toward.x) * (0.3 if (t / 120) % 2 == 0 else -0.3)
	var beat: int = (t + peer_id * 37) % 240
	var cycle: int = (t + peer_id * 37) / 240
	# Odd cycles step in close before beat 60's grab.
	if beat >= 40 and beat < 60 and cycle % 2 == 1:
		f.move = toward
	if beat == 10 or beat == 22 or beat == 34:
		_light_buffer = movement.input_buffer_time
	elif beat == 64 and cycle % 2 == 0:
		# Kicks on even cycles (no grab then): front, low and round kicks in turn (the stick
		# is set below). The heavy at 80 waits for the kick to end.
		_kick_buffer = movement.input_buffer_time
	elif beat == 80:
		_heavy_buffer = movement.input_buffer_time
	elif beat == 60 and cycle % 2 == 1 and Vector2(to.x, to.z).length() < 1.3:
		_grab_buffer = movement.input_buffer_time
	elif beat == 100 and cycle % 2 == 1 and Vector2(to.x, to.z).length() < 1.8:
		_special_buffer = movement.input_buffer_time
	elif beat == 200:
		_dash_buffer = movement.input_buffer_time
	elif beat == 204:
		# Buffered into the dash: comes out as the dash jab or dash knee.
		if cycle % 2 == 0:
			_light_buffer = movement.input_buffer_time
		else:
			_heavy_buffer = movement.input_buffer_time
	# Kick direction while the press waits: back (low kick), forward (round kick) or none
	# (front kick), in turn over the kicking cycles.
	if beat >= 64 and beat < 68 and cycle % 2 == 0:
		match cycle % 6:
			2:
				f.move = Vector2(0.0, 1.0)
			4:
				f.move = Vector2(0.0, -1.0)
			_:
				f.move = Vector2.ZERO
	f.guard = beat >= 120 and beat < 150
	f.barrage = beat >= 160 and beat < 190 and cycle % 2 == 1
	# Every other cycle: breathe instead of barraging, let go (the meter banks), then
	# step in and spend it with a plain jab or heavy.
	f.breathe = beat >= 150 and beat < 215 and cycle % 2 == 0
	if f.breathe and beat < 190:
		f.move = -toward  # back off to breathe, then step in to spend it
	if beat == 236 and cycle % 2 == 0:
		if (cycle / 2) % 2 == 0:
			_light_buffer = movement.input_buffer_time
		else:
			_heavy_buffer = movement.input_buffer_time
	if t % 150 == 0:
		_jump_buffer = movement.input_buffer_time
	_bot_react(f, Vector2(to.x, to.z).length(), cycle, Vector2(-toward.y, toward.x))


## --bot-focus=donut: the host walks in and throws Donut whenever it's ready; the client
## stands guarding (Donut goes through a guard).
func _bot_donut_demo(f: NetCodec.InputFrame) -> void:
	f.guard = not multiplayer.is_server()
	if not multiplayer.is_server():
		return
	var to: Vector3 = lock_target.global_position - global_position
	var cam_yaw: float = _camera_rig.yaw if _camera_rig != null else 0.0
	# --film-donut: first walk out to the open middle of the arena (a chasing dummy
	# follows), so the close camera behind the victim isn't in a wall.
	if (Lobby.film_donut or Lobby.film_side) and _seq < 150 and Vector2(global_position.x, global_position.z).length() > 1.0:
		var centre: Vector3 = Basis(Vector3.UP, -cam_yaw) * Vector3(-global_position.x, 0.0, -global_position.z)
		f.move = Vector2(centre.x, centre.z).normalized()
		return
	var local: Vector3 = Basis(Vector3.UP, -cam_yaw) * Vector3(to.x, 0.0, to.z)
	var d: float = Vector2(to.x, to.z).length()
	if d > 1.5 and fight.action == A.NONE:
		f.move = Vector2(local.x, local.z).normalized()
	elif fight.action == A.NONE and fight.special_cd == 0:
		_special_buffer = movement.input_buffer_time


## --bot-focus=grab: a staged grab demo. The host walks in and grabs every 3 s; the
## client blocks, and in turn lets the grab land, breaks it, or jabs into its startup.
func _bot_grab_demo(f: NetCodec.InputFrame) -> void:
	var to: Vector3 = lock_target.global_position - global_position
	var cam_yaw: float = _camera_rig.yaw if _camera_rig != null else 0.0
	var local: Vector3 = Basis(Vector3.UP, -cam_yaw) * Vector3(to.x, 0.0, to.z)
	var dist: float = Vector2(to.x, to.z).length()
	var beat: int = _seq % 180
	if peer_id == 1:
		if fight.action == A.GRAB and fight.serial != _demo_serial:
			_demo_serial = fight.serial
			_demo_count += 1
		# Every third grab is thrown from too far: a whiff, punished.
		var stop_at: float = 1.8 if _demo_count % 3 == 2 else 1.05
		if dist > stop_at and beat < 120:
			f.move = Vector2(local.x, local.z).normalized() * 0.6
		if beat == 120:
			_grab_buffer = movement.input_buffer_time
		return
	var their: FighterState = lock_target.display_fight
	if their.action == A.GRAB and their.serial != _demo_serial:
		_demo_serial = their.serial
		_demo_count += 1
	f.guard = fight.action != A.GRABBED
	match _demo_count % 3:
		1:
			if fight.action == A.GRABBED and fight.frame >= 2 and fight.serial != _demo_broke:
				_demo_broke = fight.serial
				_grab_buffer = movement.input_buffer_time
		2:
			# The grab whiffs from too far: step in and jab its recovery.
			if their.action == A.GRAB:
				f.guard = false
				f.move = Vector2(local.x, local.z).normalized()
			if their.action == A.GRAB and their.serial != _demo_broke:
				_demo_broke = their.serial
				_light_buffer = movement.input_buffer_time


## --bot: answers what the opponent does, so bot runs show the timing mechanics. Meets a
## barrage with its own (a clash) and mashes in it; takes turns answering an attack about
## to land with a perfect guard, a last-moment dash, or nothing. Every other barrage is
## dashed through instead, and a perfect dash is punished with a dash attack.
## `side`: the stick direction that dashes sideways around the opponent.
func _bot_react(f: NetCodec.InputFrame, distance: float, cycle: int, side: Vector2) -> void:
	var their: FighterState = lock_target.display_fight
	# Breaks every other grab it's caught in.
	if fight.action == A.GRABBED and fight.frame == 6 and cycle % 2 == 0:
		_grab_buffer = movement.input_buffer_time
	if fight.action == A.CLASH:
		f.guard = false
		# Mashing speeds alternate between clashes, so either side can win.
		var every: int = 6 if (peer_id == 1) == ((_seq / 600) % 2 == 0) else 8
		f.barrage = _seq % every < every / 2
		return
	# Our perfect dash ended their move: punish with a dash attack.
	if their.action == A.STAGGERED and (fight.action == A.DASH or fight.dash_grace > 0):
		_light_buffer = movement.input_buffer_time
	if their.is_barrage() and their.serial != _bot_answered and distance < combat.clash_distance + 0.3:
		# Every other barrage gets a sideways perfect dash (just before its first hit)
		# instead of a clash.
		var bm: MoveData = FighterSim.move_of(their, combat)
		if _bot_answers % 2 == 0 or bm.startup - their.frame <= 4:
			_bot_answered = their.serial
			_bot_dash_out = _bot_answers % 2 == 1
			_bot_answers += 1
		if _bot_dash_out and _bot_answered == their.serial:
			_dash_buffer = movement.input_buffer_time
			f.move = side
			return
	if their.is_barrage() and not _bot_dash_out and distance < combat.clash_distance + 0.3 and fight.barrage_cd == 0:
		f.barrage = true
		f.guard = false
		f.breathe = false
		return
	var m: MoveData = FighterSim.move_of(their, combat)
	if m != null and not their.is_barrage() and m.startup - their.frame == 4 and their.serial != _bot_answered:
		_bot_answered = their.serial
		match _bot_answers % 3:
			0:
				_bot_guard_ticks = 24
			1:
				_dash_buffer = movement.input_buffer_time
				f.move = side
		_bot_answers += 1
	if _bot_guard_ticks > 0:
		_bot_guard_ticks -= 1
		f.guard = true
		f.barrage = false
		f.breathe = false


func _use_buffers(r: FighterSim.StepResult) -> void:
	if r.jumped:
		_jump_buffer = 0.0
	if r.used_light:
		_light_buffer = 0.0
	if r.used_heavy:
		_heavy_buffer = 0.0
	if r.used_dash:
		_dash_buffer = 0.0
	if r.used_grab:
		_grab_buffer = 0.0
	if r.used_special:
		_special_buffer = 0.0
	if r.used_kick:
		_kick_buffer = 0.0


# --- Lock-on ---------------------------------------------------------------------

func _update_lock_on() -> void:
	# A freed target compares equal to null in Godot 4, so check validity directly.
	if not is_instance_valid(lock_target) or lock_target.is_queued_for_deletion():
		lock_target = null
	if not Lobby.bot_mode and not PauseMenu.is_open and Input.is_action_just_pressed(&"lock_on"):
		lock_target = null if lock_target != null else _find_opponent()
	if _camera_rig != null:
		_camera_rig.lock_target = lock_target


## The nearest other player, or null.
func _find_opponent(skip_dummy: bool = false) -> Player:
	var best: Player = null
	var best_d: float = INF
	for sibling: Node in get_parent().get_children():
		var p := sibling as Player
		if p == null or p == self or p.is_queued_for_deletion() or (skip_dummy and p.is_dummy()):
			continue
		var d: float = p.global_position.distance_squared_to(global_position)
		if d < best_d:
			best_d = d
			best = p
	return best


# --- Host ----------------------------------------------------------------------

func _server_tick(delta: float) -> void:
	var used: int = 0
	if brain != null:
		var target: Player = _find_opponent(brain.ignores_dummy())
		var seen: FighterBrain.Body = null
		if target != null:
			seen = FighterBrain.Body.new(target.fight, target.global_position, target.facing_yaw())
		var df: NetCodec.InputFrame = brain.think(FighterBrain.Body.new(fight, global_position, facing_yaw()), seen, combat)
		_seq += 1
		df.seq = _seq
		var dr: FighterSim.StepResult = _simulate(df)
		brain.used(dr)
		_last_processed_seq = df.seq
		_server_after_step(dr)
		used = 1
	elif is_local():
		var own: NetCodec.InputFrame = _gather_input(delta)
		var r: FighterSim.StepResult = _simulate(own)
		_use_buffers(r)
		_last_processed_seq = own.seq
		_server_after_step(r)
		used = 1
	else:
		# Catch up if the client's inputs piled up (e.g. after a lag spike).
		while _server_queue.size() > net.max_input_backlog:
			_process_client_input(_server_queue.pop_front())
			used += 1
		# Simulate each client input exactly once, in order, so the host matches the client's
		# prediction. If no input arrived this tick, the player waits for it instead of guessing.
		if not _server_queue.is_empty():
			_process_client_input(_server_queue.pop_front())
			used += 1
	if global_position.y < movement.fall_respawn_y:
		global_position = spawn_position
		velocity = Vector3.ZERO
		_grounded = false
	_history.append([Engine.get_physics_frames(), global_position])
	if _history.size() > HISTORY_SIZE:
		_history.pop_front()
	Lobby.netlog.host_state(peer_id, global_position, velocity, _facing_yaw, fight, _last_processed_seq, used, _server_queue.size())
	_broadcast_state()


func _process_client_input(f: NetCodec.InputFrame) -> void:
	var r: FighterSim.StepResult = _simulate(f)
	_last_processed_seq = f.seq
	_server_after_step(r)


func _server_after_step(r: FighterSim.StepResult) -> void:
	var arena := _arena()
	if arena == null:
		return
	if r.broke_free:
		arena.break_throw(self)
	arena.check_hold(self)
	if r.hit_move != null:
		arena.resolve_hit(self, r.hit_move)


## Host: where this player stood `seconds` ago (lag compensation), from the history.
func position_at(seconds: float) -> Vector3:
	if seconds <= 0.0 or _history.is_empty():
		return global_position
	var frame: int = Engine.get_physics_frames() - roundi(seconds * FighterSim.TICK_RATE)
	for i: int in range(_history.size() - 1, -1, -1):
		if int(_history[i][0]) <= frame:
			return _history[i][1]
	return _history[0][1]


## Host: a hit landed on this player. Pushes it away from `from` (blocked hits push less).
func apply_knockback(from: Vector3, m: MoveData, blocked: bool) -> void:
	var away := Vector3(global_position.x - from.x, 0.0, global_position.z - from.z)
	if away.length_squared() < 0.0001:
		away = Basis(Vector3.UP, _facing_yaw) * Vector3.BACK
	var push: Vector3 = FighterSim.knockback_push(away, m, blocked, combat)
	velocity.x = push.x
	velocity.z = push.z
	if not blocked and m.knockback_up > 0.0:
		velocity.y = m.knockback_up
		_grounded = false


## Host: turn to face `point` (a caught fighter faces its thrower). Sent with the state.
func face_toward(point: Vector3) -> void:
	var to := Vector3(point.x - global_position.x, 0.0, point.z - global_position.z)
	if to.length_squared() > 0.0001:
		_facing_yaw = atan2(-to.x, -to.z)


## Host: slide toward `point`, stopping `distance` metres from it (knockback friction
## brings the slide to rest there). Used to pull a caught fighter into the hold.
func pull_toward(point: Vector3, distance: float) -> void:
	var to := Vector3(point.x - global_position.x, 0.0, point.z - global_position.z)
	var gap: float = to.length() - distance
	if gap <= 0.0:
		return
	var speed: float = sqrt(2.0 * combat.knockback_friction * gap)
	velocity.x = to.normalized().x * speed
	velocity.z = to.normalized().z * speed


## Every peer, when a new round starts: point the camera back down the arena.
func face_spawn_direction() -> void:
	_input_face = spawn_face
	if _camera_rig != null:
		_camera_rig.yaw = spawn_face


## Host: back to the spawn for a new round.
## The drawn body (feet origin): where the player looks to be, which can trail the
## simulated position during hitstop holds, corrections and the knockout hop.
func body() -> Node3D:
	return _visual


func reset_for_round() -> void:
	FighterSim.reset(fight, combat)
	global_position = spawn_position
	_facing_yaw = spawn_face
	velocity = Vector3.ZERO
	_grounded = false
	_history.clear()


func _arena() -> Arena:
	return get_parent().get_parent() as Arena


func _broadcast_state() -> void:
	var arena := _arena()
	if arena == null:
		return
	var packed: Array = fight.pack()
	for peer: int in arena.ready_peers:
		if peer != 1:
			Lobby.send(self, peer, &"_client_state", [_last_processed_seq, global_position, velocity, _grounded, _facing_yaw, packed])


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
		_reconcile(state)
	var f: NetCodec.InputFrame = _gather_input(delta)
	var r: FighterSim.StepResult = _simulate(f)
	_use_buffers(r)
	if r.hit_move != null:
		_predict_impact(r.hit_move)
	f.predicted_position = global_position
	f.predicted_fight = fight.copy()
	Lobby.netlog.predicted(f, global_position, fight)
	_pending.append(f)
	if _pending.size() > net.max_pending_inputs:
		_pending.pop_front()
	var recent: Array = []
	for i: int in range(maxi(0, _pending.size() - net.input_redundancy), _pending.size()):
		recent.append(NetCodec.pack_input(_pending[i]))
	Lobby.send(self, 1, &"_server_input", [recent])


@rpc("authority", "call_remote", "unreliable_ordered")
func _client_state(ack_seq: int, pos: Vector3, vel: Vector3, grounded: bool, facing: float, packed_fight: Array) -> void:
	var host_fight: FighterState = FighterState.unpack(packed_fight)
	if host_fight == null:
		return
	if is_local():
		if _latest_state.is_empty() or ack_seq >= int(_latest_state["ack"]):
			_latest_state = {"ack": ack_seq, "pos": pos, "vel": vel, "grounded": grounded, "facing": facing, "fight": host_fight}
	else:
		fight = host_fight
		Lobby.netlog.remote_view(peer_id, ack_seq, pos, host_fight)
		_snapshots.append({"t": Time.get_ticks_usec() / 1_000_000.0, "pos": pos, "facing": facing, "fight": host_fight})
		if _snapshots.size() > MAX_SNAPSHOTS:
			_snapshots.pop_front()


func _reconcile(state: Dictionary) -> void:
	var ack_seq: int = state["ack"]
	var pos: Vector3 = state["pos"]
	var host_fight: FighterState = state["fight"]
	_stats_states += 1
	# Health is the host's alone.
	fight.hp = host_fight.hp
	# Find what we predicted for the input the host just confirmed, and drop confirmed inputs.
	var acked: NetCodec.InputFrame = null
	while not _pending.is_empty() and _pending[0].seq <= ack_seq:
		acked = _pending.pop_front()
	# If our prediction for that input matches the host, keep predicting untouched. Rewinding and
	# replaying anyway adds its own small errors, because CharacterBody3D keeps hidden floor state
	# that a rewind can't restore.
	if acked != null and acked.seq == ack_seq and acked.predicted_position.distance_to(pos) <= net.reconcile_tolerance \
			and host_fight.same_as(acked.predicted_fight):
		return
	var predicted: Vector3 = global_position
	global_position = pos
	velocity = state["vel"]
	_grounded = state["grounded"]
	_facing_yaw = state["facing"]
	fight.copy_from(host_fight)
	for f: NetCodec.InputFrame in _pending:
		_simulate(f)
		f.predicted_position = global_position
		f.predicted_fight = fight.copy()
	var error: Vector3 = predicted - global_position
	var error_len: float = error.length()
	var exact: bool = acked != null and acked.seq == ack_seq
	Lobby.netlog.correction(ack_seq, _pending.size(), acked.predicted_position if exact else Vector3.ZERO, pos, error,
		acked.predicted_fight if exact else null, host_fight)
	if error_len > net.snap_distance:
		_visual_offset = Vector3.ZERO
	else:
		_visual_offset += error
	if Lobby.net_debug and error_len > 0.05:
		var other_distance: float = -1.0
		for sibling: Node in get_parent().get_children():
			if sibling != self and sibling is Node3D:
				other_distance = global_position.distance_to((sibling as Node3D).global_position)
		print("[net-debug] ack %d, %d inputs replayed, error %s, host pos %s, host action %d, distance to other player %.2f m" % [
			ack_seq, _pending.size(), error, pos, host_fight.action, other_distance])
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
		display_fight = newest["fight"]
		return
	for i: int in range(_snapshots.size() - 1, 0, -1):
		var a: Dictionary = _snapshots[i - 1]
		var b: Dictionary = _snapshots[i]
		if float(a["t"]) <= render_t:
			var span: float = maxf(0.0001, float(b["t"]) - float(a["t"]))
			var w: float = clampf((render_t - float(a["t"])) / span, 0.0, 1.0)
			global_position = (a["pos"] as Vector3).lerp(b["pos"], w)
			_facing_yaw = lerp_angle(float(a["facing"]), float(b["facing"]), w)
			display_fight = a["fight"]
			return
	global_position = _snapshots[0]["pos"]
	display_fight = _snapshots[0]["fight"]


# --- Animation and hit effects --------------------------------------------------

## Drives the rig from the fight state being drawn: each new move starts its animation
## once (by serial), guard and knockdown follow the state, walk/run follow speed.
func _animate(delta: float) -> void:
	var s: FighterState = display_fight
	var moved: Vector3 = global_position - _last_draw_pos
	_last_draw_pos = global_position
	if delta > 0.0:
		var speed: float = Vector2(moved.x, moved.z).length() / delta
		_remote_speed = lerpf(_remote_speed, minf(speed, 20.0), 1.0 - exp(-12.0 * delta))
		var flat := Vector3(moved.x, 0.0, moved.z) / delta
		_draw_vel = _draw_vel.lerp(flat.limit_length(20.0), 1.0 - exp(-12.0 * delta))
		# In the air from the drawn height change, so it works for every peer: rising or
		# falling fast is airborne; coming to rest after a fall is a landing.
		var vy: float = moved.y / delta
		if not _draw_air and absf(vy) > 1.0:
			_draw_air = true
		elif _draw_air and absf(vy) < 0.3 and _draw_vy < -0.5:
			_draw_air = false
		_draw_vy = vy
	# Serial and action together: after a rewind the same serial can name another action.
	if s.serial != _anim_serial or s.action != _anim_action:
		_anim_serial = s.serial
		_start_animation(s)
	elif not s.is_barrage() and (_anim_action == A.BARRAGE or _anim_action == A.DASH_BARRAGE):
		_animator.stop_barrage()
	if _anim_action == A.CLASH and s.action != A.CLASH:
		_anim_call(&"set_clash", [false])
	_anim_action = s.action
	if s.action == A.GRAB or s.action == A.THROWING or s.action == A.GRABBED \
			or s.action == A.DONUT or s.action == A.DONUT_HOLD or s.action == A.IMPALED:
		# Donut's hold is keyed on drawn frames: the impale's and the rip's freezes held.
		var held: bool = s.action == A.DONUT_HOLD or s.action == A.IMPALED
		_anim_call(&"sync_track", [combat.donut_draw_frame(float(s.frame)) if held else float(s.frame)])
	_update_impale_springs(s)
	# Slow time slows the drawn body with the fight (both fighters at once).
	if &"time_scale" in _animator:
		_animator.set(&"time_scale", FighterSim.time_rate(s, combat))
	_animator.set_guard(s.is_guarding())
	_hamon_fx.set_state(s.action == A.BREATHE, s.hamon_fraction(combat.max_hamon),
		s.hamon >= CombatTuning.hamon_units(combat.hamon_strike_cost),
		s.hamon >= CombatTuning.hamon_units(combat.hamon_special_cost))
	# Stunned or knocked: no walk cycle, the feet skid with the knockback.
	_animator.set_stunned(s.action == A.KO or s.action == A.GUARD_BROKEN or s.is_stunned())
	# The animator gets the real direction of travel (strafe, backpedal) and plants the
	# feet itself, except lying knocked out (the body is turned on its back).
	var down: bool = s.action == A.KO or _lying_down(s)
	_animator.plant_feet = not down
	_animator.set_world_velocity(Vector3.ZERO if down else _draw_vel)
	_animator.set_airborne(_draw_air, _draw_vy)
	_update_look(s)
	# A knockout or a knockdown lays the body down on its back; a knockdown flies back
	# leaning away first, falls flat when it lands, and stands back up over its last
	# knockdown_rise_frames.
	var lie: float = PI * 0.5 if down else 0.0
	if s.action != A.KNOCKDOWN:
		_kd_flew = false
	elif _draw_air:
		_kd_flew = true
	if down and s.action == A.KNOCKDOWN and (_draw_air or not _kd_flew) and s.frame < KNOCKDOWN_FALL_BY:
		lie = deg_to_rad(_animator.tuning.knockdown_fly_lean)
	_visual.rotation.x = lerpf(_visual.rotation.x, lie, 1.0 - exp(-8.0 * delta))


## A knockdown falls flat once it lands from its flight, or by this frame if it never
## leaves the ground (knocked into a wall).
const KNOCKDOWN_FALL_BY: int = 40
var _kd_flew: bool = false
## Donut's victim: flung by the rip (until the knockdown ends), landed yet, bounce clock.
var _donut_flung: bool = false
var _donut_landed: bool = false
var _bounce_t: float = -1.0
## Impaled: pinned to the fist yet this time, and the body's turn when the arm tore out.
var _impale_pinned: bool = false
var _torn_turn: Vector3 = Vector3.ZERO


## Knocked down and not yet getting up.
func _lying_down(s: FighterState) -> bool:
	return s.action == A.KNOCKDOWN and s.frame < s.stun - combat.knockdown_rise_frames


## Caught in a grab, the drawn body hangs from the thrower's grabbing hand: it is moved
## (drawing only, every peer alike) so its collar sits in that hand, which makes the grip
## land wherever the two stand. Eases in over the catch and back out after.
func _pin_to_thrower(delta: float) -> void:
	var thrower: Player = null
	var impaled: bool = display_fight.action == A.IMPALED
	if display_fight.action == A.GRABBED or impaled:
		var holding: FighterState.Action = A.DONUT_HOLD if impaled else A.THROWING
		var best: float = INF
		for sibling: Node in get_parent().get_children():
			var p := sibling as Player
			if p == null or p == self or p.display_fight == null or p.display_fight.action != holding:
				continue
			var d: float = p.global_position.distance_squared_to(global_position)
			if d < best:
				best = d
				thrower = p
	# Donut's rip tears the fist back out: from then on the body stays where it hangs
	# while the arm slides out of it (following the arm would drag it back through the
	# attacker), until the rip flings it and it eases back to where it really is.
	var torn: bool = thrower != null and impaled and _donut_frame(thrower) >= float(_animator.tuning.impale_release_frame)
	if torn:
		thrower = null
	if torn and _pin_w > 0.0:
		_visual.position += _pin_offset * _pin_w
		_visual.rotation.y = _torn_turn.y
		_visual.rotation.x = _torn_turn.x
		return
	_pin_w = move_toward(_pin_w, 1.0 if thrower != null else 0.0, delta * (_animator.tuning.pin_in_rate if thrower != null else _animator.tuning.pin_out_rate))
	if thrower != null and impaled:
		var first: bool = not _impale_pinned
		_impale_pinned = true
		if first:
			# On at once: the fist meets the hole on the catch frame, so the pin's first
			# correction is the spacing error (keep it under 5 cm, see --film-donut).
			_pin_w = 1.0
		_align_to_arm(thrower)
		_pin_offset = _impale_offset(thrower)
		_torn_turn = _visual.rotation
		if first:
			var fwd: Vector3 = Basis(Vector3.UP, thrower.facing_yaw()) * Vector3.FORWARD
			print("[donut-pin] %s caught: the pin moves the body %.1f cm (toward the attacker %.1f, up %.1f, side %.1f)" % [display_name,
				_pin_offset.length() * 100.0, -_pin_offset.dot(fwd) * 100.0, _pin_offset.y * 100.0, _pin_offset.dot(fwd.cross(Vector3.UP)) * 100.0])
			var hand_n: Node3D = thrower._animator.rig.get("hand_r", null) as Node3D
			var head_p: Node3D = _model.get_part("head")
			var torso_p: Node3D = _model.get_part("torso")
			if hand_n != null and head_p != null and torso_p != null:
				var feet_y: float = _visual.global_position.y
				print("[contact] donut_impale tagged %s: fist at %.2f m (victim neck %.2f, waist %.2f)" % [combat.donut_impale.zone_for_hit(0),
					hand_n.global_position.y - feet_y, head_p.global_position.y - feet_y, torso_p.global_position.y - feet_y])
	elif thrower != null:
		var hand: Node3D = thrower._animator.rig.get("hand_l", null) as Node3D
		var forearm: Node3D = thrower._animator.rig.get("forearm_l", null) as Node3D
		var head: Node3D = _animator.rig.get("head", null) as Node3D
		if hand != null and forearm != null and head != null and is_instance_valid(hand) and is_instance_valid(forearm) \
				and is_instance_valid(head):
			var grip: Vector3 = hand.global_position + (hand.global_position - forearm.global_position).normalized() * _animator.tuning.pin_grip_reach
			var fwd: Vector3 = -_visual.global_transform.basis.z
			# The collar, relative to the drawn body's origin (unaffected by moving it).
			var collar: Vector3 = head.global_position - _visual.global_position + fwd * _animator.tuning.pin_collar_forward - Vector3.UP * _animator.tuning.pin_collar_drop
			_pin_offset = grip - global_position - _visual.position - collar
	if not impaled:
		_impale_pinned = false
	if _pin_w <= 0.0:
		_pin_offset = Vector3.ZERO
	_visual.position += _pin_offset * _pin_w
	if Lobby.film_donut and thrower != null and impaled:
		_report_impale(thrower)


## Impaled on Donut: turns the drawn body so the hole runs along the attacker's punching
## forearm, so the fist comes out of the middle of the back instead of off to one side
## or up by the shoulder. Turned fully round the vertical, tilted back or forward only
## up to impale_max_tilt (more would lay the body down). Eased in and out with the pin.
func _align_to_arm(attacker: Player) -> void:
	var hand: Node3D = attacker._animator.rig.get("hand_r", null) as Node3D
	var forearm: Node3D = attacker._animator.rig.get("forearm_r", null) as Node3D
	var anchor: Array = _model.hole_anchor(combat.donut_hole_height)
	if hand == null or forearm == null or not is_instance_valid(hand) or not is_instance_valid(forearm) or anchor.is_empty():
		return
	var along: Vector3 = (hand.global_position - forearm.global_position).normalized()
	# The hole's front-to-back line on the posed chest, and the turn that lays it on the arm.
	var hole_back: Vector3 = ((anchor[0] as Node3D).global_basis.z).normalized()
	if along.length_squared() < 0.5 or hole_back.length_squared() < 0.5:
		return
	var turn := Quaternion(hole_back, along)
	var goal: Basis = Basis(turn) * _visual.global_basis.orthonormalized()
	var parent_basis: Basis = (_visual.get_parent() as Node3D).global_basis.orthonormalized()
	var euler: Vector3 = (parent_basis.inverse() * goal).get_euler()
	var tilt: float = deg_to_rad(_animator.tuning.impale_max_tilt)
	_visual.rotation.y = lerp_angle(_visual.rotation.y, euler.y, _pin_w)
	_visual.rotation.x = lerpf(_visual.rotation.x, clampf(euler.x, -tilt, tilt), _pin_w)


## Dev (--film-donut): how far the fist is from the hole's line (cm, should be ~0), the
## angle between arm and hole, and the two heads' and chests' gaps, every 4 frames.
func _report_impale(attacker: Player) -> void:
	if Engine.get_process_frames() % 2 != 0:
		return
	var hand: Node3D = attacker._animator.rig.get("hand_r", null) as Node3D
	var forearm: Node3D = attacker._animator.rig.get("forearm_r", null) as Node3D
	var anchor: Array = _model.hole_anchor(combat.donut_hole_height)
	if hand == null or forearm == null or anchor.is_empty():
		return
	var _hole: Vector3 = (anchor[0] as Node3D).global_transform * (anchor[1] as Vector3)
	var axis: Vector3 = (anchor[0] as Node3D).global_basis.z.normalized()
	var off: Vector3 = hand.global_position - _hole
	var miss: float = (off - axis * off.dot(axis)).length()
	var along: Vector3 = (hand.global_position - forearm.global_position).normalized()
	var gap := func(part: String) -> float:
		var a: Node3D = attacker._animator.rig.get(part, null) as Node3D
		var b: Node3D = _animator.rig.get(part, null) as Node3D
		if a == null or b == null:
			return -1.0
		var ma := a.get_node_or_null(^"Mesh") as MeshInstance3D
		var mb := b.get_node_or_null(^"Mesh") as MeshInstance3D
		if ma == null or mb == null or ma.mesh == null or mb.mesh == null:
			return a.global_position.distance_to(b.global_position)
		return (ma.global_transform * ma.mesh.get_aabb().get_center()).distance_to(mb.global_transform * mb.mesh.get_aabb().get_center())
	var touch: Dictionary = {}
	var ahead: float = (_visual.global_position - attacker.global_position).dot(Basis(Vector3.UP, attacker.facing_yaw()) * Vector3.FORWARD)
	var fwd: Vector3 = Basis(Vector3.UP, attacker.facing_yaw()) * Vector3.FORWARD
	var hole_w: Vector3 = (anchor[0] as Node3D).global_transform * (anchor[1] as Vector3)
	print("[donut-side] attacker frame %d, ahead of attacker: victim root %.2f, drawn feet %.2f, hole %.2f, hand %.2f, attacker drawn %.2f" % [attacker.display_fight.frame,
		(global_position - attacker.global_position).dot(fwd), ahead, (hole_w - attacker.global_position).dot(fwd), (hand.global_position - attacker.global_position).dot(fwd),
		(attacker._visual.global_position - attacker.global_position).dot(fwd)])
	var right: Vector3 = fwd.cross(Vector3.UP)
	var sh: Node3D = attacker._animator.rig.get("arm_r", null) as Node3D
	print("[donut-side]   hand right %.2f up %.2f; shoulder ahead %.2f right %.2f up %.2f; arm dir %s" % [(hand.global_position - attacker.global_position).dot(right), hand.global_position.y - attacker.global_position.y,
		(sh.global_position - attacker.global_position).dot(fwd), (sh.global_position - attacker.global_position).dot(right), sh.global_position.y - attacker.global_position.y,
		Vector3((hand.global_position - sh.global_position).dot(right), hand.global_position.y - sh.global_position.y, (hand.global_position - sh.global_position).dot(fwd)).snappedf(0.01)])
	print("[donut-check] f=%d fist off hole line %.1f cm, out the back %.1f cm, arm vs hole %.0f deg, heads %.2f m, chests %.2f m, body turn %.0f/%.0f/%.0f deg, overlap %s" % [
		Engine.get_process_frames(), miss * 100.0, off.dot(axis) * 100.0, rad_to_deg(along.angle_to(axis)), gap.call("head"), gap.call("torso"), rad_to_deg(_visual.rotation.x), rad_to_deg(angle_difference(_facing_yaw, _visual.rotation.y)), rad_to_deg(_visual.rotation.z), touch])


## Dev: surface points of the attacker (not its punching arm) that sit within 3 cm of
## this body's surface, counted per pair of parts. A rough clipping measure.
func _overlap_with(attacker: Player) -> Dictionary:
	var cell: float = 0.03
	var grid: Dictionary = {}
	for m: MeshInstance3D in _part_meshes(self):
		var xf: Transform3D = m.global_transform
		var faces: PackedVector3Array = m.mesh.get_faces()
		for i: int in range(0, faces.size(), 3):
			var p: Vector3 = xf * faces[i]
			grid[Vector3i((p / cell).floor())] = String(m.get_parent().name)
	var out: Dictionary = {}
	for m: MeshInstance3D in _part_meshes(attacker):
		var part: String = String(m.get_parent().name)
		if part in ["ArmR", "ForearmR", "HandR"]:
			continue
		var xf: Transform3D = m.global_transform
		var faces: PackedVector3Array = m.mesh.get_faces()
		for i: int in range(0, faces.size(), 3):
			var k := Vector3i(((xf * faces[i]) / cell).floor())
			if grid.has(k):
				var key: String = "%s>%s" % [part, grid[k]]
				out[key] = int(out.get(key, 0)) + 1
	return out


static func _part_meshes(p: Player) -> Array[MeshInstance3D]:
	var list: Array[MeshInstance3D] = []
	for n: Node in p._model.find_children("Mesh", "MeshInstance3D", true, false):
		var m := n as MeshInstance3D
		if m.mesh != null and m.is_visible_in_tree():
			list.append(m)
	return list


## The blood dripping from a Donut hole (until the round ends).
var _drip: CPUParticles3D = null


## Impaled on Donut: the drawn body is moved so the hole's height sits on the attacker's
## punching forearm, a little short of the fist, which then comes out of the back.
## Without a rig (placeholder), the hole goes to the fist's height in front of them.
func _impale_offset(attacker: Player) -> Vector3:
	var hand: Node3D = attacker._animator.rig.get("hand_r", null) as Node3D
	var forearm: Node3D = attacker._animator.rig.get("forearm_r", null) as Node3D
	# The hole's real spot on the posed body (the chest part carries it), else a guess
	# from the feet for a model without voxels.
	var hole: Vector3 = _model.hole_world_position(combat.donut_hole_height)
	if hole == Vector3.INF:
		hole = global_position + _visual.position + Vector3.UP * donut_hole_height_m()
	if hand == null or forearm == null or not is_instance_valid(hand) or not is_instance_valid(forearm):
		var fwd: Vector3 = Basis(Vector3.UP, attacker.facing_yaw()) * Vector3.FORWARD
		var at: Vector3 = attacker.global_position + fwd * combat.donut_hold_distance + Vector3.UP * donut_hole_height_m()
		return at - hole
	# The fist's middle sits impale_fist_out past the hole's middle along the forearm, so
	# the forearm fills the hole and the fist comes out of the back.
	var along: Vector3 = (hand.global_position - forearm.global_position).normalized()
	var through: Vector3 = hand.global_position - along * (_animator.tuning.impale_fist_out - _impale_knock(attacker))
	return through - hole


## Donut's attacker: its drawn hold frame (the freezes held), as its tracks are keyed.
func _donut_frame(attacker: Player) -> float:
	return combat.donut_draw_frame(float(attacker.display_fight.frame))


## How far (metres) the impale has knocked the body out along the arm: most of
## impale_knock already on the contact frame (so the freeze holds the shove), peaking
## impale_knock_peak frames on, then easing back onto the fist.
func _impale_knock(attacker: Player) -> float:
	var t: float = _donut_frame(attacker) - float(combat.donut_impale_frame)
	if t < 0.0:
		return 0.0
	var k: float = (t + 1.5) / maxf(_animator.tuning.impale_knock_peak, 0.1)
	return _animator.tuning.impale_knock * k * exp(1.0 - k)


## Donut's victim: which way its limb springs run (drawing only, see RigAnimator).
func _update_impale_springs(s: FighterState) -> void:
	if not _animator.has_method(&"set_impale_springs"):
		return
	if Lobby.film_side or Lobby.film_donut:
		_film_marks(s)
	if s.action == A.IMPALED:
		_donut_flung = true
		_donut_landed = false
		_animator.set_impale_springs(RigAnimator.Springs.HANG)
		return
	if s.action != A.KNOCKDOWN or not _donut_flung or not _lying_down(s):
		_donut_flung = s.action == A.KNOCKDOWN and _donut_flung
		_animator.set_impale_springs(RigAnimator.Springs.OFF)
		return
	if _kd_flew and not _draw_air and not _donut_landed:
		_donut_landed = true
		_bounce_t = 0.0
	_animator.set_impale_springs(RigAnimator.Springs.GROUND if _donut_landed else RigAnimator.Springs.FLUNG)


## Dev (--record-side, --film-donut): prints the movie frame of each Donut beat on the victim, for
## turning a recording into a labelled storyboard.
var _film_last: String = ""
func _film_marks(s: FighterState) -> void:
	var label: String = ""
	if s.action == A.IMPALED:
		var f: float = combat.donut_draw_frame(float(s.frame))
		label = "catch" if s.frame == 0 else ("contact: impale freeze" if f <= 1.0 else ("through" if f < 17.0 else ("hanging" if f < float(_animator.tuning.impale_release_frame) else "arm tears out")))
	elif s.action == A.KNOCKDOWN and _donut_flung:
		label = "ripped, flung" if not _donut_landed else ("lands" if _lying_down(s) else "gets up")
	if label != "" and label != _film_last:
		print("[donut-film] %s at movie frame %d (victim at %s)" % [label, Engine.get_frames_drawn(), global_position.snappedf(0.1)])
	_film_last = label


## Flung off Donut's arm: one small bounce when the body first lands. Height in metres.
func _donut_bounce(delta: float) -> float:
	if _bounce_t < 0.0:
		return 0.0
	var dur: float = _animator.tuning.impale_bounce_time
	_bounce_t += delta
	if _bounce_t >= dur:
		_bounce_t = -1.0
		return 0.0
	var v: float = _bounce_t / dur
	return _animator.tuning.impale_bounce_height * 4.0 * v * (1.0 - v)


## Height of the Donut hole above the feet, in metres, on this player's model.
func donut_hole_height_m() -> float:
	return combat.donut_hole_height * _animator.tuning.impale_body_height


## Every peer: Donut went through this player. Carves the hole (it stays for the round),
## throws blood out of the back (and a little out of the front), and leaves the wound
## dripping until the next round.
func show_donut_hole() -> void:
	_model.punch_hole(combat.donut_hole_height, combat.donut_hole_radius)
	print("[fx] Donut hole in %s: %s" % [display_name, "carved" if _model.has_hole() else "no model to carve"])
	var back: Vector3 = _visual.global_transform.basis.z.normalized()
	var at: Vector3 = _hole_world()
	var fx: HitFxTuning = HitFx.tuning()
	if _arena() != null:
		HitFx.blood(_arena(), at + back * 0.2, back, fx.blood_drops)
		HitFx.blood(_arena(), at - back * 0.15, -back + Vector3.DOWN * 0.5, fx.blood_drops / 4)
	if _drip != null and is_instance_valid(_drip):
		return
	var anchor: Array = _model.hole_anchor(combat.donut_hole_height)
	if not anchor.is_empty():
		_drip = HitFx.drip(anchor[0], anchor[1])


## Every peer: the Donut fist was torn back out. Blood follows it out of the front.
func show_donut_rip() -> void:
	if _arena() == null:
		return
	var front: Vector3 = -_visual.global_transform.basis.z.normalized()
	HitFx.blood(_arena(), _hole_world() + front * 0.15, front + Vector3.UP * 0.2, HitFx.tuning().blood_drops_rip)


## Where the hole is in the world now (the posed body), or a guess from the feet.
func _hole_world() -> Vector3:
	var at: Vector3 = _model.hole_world_position(combat.donut_hole_height)
	if at == Vector3.INF:
		at = _visual.global_position + Vector3.UP * donut_hole_height_m()
	return at


## Every peer, when a new round starts: the body is whole again.
func clear_donut_hole() -> void:
	_model.clear_hole()
	if _drip != null and is_instance_valid(_drip):
		_drip.queue_free()
	_drip = null


## Locked on, the fighters look at each other (head, and the chest a little). Our own
## player follows our lock-on; other players' lock-on isn't sent, so they look at their
## nearest opponent when close enough to be fighting.
## Turns the drawn body toward the facing at a capped speed. Locked on it turns slower
## (the chest leads through the look-at and the feet step after), except when an attack
## starts, which re-aims quickly.
func _turn_body(delta: float) -> void:
	var rate: float = movement.turn_speed
	if _animator.look_enabled and not _animator.is_busy():
		rate = movement.lock_turn_speed
	var turn: float = angle_difference(_visual.rotation.y, _facing_yaw) * (1.0 - exp(-rate * delta))
	var cap: float = deg_to_rad(movement.turn_max_speed_deg) * delta
	_visual.rotation.y = wrapf(_visual.rotation.y + clampf(turn, -cap, cap), -PI, PI)


func _update_look(s: FighterState) -> void:
	var other: Player = null
	if is_local():
		if is_instance_valid(lock_target) and not lock_target.is_queued_for_deletion():
			other = lock_target
	else:
		other = _find_opponent()
		if other != null and other.global_position.distance_to(global_position) > LOOK_RANGE:
			other = null
	var down: bool = s.action == A.KO or _lying_down(s)
	_animator.fight_stance = other != null and not down
	if other == null or down:
		_animator.stop_looking()
		return
	var eye: Vector3 = other.global_position + Vector3(0, 1.55, 0)
	var head: Node3D = other._animator.rig.get("head", null) as Node3D
	if head != null and is_instance_valid(head) and head.is_inside_tree():
		eye = head.global_position + Vector3(0, 0.08, 0)
	_animator.look_at_point(eye)


func _start_animation(s: FighterState) -> void:
	match s.action:
		A.JAB:
			var m: MoveData = FighterSim.move_of(s, combat)
			# Lead hand, rear hand, then a wide finisher.
			var side: String = "l" if s.combo % 2 == 0 else "r"
			_animator.play_move(side, s.combo >= 2, m.startup, m.active, m.recovery, m.zone_for_hit(0))
		A.HEAVY:
			var h: MoveData = combat.heavy
			_animator.play_move("r", true, h.startup, h.active, h.recovery, h.zone_for_hit(0))
		A.BARRAGE_FINISHER:
			# The barrage's last punch: a long rear-hand straight on the finisher's timing.
			var bf: MoveData = combat.barrage_finisher
			if not _anim_call(&"play_move_kind", ["r", &"finisher", bf.startup, bf.active, bf.recovery]):
				_animator.play_move("r", true, bf.startup, bf.active, bf.recovery)
		A.HAMON_STRIKE, A.HAMON_SPECIAL:
			var hm: MoveData = FighterSim.move_of(s, combat)
			var hand: String = "r" if s.action == A.HAMON_SPECIAL else "l"
			_animator.play_move(hand, true, hm.startup, hm.active, hm.recovery)
			_hamon_fx.play_strike(hand, float(hm.startup + hm.active) / FighterSim.TICK_RATE)
		A.DASH_JAB, A.DASH_HEAVY:
			var dm: MoveData = FighterSim.move_of(s, combat)
			var knee: bool = s.action == A.DASH_HEAVY
			var kind: StringName = &"knee" if knee else &"dash_jab"
			if not _anim_call(&"play_move_kind", ["r", kind, dm.startup, dm.active, dm.recovery]):
				_animator.play_move("r", knee, dm.startup, dm.active, dm.recovery)
		A.FRONT_KICK, A.LOW_KICK, A.ROUND_KICK:
			# Every kick is thrown with the rear (right) leg.
			var km: MoveData = FighterSim.move_of(s, combat)
			var kick_kind: StringName = &"front_kick" if s.action == A.FRONT_KICK else (&"round_kick" if s.action == A.ROUND_KICK else &"low_kick")
			if not _anim_call(&"play_move_kind", ["r", kick_kind, km.startup, km.active, km.recovery]):
				_animator.play_move("r", true, km.startup, km.active, km.recovery)
		A.BARRAGE, A.DASH_BARRAGE:
			_animator.cancel_moves()
			_animator.start_barrage()
		A.CLASH:
			# Locked fist to fist: the barrage keeps going until the ruling.
			if not _anim_call(&"set_clash", [true]):
				_animator.start_barrage()
		A.STAGGERED:
			# Perfectly blocked or dashed through: reels, open.
			_animator.cancel_moves()
			if not _anim_call(&"stagger", [s.stun if s.stun > 0 else combat.parry_stagger_frames]):
				_animator.hit_by(true, true)
		A.DASH:
			_animator.dash(combat.dash_move_frames)
		A.GRAB:
			_anim_call(&"play_track", [&"grab"])
		A.THROWING:
			_anim_call(&"play_track", [&"throw"])
		A.GRABBED:
			_anim_call(&"play_track", [&"grabbed"])
		A.DONUT:
			_anim_call(&"play_track", [&"donut"])
		A.DONUT_HOLD:
			_anim_call(&"play_track", [&"donut_hold"])
		A.IMPALED:
			_anim_call(&"play_track", [&"impaled"])
		_:
			_animator.cancel_moves()


## Calls a RigAnimator function that may not exist yet (the animation work lands it).
## Returns whether it was called.
func _anim_call(method: StringName, args: Array) -> bool:
	if not _animator.has_method(method):
		return false
	_animator.callv(method, args)
	return true


## Every peer: the host says this player was hit. Recoil, flash and hitstop.
## `ko`: the knockout blow, which always holds (even right after a predicted hold).
## `zone`: where the blow landed (MoveData.hit_zones), which picks the flinch (RigAnimator.hit_by).
func show_hit(result: FighterSim.HitResult, from_front: bool, hitstop: float, ko: bool = false, zone: StringName = &"head") -> void:
	_animator.freeze(hitstop)
	var shaken: bool = result != FighterSim.HitResult.BLOCKED and result != FighterSim.HitResult.PERFECT_BLOCK
	hold_for_hitstop(hitstop, shaken, not ko)
	# Heavier hits (longer hitstop) throw the body further.
	var heavy: bool = hitstop >= HitFx.tuning().heavy_hitstop
	if result == FighterSim.HitResult.PERFECT_BLOCK:
		if not _anim_call(&"perfect_block", []):
			_animator.block_hit(false)
		_flash(Color(1.0, 0.95, 0.6, HitFx.tuning().tint_alpha), HitFx.tuning().tint_time)
		if _camera_rig != null:
			_camera_rig.shake(0.15)
		return
	var impaled: bool = display_fight != null and display_fight.action == A.IMPALED
	if impaled:
		pass  # Donut's victim: its limb springs take the blow (RigAnimator.set_impale_springs)
	elif result != FighterSim.HitResult.BLOCKED:
		_animator.hit_by(from_front, heavy, zone)
	else:
		_animator.block_hit(heavy)
	var fx: HitFxTuning = HitFx.tuning()
	_flash(Color(1, 1, 1, fx.tint_alpha) if result != FighterSim.HitResult.BLOCKED else Color(0.5, 0.75, 1.0, fx.tint_alpha * 0.7), fx.tint_time)
	if _camera_rig != null:
		# Impaled: the victim's screen shakes as hard as the attacker's (0.1 + hitstop).
		_camera_rig.shake(0.12 if result == FighterSim.HitResult.BLOCKED else (maxf(0.3, 0.1 + hitstop) if impaled else 0.3))


## Every peer: this player's hit landed. Hitstop on the attacker too.
func show_landed(hitstop: float) -> void:
	_animator.freeze(hitstop)
	hold_for_hitstop(hitstop, false)
	if _camera_rig != null:
		_camera_rig.shake(0.1 + hitstop)


## Owning client: our swing reached the opponent as we see them. Show the impact now
## (spark, sound, hitstop, shake) so hits connect without waiting a round trip for the
## host. Damage, the target's recoil and blocks still wait for the host's ruling.
func _predict_impact(m: MoveData) -> void:
	var target: Player = lock_target if lock_target != null and is_instance_valid(lock_target) else _find_opponent()
	if target == null or target.display_fight.action == A.KO or target.display_fight.action == A.KNOCKDOWN \
			or FighterSim.is_invulnerable(target.display_fight, combat):
		return
	if not FighterSim.in_reach(global_position, _facing_yaw, m, target.global_position, combat):
		return
	var now: float = Time.get_ticks_msec() / 1000.0
	for key: int in _predicted_swings.keys():
		if now - _predicted_swings[key] > 1.0:
			_predicted_swings.erase(key)
	_predicted_swings[swing_key(fight)] = now
	var guarded: bool = target.display_fight.is_guarding() and not m.guard_break
	HitFx.impact(_arena(), Arena.contact_point(self, target), HitFx.Kind.BLOCK if guarded else (HitFx.Kind.HEAVY if m.hitstop >= HitFx.tuning().heavy_hitstop else HitFx.Kind.LIGHT),
		target.global_position - global_position)
	if not guarded:
		show_hamon_impact(Arena.contact_point(self, target))
	show_landed(m.hitstop)
	target._animator.freeze(m.hitstop)
	target.hold_for_hitstop(m.hitstop, false)


## Every peer: if this player's current move is a Hamon one, its burst where it landed.
func show_hamon_impact(at: Vector3) -> void:
	var s: FighterState = display_fight
	if s.action != A.HAMON_STRIKE and s.action != A.HAMON_SPECIAL:
		return
	var big: bool = s.action == A.HAMON_SPECIAL
	_hamon_fx.impact(at, big)
	if big:
		var arena: Arena = _arena()
		if arena != null:
			arena.impact_frame(HitFx.tuning().impact_frame_time, at)


## Arena: the host ruled on our swing `key`. True if we already showed its impact.
func consume_predicted_hit(key: int) -> bool:
	return _predicted_swings.erase(key)


## Swaps this fighter's model on the spot (pause-menu character swap). Health, stamina
## and the round are untouched: models are only looks.
func set_model(id: String) -> void:
	model_id = id
	_load_model()


func _load_model() -> void:
	if model_id.is_empty():
		model_id = HOST_MODEL_ID if peer_id == 1 else CLIENT_MODEL_ID
	_model.material_override = null
	_model.model_id = model_id
	var is_placeholder: bool = _model.loaded_path.is_empty()
	# The nose and team colour only matter on the placeholder capsule; voxel models carry their own.
	_nose.visible = is_placeholder
	print("[player] %s model: %s" % [display_name, "placeholder capsule" if is_placeholder else _model.loaded_path])
	if is_placeholder:
		var material := StandardMaterial3D.new()
		material.albedo_color = HOST_COLOR if peer_id == 1 else CLIENT_COLOR
		_model.material_override = material
	_animator.setup_from_model(_model)
	_hamon_fx.setup(_animator.rig)


## Names one hit of one swing: the action's serial and the frame it hit on.
static func swing_key(s: FighterState) -> int:
	return s.serial * 1024 + mini(s.frame, 1023)


## Hitstop: the drawn body holds where it is (the simulation carries on underneath) and,
## when `shake`, shivers side to side; afterwards it catches up through _visual_offset.
## `confirm`: the host's ruling on a hit the attacker may already have shown. If that
## hold has come and gone, don't freeze a second time (it would stutter under latency).
func hold_for_hitstop(seconds: float, shake: bool, confirm: bool = false) -> void:
	if not HitFx.tuning().hold_position or seconds <= 0.0:
		return
	var now: int = Time.get_ticks_msec()
	if confirm and _hold_left <= 0.0 and now - _hold_started_ms < CONFIRM_WINDOW_MS:
		return
	if _hold_left <= 0.0:
		_hold_at = _visual.global_position
		_hold_started_ms = now
	_hold_left = maxf(_hold_left, seconds)
	_hold_total = _hold_left
	_hold_shake = _hold_shake or shake


## Applies the hitstop hold (and shake) on top of the usual visual offset.
func _apply_hold(delta: float) -> void:
	if _hold_left <= 0.0:
		return
	_hold_left -= delta
	if _hold_left <= 0.0:
		_hold_shake = false
		return
	var offset: Vector3 = _hold_at - global_position
	if _hold_shake:
		# Alternates each frame, dying away over the hold.
		var side: Vector3 = _visual.global_basis.x
		var amp: float = HitFx.tuning().shake * (_hold_left / maxf(_hold_total, 0.001))
		_shake_flip = -_shake_flip
		offset += side * amp * _shake_flip
	_visual_offset = offset


## Knocked out: the body is thrown up and lands with a small bounce (drawn only; the
## simulation's knockback still carries it back). Returns the height for this frame.
func _ko_hop(delta: float) -> float:
	var knocked: bool = display_fight.action == A.KO
	if knocked and not _ko_seen:
		_ko_t = 0.0
	_ko_seen = knocked
	if not knocked or _ko_t < 0.0:
		return 0.0
	if _hold_left > 0.0:
		return 0.0  # the knockout blow's hitstop holds first
	var t: HitFxTuning = HitFx.tuning()
	_ko_t += delta
	var fly: float = t.ko_hop_time
	var bounce: float = fly * 0.45
	if _ko_t < fly:
		var u: float = _ko_t / fly
		return t.ko_hop_height * 4.0 * u * (1.0 - u)
	if _ko_t < fly + bounce:
		var v: float = (_ko_t - fly) / bounce
		return t.ko_bounce * 4.0 * v * (1.0 - v)
	_ko_t = -1.0
	return 0.0


func _flash(color: Color, seconds: float = 0.12) -> void:
	var mat := StandardMaterial3D.new()
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	mat.albedo_color = color
	var meshes: Array[MeshInstance3D] = []
	_collect_meshes(_model, meshes)
	for m: MeshInstance3D in meshes:
		m.material_overlay = mat
	var tween := create_tween()
	tween.tween_property(mat, "albedo_color:a", 0.0, seconds)
	tween.tween_callback(func() -> void:
		for m: MeshInstance3D in meshes:
			if is_instance_valid(m) and m.material_overlay == mat:
				m.material_overlay = null)


static func _collect_meshes(node: Node, out: Array[MeshInstance3D]) -> void:
	if node is MeshInstance3D:
		out.append(node)
	for child: Node in node.get_children():
		_collect_meshes(child, out)
