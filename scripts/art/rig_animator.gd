class_name RigAnimator
extends Node
## Poses a converted character's 15-part voxel rig from code: idle breathing, a guard
## stance, walk and run in any direction (strafe and backpedal under lock-on), planted
## feet with leg IK and automatic steps, hip-led punches with follow-through, a barrage
## with afterimages, dash and jump poses, hit and block reactions, and hitstop. Works on
## any converted model, because it only turns the part nodes at their joints.
##
## Each frame it builds a target pose (part -> Euler degrees, plus a hips offset). The
## upper body follows it through a spring (second-order dynamics), so stops overshoot a
## little and settle; the legs follow tightly. Punch extension, barrage punches and hit
## recoil snap with no smoothing, so hits read. A last pass bends each leg (two-bone IK)
## so a planted foot stays where it touched the ground.
##
## Use: add as a child, call setup_from_model(character_model) (or setup(rig) with
## your own nodes), then set_world_velocity / set_airborne / set_guard / play_move /
## dash / hit_by / block_hit ... All numbers come from `tuning`
## (res://data/animation/rig_animation_default.tres).
## The player drives it from its fight state (Player._animate).

const DEFAULT_TUNING: String = "res://data/animation/rig_animation_default.tres"
const FPS: float = 60.0
const TRAILING: PackedStringArray = ["head", "hand_l", "hand_r"]
## Legs follow their keys tightly: smoothing at the walk cycle's speed would shrink the
## stride and slide the planted foot.
const LEGS: PackedStringArray = ["leg_l", "leg_r", "shin_l", "shin_r", "foot_l", "foot_r"]
const SIDES: PackedStringArray = ["l", "r"]

@export var tuning: RigAnimationTuning
## The rig stays in place while "moving" (model viewer): feet plant as if the body
## travelled at the given velocity. Rigs outside the scene tree always do this.
@export var treadmill: bool = false
## Off: feet follow the keyed pose and never lock to the ground (a body lying down).
var plant_feet: bool = true
## The block this character uses: "chin" (guard_pose) or "cross" (guard_cross_pose).
var guard_style: String = "chin"
## Locked on: hold the side-on fight stance (fades in and out).
var fight_stance: bool = false
var _stance_w: float = 0.0
## Lock-on look: the head (and the chest, a little) turns to this world point.
var look_target: Vector3 = Vector3.ZERO
var look_enabled: bool = false
var _look_w: float = 0.0
var _look_yaw: float = 0.0
var _look_pitch: float = 0.0

## Part key (VoxelParts.PART_NAMES) -> Node3D. Missing parts are skipped.
var rig: Dictionary = {}
## Locomotion cycle position, in cycles (u = fract(phase); 0 = left foot contact).
var phase: float = 0.0
## Keeps the cycle where it is (for posed previews and tests).
var hold_phase: bool = false
## Live afterimage copies, newest first.
var afterimages: Array[Node3D] = []

var _speed: float = 0.0
## Horizontal velocity in the body's frame (-Z forward, +X right), m/s.
var _vel: Vector3 = Vector3.ZERO
var _vel_prev: Vector3 = Vector3.ZERO
var _accel_fwd: float = 0.0
var _turn_rate: float = 0.0
var _last_yaw: float = 0.0
var _have_yaw: bool = false
## Direction the legs travel, relative to facing (degrees), and whether the cycle runs
## backward (backpedal).
var _dir_deg: float = 0.0
var _backward: bool = false
var _guard: bool = false
var _stunned: bool = false
var _airborne: bool = false
var _air_vy: float = 0.0
var _land_t: float = -1.0
var _land_k: float = 0.0
var _time: float = 0.0
var _freeze_left: float = 0.0
var _rest_pos: Dictionary = {}
var _target: Dictionary = {}
var _hips_offset: Vector3 = Vector3.ZERO
var _rig_root: Node3D = null
# Pose state each part is at (degrees) and its spring velocity.
var _cur: Dictionary = {}
var _cur_vel: Dictionary = {}
var _hips_pos: Vector3 = Vector3.ZERO
var _hips_pos_vel: Vector3 = Vector3.ZERO
## How far the hips are lowered so the planted feet can reach the ground (rig units).
var _pelvis_drop: float = 0.0
var _virtual_root: Transform3D = Transform3D.IDENTITY
# Punch state: side "l"/"r" or "" when idle; clock in 60 fps frames.
var _punch_side: String = ""
var _punch_heavy: bool = false
## Which attack the punch clock is playing: "jab", "heavy", "dash_jab", "knee",
## "finisher", "front_kick" or "low_kick".
var _move_kind: String = ""
## Perfect block (deflect) and parried stagger clocks, in frames; -1 when not playing.
var _deflect_t: float = -1.0
var _stagger_t: float = -1.0
var _stagger_frames: float = 40.0
## Barrage clash: two barrages locked together, the body braced and leaning in.
var _clash: bool = false
## Keyframe track being played (grab, throw, grabbed): RigAnimationTuning track entries,
## its clock in frames (-1: none), and whether the hands are open this frame.
var _track: Array = []
var _track_t: float = -1.0
var _track_open: bool = false
## Donut's victim (Player.set_impale_springs): limbs chase their pose through springs.
enum Springs { OFF, HANG, FLUNG, GROUND }
var _springs: Springs = Springs.OFF
var _spring_cur: Dictionary = {}
var _spring_vel: Dictionary = {}
var _spring_jolted: bool = false
var _spring_last_t: float = -1.0
## Legs the track lifts off the ground (the knee; both while hanging from a grip), which
## foot planting then lets go of.
var _track_free: PackedStringArray = []
## Slow-time: every clock runs this much slower or faster (1 = normal).
var time_scale: float = 1.0
var _punch_t: float = 0.0
## Frame data of the punch in progress (from tuning, or given to play_move).
var _p_startup: int = 0
var _p_active: int = 0
var _p_recovery: int = 0
var _barrage: bool = false
var _barrage_t: float = 0.0
var _barrage_index: int = -1
var _barrage_next_t: float = 0.0
var _barrage_start: Dictionary = {}
var _barrage_aim: Dictionary = {}
var _barrage_imaged: Dictionary = {}
var _barrage_prev: Dictionary = {}
## Barrage: arms land exactly on their poses, the chest, head and hips follow on a spring.
var _barrage_body: bool = false
## Each barrage arm's extension this frame (0..1), for the shoulder reach.
var _barrage_ext_now: Dictionary = {}
## Wall of fists: detached ghost fists flashing in front during a barrage.
var wall_fists: Array[Node3D] = []
var _wall_age: Array[float] = []
var _wall_carry: float = 0.0
var _wall_n: int = 0
var _image_age: Array[float] = []
var _hit_t: float = -1.0
var _hit_sign: float = 1.0
var _hit_heavy: bool = false
var _hit_count: int = 0
## Where the last hit landed (MoveData.hit_zones): picks hit_pose, hit_chest_pose or
## hit_body_pose.
var _hit_zone: StringName = &"head"
## Where the current punch is aimed (see play_move).
var _punch_aim: StringName = &"chest"
## Which take of the zone's flinch plays (0 straight, 1 and 2 turned either way).
var _hit_take: int = 0
## Impact squash clock (frames since the hit, -1 when idle) and its strength.
var _squash_t: float = -1.0
## A strike is whipping out: parts chase the pose on fast, springy follow (with overshoot
## and the far end of each limb trailing) instead of jumping to it.
var _whip: bool = false
var _squash_amp: float = 1.0
var _block_t: float = -1.0
var _block_heavy: bool = false
var _dash_t: float = -1.0
var _dash_frames: int = 0
var _streak_done: int = 0
## The upper body follows the stiff wind-up spring this frame.
var _punch_stiff: bool = false
var _smear_side: String = ""
## A kick played from its keyframe track (tuning.front_kick_keys / low_kick_keys): every
## part lands exactly on the track (no springs), so the shape is the one authored. Also
## the support foot's heel lift (0..1) and turn-out (degrees) from the track.
var _kick_exact: bool = false
var _kick_heel: float = 0.0
var _kick_turn: float = 0.0
var _smear_left: float = 0.0
## Per leg ("l"/"r"): planting and stepping state (see _feet).
var _feet: Dictionary = {}
var _ankle_rest_y: float = 0.0
## Metres the planted foot travels back per locomotion cycle with the walk and run keys,
## measured from this rig's legs at setup (0: no legs, fall back to `cadence`).
var stride_walk: float = 0.0
var stride_run: float = 0.0
## The same with the thigh keys at `max_stride_boost` times their size.
var stride_walk_boosted: float = 0.0
var stride_run_boosted: float = 0.0


func _init() -> void:
	if tuning == null:
		tuning = load(DEFAULT_TUNING) as RigAnimationTuning


func _process(delta: float) -> void:
	step(delta)


## Use your own part nodes: part key -> Node3D.
func setup(parts: Dictionary) -> void:
	rig = parts.duplicate()
	_rest_pos.clear()
	_cur.clear()
	_cur_vel.clear()
	_rig_root = null
	for key: String in rig:
		var n: Node3D = rig[key]
		_rest_pos[key] = n.position
		_cur[key] = n.rotation_degrees
		_cur_vel[key] = Vector3.ZERO
	_hips_pos = Vector3.ZERO
	_hips_pos_vel = Vector3.ZERO
	_pelvis_drop = 0.0
	var top: Node3D = rig.get("hips", rig.get("torso", null))
	if top == null and not rig.is_empty():
		top = rig.values()[0]
	if top != null and top.get_parent() is Node3D:
		_rig_root = top.get_parent() as Node3D
	_ankle_rest_y = 0.0
	if _has_leg("l"):
		_ankle_rest_y = (_rest_pos.get("hips", Vector3.ZERO) as Vector3).y + (_rest_pos["leg_l"] as Vector3).y + (_rest_pos["shin_l"] as Vector3).y + (_rest_pos["foot_l"] as Vector3).y
	_feet.clear()
	for side: String in SIDES:
		_feet[side] = {"w": 0.0, "lock": Vector3.ZERO, "yaw": 0.0, "planted": false,
			"step": -1.0, "from": Vector3.ZERO, "from_yaw": 0.0, "prev": Vector3.ZERO, "have_prev": false}
	_have_yaw = false
	_virtual_root = Transform3D.IDENTITY
	_measure_strides()
	_clear_afterimages()


## Measures how far this rig's planted foot travels per cycle (see stance_travel).
func _measure_strides() -> void:
	stride_walk = 0.0
	stride_run = 0.0
	stride_walk_boosted = 0.0
	stride_run_boosted = 0.0
	if tuning == null:
		return
	stride_walk = stance_travel(tuning.walk_thigh, tuning.walk_knee, tuning.walk_bob)
	stride_run = stance_travel(tuning.run_thigh, tuning.run_knee, tuning.run_bob)
	stride_walk_boosted = stance_travel(_scaled(tuning.walk_thigh, tuning.max_stride_boost), tuning.walk_knee, tuning.walk_bob)
	stride_run_boosted = stance_travel(_scaled(tuning.run_thigh, tuning.max_stride_boost), tuning.run_knee, tuning.run_bob)


## Use a CharacterModel's part nodes (call again after the model reloads).
func setup_from_model(model: CharacterModel) -> void:
	var parts: Dictionary = {}
	for key: String in CharacterModel.PART_NODES:
		var node_name: String = CharacterModel.PART_NODES[key]
		if model.parts.has(node_name):
			parts[key] = model.parts[node_name]
	setup(parts)
	guard_style = CharacterModel.block_style_of(model.model_id)


## Forward speed only (old callers, the model viewer). Prefer set_velocity.
func set_move_speed(metres_per_second: float) -> void:
	set_velocity(Vector3(0, 0, -maxf(metres_per_second, 0.0)))


## Horizontal velocity in the body's own frame: -Z forward, +X to the right, m/s.
func set_velocity(local: Vector3) -> void:
	_vel = Vector3(local.x, 0.0, local.z)
	_speed = _vel.length()


## Horizontal velocity in world space; turned into the body's frame with the rig's facing.
func set_world_velocity(world: Vector3) -> void:
	var b: Basis = Basis.IDENTITY
	if _rig_root != null and _rig_root.is_inside_tree():
		b = _rig_root.global_basis.orthonormalized()
	set_velocity(b.inverse() * Vector3(world.x, 0.0, world.z))


## In the air (jumping, knocked up): vertical speed picks a rising or falling pose.
## Landing dips the hips and plants both feet.
func set_airborne(on: bool, vertical_speed: float = 0.0) -> void:
	if _airborne and not on:
		_land_t = 0.0
		_land_k = clampf(-_air_vy / 8.0, 0.35, 1.0)
	_airborne = on
	_air_vy = vertical_speed


func set_guard(on: bool) -> void:
	_guard = on


## Hitstun, guard break, knockdown: no walk cycle; the feet skid if the body slides.
## Donut's victim, drawing only: HANG while impaled (jolted on the impale, swaying and
## twitching on the arm), FLUNG off the arm after the rip, GROUND once it lands; OFF
## otherwise. Each change of mode kicks the limbs the way the body was jolted.
func set_impale_springs(mode: Springs) -> void:
	if mode == _springs:
		return
	var was: Springs = _springs
	_springs = mode
	if mode == Springs.OFF:
		_spring_cur.clear()
		_spring_vel.clear()
		_spring_jolted = false
		_spring_last_t = -1.0
		return
	if mode == Springs.FLUNG and was == Springs.HANG:
		# Torn off the arm: the limbs are left behind by the jolt and swing out.
		_kick_springs({"head": Vector3(-160, 40, 0), "torso": Vector3(-90, 0, 0), "arm_l": Vector3(-260, 0, -200), "arm_r": Vector3(-260, 0, 200),
			"forearm_l": Vector3(220, 0, 0), "forearm_r": Vector3(220, 0, 0), "leg_l": Vector3(320, 0, 0), "leg_r": Vector3(200, 0, 0), "shin_l": Vector3(-300, 0, 0), "shin_r": Vector3(-200, 0, 0)})
	elif mode == Springs.GROUND and was != Springs.OFF:
		# Lands: the limbs slap the floor and rebound.
		_kick_springs({"head": Vector3(-220, 0, 60), "arm_l": Vector3(200, 0, -260), "arm_r": Vector3(200, 0, 260),
			"leg_l": Vector3(-260, 0, 0), "leg_r": Vector3(-180, 0, 0), "shin_l": Vector3(240, 0, 0), "shin_r": Vector3(200, 0, 0)})


func _kick_springs(spin: Dictionary) -> void:
	for part: String in spin:
		_spring_vel[part] = (_spring_vel.get(part, Vector3.ZERO) as Vector3) + (spin[part] as Vector3)


## Runs Donut's victim springs over `pose` (see set_impale_springs). Returns whether they
## drive the pose (then the usual follow lands on it as is).
func _apply_impale_springs(pose: Dictionary, dt: float) -> bool:
	if _springs == Springs.OFF:
		return false
	var t: RigAnimationTuning = tuning
	var target: Dictionary = pose.duplicate()
	var k: float = t.impale_limb_k
	var damp: float = t.impale_limb_damp
	if _springs == Springs.HANG:
		var f: float = _track_t
		if f < 1.0:
			return false
		if not _spring_jolted:
			# The punch whips the head forward and the legs back.
			_spring_jolted = true
			for part: String in target:
				_spring_cur[part] = target[part]
				_spring_vel[part] = Vector3.ZERO
			_kick_springs({"head": Vector3(400, 0, 0), "torso": Vector3(200, 0, 0), "leg_l": Vector3(-300, 0, 0), "leg_r": Vector3(-260, 0, 0),
				"arm_l": Vector3(-67, 0, 40), "arm_r": Vector3(-67, 0, -40), "shin_l": Vector3(-200, 0, 0), "shin_r": Vector3(-160, 0, 0)})
		var since: float = f - 1.0
		if since > 6.0:
			# Still alive on the arm: a slow sway and a few weak twitches, fading out.
			var fade: float = clampf(1.0 - (since - 6.0) / t.impale_sway_fade, 0.25, 1.0) * t.impale_sway
			_add_to(target, "head", Vector3(5.0 * sin(since * 0.23), 4.0 * sin(since * 0.17), 3.0 * sin(since * 0.31)) * fade)
			_add_to(target, "arm_l", Vector3(6.0 * sin(since * 0.19 + 1.0), 0, 4.0 * sin(since * 0.27)) * fade)
			_add_to(target, "arm_r", Vector3(6.0 * sin(since * 0.21 + 2.0), 0, -4.0 * sin(since * 0.25)) * fade)
			_add_to(target, "leg_l", Vector3(5.0 * sin(since * 0.18), 0, 0) * fade)
			_add_to(target, "leg_r", Vector3(5.0 * sin(since * 0.16 + 1.5), 0, 0) * fade)
		for i: int in t.impale_twitch_frames.size():
			var at: float = float(t.impale_twitch_frames[i])
			if _spring_last_t >= 0.0 and _spring_last_t - 1.0 < at and since >= at:
				var side: String = "r" if i % 2 == 0 else "l"
				_kick_springs({"leg_" + side: Vector3(220, 0, 0), "shin_" + side: Vector3(-260, 0, 0)})
		_spring_last_t = f
	elif _springs == Springs.FLUNG:
		target.merge(t.grab_poses.get("donut_flung", {}), true)
	else:
		target.merge(t.grab_poses.get("donut_limp", {}), true)
		k = t.impale_limb_k_ground
		damp = t.impale_limb_damp_ground
	for part: String in target:
		var goal: Vector3 = target[part]
		var cur: Vector3 = _spring_cur.get(part, goal)
		var vel: Vector3 = _spring_vel.get(part, Vector3.ZERO)
		vel += ((goal - cur) * k - vel * damp) * dt
		cur += vel * dt
		_spring_cur[part] = cur
		_spring_vel[part] = vel
		pose[part] = cur
	return true


static func _add_to(pose: Dictionary, part: String, d: Vector3) -> void:
	pose[part] = (pose.get(part, Vector3.ZERO) as Vector3) + d


func set_stunned(on: bool) -> void:
	_stunned = on


## Starts a punch with the left ("l") or right ("r") hand. Returns false while another
## punch, or a barrage, is still going.
func play_punch(side: String, heavy: bool) -> bool:
	if is_busy() or (side != "l" and side != "r"):
		return false
	var t: RigAnimationTuning = tuning
	if heavy:
		_start_punch(side, true, t.heavy_startup, t.heavy_active, t.heavy_recovery)
	else:
		_start_punch(side, false, t.jab_startup, t.jab_active, t.jab_recovery)
	return true


## Starts a punch with the given frame data at once, cutting off any punch or barrage
## in progress (the fight code drives this, so the arm matches the move's real timing).
## `aim`: where the punch is thrown (the move's MoveData.hit_zones): &"head" lifts the fist
## to the face (aim_head_pose), &"gut" sinks it into the body (aim_gut_pose), &"chest" is
## the pose as authored. So the fist lands where the victim's flinch says it did.
func play_move(side: String, heavy: bool, startup: int, active: int, recovery: int, aim: StringName = &"chest") -> void:
	if side != "l" and side != "r":
		return
	_barrage = false
	_dash_t = -1.0
	_start_punch(side, heavy, maxi(startup, 1), maxi(active, 1), maxi(recovery, 1))
	_move_kind = "heavy" if heavy else "jab"
	_punch_aim = aim


## Plays an attack by kind: "jab", "heavy", "dash_jab" (a long lunging straight),
## "finisher" (the barrage finisher's straight, finisher_pose) or
## "knee" (a flying knee with the rear leg), "front_kick" (a push kick to the gut) or
## "low_kick" (a round kick to the thigh); `side` is the striking leg for the knee and
## kicks. Unknown kinds play as a jab or heavy.
func play_move_kind(side: String, kind: StringName, startup: int, active: int, recovery: int) -> void:
	var k: String = String(kind)
	play_move(side, k != "jab", startup, active, recovery)
	_move_kind = k


## Perfect block: the lead arm slaps the attack aside, then back to the guard.
func perfect_block() -> void:
	_deflect_t = 0.0
	_block_t = -1.0


## Parried: the attacker is thrown open (arms up, leaning back) for `frames` (60 fps).
func stagger(frames: int = 40) -> void:
	cancel_moves()
	_stagger_t = 0.0
	_stagger_frames = float(maxi(frames, 8))


## Barrage clash on or off: legs braced wide, the body driving into the other barrage.
func set_clash(on: bool) -> void:
	_clash = on


## Plays a grab keyframe track from its start: &"grab" (the reach and its whiff),
## &"throw" (the thrower's hold, knee and headbutt) or &"grabbed" (the caught fighter);
## Donut's &"donut" (lunge and punch), &"donut_hold" (through, lift, rip) and &"impaled".
func play_track(kind: StringName) -> void:
	cancel_moves()
	match kind:
		&"grab":
			_track = tuning.grab_track
		&"throw":
			_track = tuning.throw_track
		&"grabbed":
			_track = tuning.grabbed_track
		&"donut":
			_track = tuning.donut_track
		&"donut_hold":
			_track = tuning.donut_hold_track
		&"impaled":
			_track = tuning.impaled_track
		_:
			_track = []
	_track_t = 0.0 if not _track.is_empty() else -1.0
	_track_free = PackedStringArray(["l", "r"]) if kind == &"grabbed" or kind == &"impaled" else PackedStringArray()


## Keeps the track on the fight's own frame (the move's frame since it started), so the
## knee and headbutt land on the frames their hits do. Held while hitstop freezes the body.
func sync_track(frame: float) -> void:
	if _track_t >= 0.0 and _freeze_left <= 0.0:
		_track_t = frame


## Whether a grab track is playing.
func is_tracking() -> bool:
	return _track_t >= 0.0


## Drops any punch, barrage or dash (for when the fighter is hit out of a move).
func cancel_moves() -> void:
	_track_t = -1.0
	_track_open = false
	_track_free = PackedStringArray()
	_punch_side = ""
	_move_kind = ""
	_barrage = false
	_dash_t = -1.0
	_smear_left = 0.0


func _start_punch(side: String, heavy: bool, startup: int, active: int, recovery: int) -> void:
	_punch_side = side
	_punch_heavy = heavy
	_punch_t = 0.0
	_p_startup = startup
	_p_active = active
	_p_recovery = recovery
	_smear_left = 0.0
	_streak_done = 0


func start_barrage() -> void:
	if _barrage:
		return
	_barrage = true
	_barrage_t = 0.0
	_barrage_index = -1
	_barrage_next_t = 0.0
	_barrage_start = {}
	_barrage_aim = {}
	_barrage_ext_now = {}
	_barrage_imaged = {}
	_barrage_prev = {}


func stop_barrage() -> void:
	_barrage = false


## The quickstep dash: a low lean into the direction of travel (the current velocity),
## held for `frames` 60 fps frames, then a skid to a stop.
func dash(frames: int = 0) -> void:
	_punch_side = ""
	_barrage = false
	_dash_t = 0.0
	_dash_frames = frames if frames > 0 else tuning.dash_frames


## Recoil from a hit, from the front or from behind. Snaps, then eases back.
func hit(from_front: bool) -> void:
	hit_by(from_front, false)


## Recoil from a hit; heavy hits throw the body further and take longer to recover.
## `zone`: where it landed (MoveData.hit_zones). &"head" snaps the head and chest back;
## &"chest" rocks the chest back with the head following less; &"gut" folds the body
## forward over the blow (a knee or a hook to the gut doesn't knock you upright).
## &"body" is an old name for &"gut". Each zone plays three ways in turn (straight,
## turned left, turned right) so a string of hits never repeats one pose.
func hit_by(from_front: bool, heavy: bool, zone: StringName = &"head") -> void:
	_hit_t = 0.0
	_hit_zone = &"gut" if zone == &"body" else zone
	_hit_sign = 1.0 if from_front else -1.0
	_hit_heavy = heavy
	_hit_take = _hit_count % 3
	_hit_count += 1
	_block_t = -1.0
	_squash_t = 0.0
	_squash_amp = tuning.hit_squash_heavy_scale if (heavy and tuning != null) else 1.0


## A blocked hit: the guard is shoved back a little.
func block_hit(heavy: bool) -> void:
	_block_t = 0.0
	_block_heavy = heavy


## Hitstop: holds the pose and every clock for this long.
func freeze(seconds: float) -> void:
	_freeze_left = maxf(_freeze_left, seconds)


func is_busy() -> bool:
	return _punch_side != "" or _barrage or _track_t >= 0.0


## Frames since the current punch started (0 when none).
func punch_frame() -> int:
	return int(_punch_t + 0.0001) if _punch_side != "" else 0


## The pose a part is heading for this frame, in degrees.
func target_rotation(part: String) -> Vector3:
	return _target.get(part, Vector3.ZERO)


## Blend weight (0..1) of a leg's foot lock: 1 = the foot is pinned where it landed.
func foot_lock_weight(side: String) -> float:
	return float((_feet.get(side, {}) as Dictionary).get("w", 0.0))


func afterimage_alpha(index: int) -> float:
	if index < 0 or index >= _image_age.size():
		return 0.0
	return tuning.afterimage_alpha * clampf(1.0 - _image_age[index] / float(tuning.afterimage_life), 0.0, 1.0)


func step(dt: float) -> void:
	dt *= maxf(time_scale, 0.0)
	if dt <= 0.0 or tuning == null:
		return
	var frames: float = dt * FPS
	if _freeze_left > 0.0:
		_freeze_left -= dt
		# Donut's hold shows its contact pose through the freeze (the catch can land while
		# the drawn fist is still coming up; the hold track starts on the thrust).
		var donut_hold: bool = _track_t >= 0.0 and (_track == tuning.donut_hold_track or _track == tuning.impaled_track)
		if _hit_t != 0.0 and _deflect_t != 0.0 and _stagger_t != 0.0 and not donut_hold:
			_hitstop_shake()
			return
		# A fresh hit, deflect or stagger shows at once (the contact pose is what hitstop
		# holds); the clocks wait until it ends.
		frames = 0.0
	else:
		_time += dt
	_track_motion(dt, frames > 0.0)
	_stance_w = move_toward(_stance_w, 1.0 if fight_stance else 0.0, tuning.stance_fade * dt)
	var gait: float = _gait_weight()
	if not hold_phase and _speed > 0.0 and frames > 0.0 and gait > 0.0:
		phase += cycle_rate() * dt * (-1.0 if _backward else 1.0)

	var pose: Dictionary = _base_pose(gait)
	var snap: bool = false
	_punch_stiff = false
	_whip = false
	if _airborne:
		_apply_air(pose)
	if _dash_t >= 0.0:
		_apply_dash(pose)
		_dash_t += frames
		if _dash_t >= _dash_frames + tuning.dash_skid_frames:
			_dash_t = -1.0
	if _land_t >= 0.0:
		_land_t += frames
		if _land_t >= tuning.land_frames:
			_land_t = -1.0
	_kick_exact = false
	_kick_heel = 0.0
	_kick_turn = 0.0
	if _punch_side != "":
		# Advance first, so the pose shown after N frames is frame N of the move.
		_punch_t += frames
		if _punch_t >= _frames_total():
			_punch_side = ""
		else:
			snap = _apply_punch(pose)
			_whip = snap
	var barrage_image: String = ""
	_barrage_body = false
	if _barrage:
		_barrage_body = _hit_t < 0.0
		_apply_barrage(pose)
		barrage_image = _barrage_contact_side()
		if _clash:
			_lay(pose, tuning.clash_pose, 1.0)
			_hips_offset += Vector3(0, -tuning.clash_drop, -tuning.clash_lean_in)
		snap = true
		_whip = false
		_barrage_t += frames
	if _deflect_t >= 0.0:
		_apply_timed(pose, tuning.deflect_pose, _deflect_t, float(tuning.deflect_frames), tuning.deflect_hold_frames)
		_punch_stiff = true
		_deflect_t += frames
		if _deflect_t >= tuning.deflect_frames:
			_deflect_t = -1.0
	if _stagger_t >= 0.0:
		_apply_timed(pose, tuning.stagger_pose, _stagger_t, _stagger_frames, tuning.stagger_hold_frames)
		var sk: float = _reaction_k("hips", _stagger_t, _stagger_frames, float(tuning.stagger_hold_frames))
		# Thrown back, then the weight lands on the catch step: the hips sink mid-stagger.
		var catch: float = sin(PI * clampf(_stagger_t / maxf(_stagger_frames * 0.6, 1.0), 0.0, 1.0))
		_hips_offset += Vector3(0, -tuning.stagger_push.y * sk - tuning.stagger_catch_dip * catch, tuning.stagger_push.x * sk)
		_punch_stiff = _stagger_t < 4.0
		_stagger_t += frames
		if _stagger_t >= _stagger_frames:
			_stagger_t = -1.0
	if _block_t >= 0.0:
		_apply_block(pose)
		_block_t += frames
		if _block_t >= tuning.block_frames:
			_block_t = -1.0
	if _hit_t >= 0.0:
		_apply_hit(pose)
		snap = true
		_whip = false
		_hit_t += frames
		if _hit_t >= (tuning.hit_heavy_frames if _hit_heavy else tuning.hit_frames):
			_hit_t = -1.0
	if _track_t >= 0.0:
		# The track eases between its own keys, so it lands on the pose without the spring
		# (a grip or headbutt that lags behind reads as a miss).
		_apply_track(pose)
		snap = true
		_whip = false
		_track_t += frames
		var last: float = float((_track[-1] as Array)[0])
		var ends_on_stance: bool = String((_track[-1] as Array)[1]) == ""
		if ends_on_stance and _track_t > last:
			_track_t = -1.0
			_track_open = false
	if _squash_t >= 0.0:
		_squash_t += frames
		if _squash_t >= tuning.hit_squash_frames:
			_squash_t = -1.0

	if frames > 0.0 and _apply_impale_springs(pose, dt):
		snap = true
		_whip = false
	elif _springs != Springs.OFF and not _spring_cur.is_empty():
		# Frozen in a hitstop: hold the springs where they are.
		for part: String in _spring_cur:
			pose[part] = _spring_cur[part]
		snap = true
	_drift(pose)
	_look_chest(pose, dt)
	_target = pose
	_follow(pose, snap, dt, gait)
	_reach_shoulders()
	_look_head()
	_apply_smear(frames)
	_plant_feet(dt, gait)
	_turn_joint_fillers()
	_drop_streak()
	_apply_squash()

	# Fists, except (when tuning allows open hands) in a relaxed idle out of any fight.
	var fighting: bool = fight_stance or _guard or _punch_side != "" or _barrage or _dash_t >= 0.0 \
			or _hit_t >= 0.0 or _block_t >= 0.0 or _deflect_t >= 0.0 or _stagger_t >= 0.0
	_set_fists((fighting or not tuning.open_hands_idle) and not _track_open)

	_age_afterimages(frames)
	if barrage_image != "":
		_spawn_afterimage(barrage_image, true)
	if _barrage and frames > 0.0 and _freeze_left <= 0.0:
		_wall_carry += tuning.barrage_wall_rate * frames
		while _wall_carry >= 1.0:
			_wall_carry -= 1.0
			_spawn_wall_fist()
	_age_wall(frames)


## Moves each part toward its target pose: legs tightly, the rest through a spring
## (overshoot and settle), everything at once when `snap`.
func _follow(pose: Dictionary, snap: bool, dt: float, gait: float) -> void:
	var t: RigAnimationTuning = tuning
	var leg_rate: float = lerpf(t.smooth_rate, t.leg_rate, gait)
	var big_step: bool = dt > 0.1  # a hitch or a test's long frame: land on the pose
	# A kicking leg is the strike: it follows its pose as tightly as a walking leg does,
	# not with the standing legs' slower settle (which made the kick land late and low).
	var kick_suffix: String = ("_" + _punch_side) if _is_kick() and _punch_side != "" else ""
	for key: String in rig:
		if not is_instance_valid(rig[key]):
			continue  # the model reloaded and setup() wasn't called again
		var goal: Vector3 = pose.get(key, Vector3.ZERO)
		var cur: Vector3 = _cur.get(key, goal)
		var vel: Vector3 = _cur_vel.get(key, Vector3.ZERO)
		if _barrage_body and not big_step and not key in LEGS and _chain_rank(key) != 2.0 \
				and not key.begins_with("forearm_") and not key.begins_with("hand_"):
			# The chest rocks after the arms and the head after the chest: drag, not lockstep.
			var bf: float = t.barrage_body_freq / (1.0 + t.whip_trail * _chain_rank(key))
			var bres: Array = _spring(cur, vel, goal, bf, t.whip_damping, dt)
			cur = bres[0]
			vel = bres[1]
		elif big_step or (snap and not _whip) or _kick_exact:
			cur = goal
			vel = Vector3.ZERO
		elif snap and not key in LEGS:
			# Whip: each link down the chain a little looser, so the fist trails the
			# shoulder, then overshoots at full reach and settles.
			var wf: float = t.whip_freq / (1.0 + t.whip_trail * _chain_rank(key))
			var wres: Array = _spring(cur, vel, goal, wf, t.whip_damping, dt)
			cur = wres[0]
			vel = wres[1]
			# Elbows never overshoot past straight (that reads as a broken arm).
			if key.begins_with("forearm_") and cur.x < minf(goal.x, 0.0):
				cur.x = minf(goal.x, 0.0)
				vel.x = 0.0
		elif key in LEGS:
			var rate: float = t.leg_rate if kick_suffix != "" and key.ends_with(kick_suffix) else leg_rate
			cur = cur.lerp(goal, minf(rate * dt, 1.0))
			vel = Vector3.ZERO
		else:
			var f: float = t.trail_freq if key in TRAILING else t.spring_freq
			if _punch_stiff:
				f = maxf(f, t.wind_spring_freq)
			var res: Array = _spring(cur, vel, goal, f, t.spring_damping, dt)
			cur = res[0]
			vel = res[1]
		_cur[key] = cur
		_cur_vel[key] = vel
		(rig[key] as Node3D).rotation_degrees = cur
	if rig.has("hips") and is_instance_valid(rig["hips"]):
		var hips: Node3D = rig["hips"]
		var goal_pos: Vector3 = _hips_offset
		if big_step or (snap and not _whip) or _kick_exact:
			_hips_pos = goal_pos
			_hips_pos_vel = Vector3.ZERO
		elif snap:
			# The body drives into a strike fast but not in one frame.
			var hres: Array = _spring(_hips_pos, _hips_pos_vel, goal_pos, t.whip_freq * 0.6, 0.8, dt)
			_hips_pos = hres[0]
			_hips_pos_vel = hres[1]
		else:
			# The bob is part of the gait, so it follows as tightly as the legs.
			_hips_pos = _hips_pos.lerp(goal_pos, minf(maxf(leg_rate, t.smooth_rate) * dt, 1.0))
		hips.position = (_rest_pos["hips"] as Vector3) + _hips_pos


## Second-order dynamics (t3ssel8r): a critically-to-under-damped spring toward x.
## Returns [y, yd]. Stable for any dt (k2 is clamped).
static func _spring(y: Vector3, yd: Vector3, x: Vector3, f: float, zeta: float, dt: float) -> Array:
	var k1: float = zeta / (PI * f)
	var k2: float = 1.0 / ((TAU * f) * (TAU * f))
	var k2s: float = maxf(k2, maxf(dt * dt / 2.0 + dt * k1 / 2.0, dt * k1))
	var ny: Vector3 = y + dt * yd
	var nyd: Vector3 = yd + dt * (x - ny - k1 * yd) / k2s
	return [ny, nyd]


## Shows each hand's "Fist" mesh instead of its open "Mesh" (rigs without fists keep
## their open hands).
func _set_fists(closed: bool) -> void:
	for key: String in ["hand_l", "hand_r"]:
		if not rig.has(key) or not is_instance_valid(rig[key]):
			continue
		var hand: Node3D = rig[key]
		var fist: Node3D = hand.get_node_or_null("Fist") as Node3D
		var open: Node3D = hand.get_node_or_null("Mesh") as Node3D
		if fist == null or open == null:
			continue
		fist.visible = closed
		open.visible = not closed


# --- Motion ----------------------------------------------------------------------

## Where the rig is in the world: its root's transform, or a virtual one moved by the
## velocity (treadmill, tests outside the tree).
func _world_xf() -> Transform3D:
	if not treadmill and _rig_root != null and _rig_root.is_inside_tree():
		return _rig_root.global_transform
	var base: Transform3D = Transform3D.IDENTITY
	if _rig_root != null and _rig_root.is_inside_tree():
		base = _rig_root.global_transform
	return base * _virtual_root


## Acceleration (for the lean), turn rate (for banking), travel direction, treadmill.
func _track_motion(dt: float, running: bool) -> void:
	var t: RigAnimationTuning = tuning
	if running:
		_virtual_root.origin += _vel * dt
	var a: float = -(_vel.z - _vel_prev.z) / dt  # forward acceleration
	_vel_prev = _vel
	_accel_fwd = lerpf(_accel_fwd, clampf(a, -60.0, 60.0), minf(10.0 * dt, 1.0))
	var yaw: float = 0.0
	if _rig_root != null and _rig_root.is_inside_tree():
		var z: Vector3 = _rig_root.global_basis.z
		yaw = atan2(z.x, z.z)
	if _have_yaw:
		var rate: float = wrapf(yaw - _last_yaw, -PI, PI) / dt
		_turn_rate = lerpf(_turn_rate, clampf(rate, -20.0, 20.0), minf(10.0 * dt, 1.0))
	_last_yaw = yaw
	_have_yaw = true
	if _speed < 0.05:
		return
	# Direction of travel relative to facing: 0 ahead, +90 right. Past back_enter the
	# cycle runs backward (backpedal); it comes forward again under back_exit.
	var deg: float = rad_to_deg(atan2(_vel.x, -_vel.z))
	if _backward and absf(deg) < t.back_exit:
		_backward = false
	elif not _backward and absf(deg) > t.back_enter:
		_backward = true
	var goal: float = wrapf(deg - 180.0, -180.0, 180.0) if _backward else deg
	_dir_deg = lerpf(_dir_deg, goal, minf(t.dir_rate * dt, 1.0))


## How much of the walk/run cycle plays: none during punches, the dash, hits and in the
## air (the feet step or skid instead).
func _gait_weight() -> float:
	if _punch_side != "" or _barrage or _dash_t >= 0.0 or _hit_t >= 0.0 or _airborne or _stunned:
		return 0.0
	return clampf(_speed / tuning.walk_speed, 0.0, 1.0)


# --- Poses ---------------------------------------------------------------------

## Locomotion cycles per second at the current speed. With measured legs this is the
## rate at which the planted foot moves back exactly as fast as the body moves forward,
## so feet don't slide; capped at `max_cadence`, past which the stride lengthens instead
## (see _stride_boost). Without legs: cadence * speed ^ cadence_exponent.
func cycle_rate() -> float:
	var t: RigAnimationTuning = tuning
	var travel: float = _travel_now()
	if travel <= 0.001:
		return t.cadence * pow(_speed, t.cadence_exponent)
	var b: float = _stride_boost()
	if b > 1.0:
		var run: float = clampf((_speed - t.walk_speed) / (t.run_speed - t.walk_speed), 0.0, 1.0)
		var boosted: float = lerpf(stride_walk_boosted, stride_run_boosted, run) * clampf(_speed / t.walk_speed, 0.0, 1.0) * _rig_scale()
		travel = lerpf(travel, boosted, (b - 1.0) / (t.max_stride_boost - 1.0))
	return minf(_speed / travel, t.max_cadence)


## Planted-foot travel per cycle at the current speed and blend, in world metres
## (before any stride boost).
func _travel_now() -> float:
	var t: RigAnimationTuning = tuning
	var stride: float = clampf(_speed / t.walk_speed, 0.0, 1.0)
	var run: float = clampf((_speed - t.walk_speed) / (t.run_speed - t.walk_speed), 0.0, 1.0)
	return lerpf(stride_walk, stride_run, run) * stride * _rig_scale()


## How much bigger the thigh swing gets when even `max_cadence` can't keep up with the
## speed (sprinting): 1 = keyed size, up to `max_stride_boost`. The planted foot's travel
## at full boost was measured at setup, so the boost that matches the speed is found by
## interpolating between the two.
func _stride_boost() -> float:
	var t: RigAnimationTuning = tuning
	var travel: float = _travel_now()
	if travel <= 0.001 or _speed <= 0.0 or t.max_stride_boost <= 1.0:
		return 1.0
	var needed: float = _speed / t.max_cadence
	if needed <= travel:
		return 1.0
	var run: float = clampf((_speed - t.walk_speed) / (t.run_speed - t.walk_speed), 0.0, 1.0)
	var boosted: float = lerpf(stride_walk_boosted, stride_run_boosted, run) * clampf(_speed / t.walk_speed, 0.0, 1.0) * _rig_scale()
	if boosted <= travel:
		return 1.0
	var k: float = clampf((needed - travel) / (boosted - travel), 0.0, 1.0)
	return lerpf(1.0, t.max_stride_boost, k)


static func _scaled(keys: PackedFloat32Array, k: float) -> PackedFloat32Array:
	var out := PackedFloat32Array(keys)
	for i: int in out.size():
		out[i] *= k
	return out


func _rig_scale() -> float:
	if _rig_root != null and _rig_root.is_inside_tree():
		return _rig_root.global_basis.get_scale().y
	return 1.0


func _has_leg(side: String) -> bool:
	return rig.has("leg_" + side) and rig.has("shin_" + side) and rig.has("foot_" + side)


## Metres the left ankle moves backward per cycle while it's planted (lowest, within 2%
## of the leg's length of the lowest point), for one set of leg keys, from the rig's own
## joint offsets. Hips yaw and foot roll are left out: they barely move the ankle along
## the walk. 0 when the rig has no leg.
func stance_travel(thigh_keys: PackedFloat32Array, knee_keys: PackedFloat32Array, bob: float) -> float:
	if not _has_leg("l"):
		return 0.0
	if thigh_keys.is_empty() or knee_keys.is_empty():
		return 0.0
	var leg: Vector3 = _rest_pos["leg_l"]
	var shin: Vector3 = _rest_pos["shin_l"]
	var foot: Vector3 = _rest_pos["foot_l"]
	var length: float = shin.length() + foot.length()
	if length <= 0.0:
		return 0.0
	const N: int = 96
	var ys := PackedFloat32Array()
	var zs := PackedFloat32Array()
	ys.resize(N)
	zs.resize(N)
	var low: float = INF
	for i: int in N:
		var u: float = float(i) / N
		var thigh := Basis(Vector3.RIGHT, deg_to_rad(_key(thigh_keys, u)))
		var knee := Basis(Vector3.RIGHT, deg_to_rad(_key(knee_keys, u)))
		var ankle: Vector3 = leg + thigh * (shin + knee * foot)
		ankle.y -= bob * cos(TAU * 2.0 * (u - 0.125))
		ys[i] = ankle.y
		zs[i] = ankle.z
		low = minf(low, ankle.y)
	var total: float = 0.0
	var count: int = 0
	for i: int in N:
		if ys[i] > low + 0.02 * length:
			continue
		# d(z)/d(u) in metres per cycle; +z is backward.
		total += (zs[(i + 1) % N] - zs[(i - 1 + N) % N]) * N * 0.5
		count += 1
	if count == 0:
		return 0.0
	return maxf(total / count, 0.0)


## Idle or guard, with locomotion laid in by `gait` (0 stand .. 1 full stride).
func _base_pose(gait: float) -> Dictionary:
	var t: RigAnimationTuning = tuning
	var pose: Dictionary = {}
	_hips_offset = Vector3.ZERO
	var run: float = clampf((_speed - t.walk_speed) / (t.run_speed - t.walk_speed), 0.0, 1.0)
	var u: float = fposmod(phase, 1.0)

	# Idle breathing: chest pitch, arms hang slightly out.
	var breath: float = sin(TAU * _time / t.breath_period) * t.breath_degrees
	pose["torso"] = Vector3(breath, 0, 0)
	pose["arm_l"] = Vector3(0, 0, -t.arm_hang_out)
	pose["arm_r"] = Vector3(0, 0, t.arm_hang_out)

	if _guard:
		var gp: Dictionary = t.guard_cross_pose if guard_style == "cross" and not t.guard_cross_pose.is_empty() else t.guard_pose
		for key: String in gp:
			pose[key] = gp[key]
		pose["torso"] = (pose.get("torso", Vector3.ZERO) as Vector3) + Vector3(breath, 0, 0)
		_hips_offset.y = -t.guard_drop
	elif _stance_w > 0.0:
		# Side-on, like a boxer: the legs blend into the stride below when walking.
		var sw: float = smoothstep(0.0, 1.0, _stance_w)
		for key: String in t.stance_pose:
			pose[key] = (pose.get(key, Vector3.ZERO) as Vector3).lerp(t.stance_pose[key], sw)
		pose["torso"] = (pose["torso"] as Vector3) + Vector3(breath, 0, 0)
		# Standing still, a light bounce on the balls of the feet keeps the stance alive
		# (the planted legs bend to match). It fades out as the fighter moves.
		var still: float = 1.0 - clampf(_speed / t.walk_speed, 0.0, 1.0)
		var b: float = (0.5 - 0.5 * cos(TAU * _time * t.stance_bob_hz)) * sw * still
		_hips_offset.y = -t.stance_drop * sw - t.stance_bob * b
		for arm: String in ["arm_l", "arm_r"]:
			pose[arm] = (pose[arm] as Vector3) + Vector3(t.stance_bob_arms * b, 0, 0)

	# Lean into acceleration and bank into turns (both fade in with speed).
	var moving: float = clampf(_speed / t.walk_speed, 0.0, 1.0)
	var lean_acc: float = clampf(_accel_fwd * t.accel_lean, -t.accel_lean_max, t.accel_lean_max) * moving
	var bank: float = clampf(_turn_rate * _speed * t.bank, -t.bank_max, t.bank_max)
	# Strafing leans the body into the step (+Z tilts left; local +X is to the right).
	var side_lean: float = clampf(-_vel.x * t.strafe_lean, -t.strafe_lean_max, t.strafe_lean_max)
	pose["torso"] = (pose["torso"] as Vector3) + Vector3(-lean_acc, 0, bank + side_lean)

	# Landing: the hips drop, then come back (the planted legs bend to match).
	if _land_t >= 0.0:
		var lk: float = _land_t / float(t.land_frames)
		_hips_offset.y -= t.land_dip * _land_k * sin(PI * minf(lk * 1.6, 1.0)) * (1.0 - lk * 0.4)
		pose["torso"] = (pose["torso"] as Vector3) + Vector3(-12.0 * _land_k * (1.0 - lk), 0, 0)

	if gait <= 0.0:
		return pose

	# Legs: keyed curves, the right leg half a cycle behind the left. The whole stride is
	# turned toward the direction of travel: part by the hips, the rest by the thighs.
	var boost: float = _stride_boost()  # the thigh swings wider when sprinting
	# +Y turns the body left, and _dir_deg is positive to the right: hence the minus.
	var turn: float = -_dir_deg * gait
	var hips_turn: float = clampf(turn, -t.strafe_hips_max, t.strafe_hips_max)
	var leg_turn: float = turn - hips_turn
	for side: String in SIDES:
		var lu: float = u if side == "l" else fposmod(u + 0.5, 1.0)
		var thigh: float = lerpf(_key(t.walk_thigh, lu), _key(t.run_thigh, lu), run) * boost
		var knee: float = lerpf(_key(t.walk_knee, lu), _key(t.run_knee, lu), run)
		var foot: float = lerpf(_key(t.walk_foot, lu), _key(t.run_foot, lu), run)
		for pair: Array in [["leg_", Vector3(thigh, leg_turn, 0)], ["shin_", Vector3(knee, 0, 0)], ["foot_", Vector3(foot, 0, 0)]]:
			var key: String = (pair[0] as String) + side
			var still: Vector3 = pose.get(key, Vector3.ZERO)
			pose[key] = still.lerp(pair[1] as Vector3, gait)

	# Hips: bob twice a cycle (lowest just after each contact), yaw with the legs.
	var bob: float = lerpf(t.walk_bob, t.run_bob, run) * gait
	_hips_offset.y += -bob * cos(TAU * 2.0 * (u - 0.125))
	var yaw: float = -lerpf(t.walk_pelvis_yaw, t.run_pelvis_yaw, run) * gait * cos(TAU * u)
	var chest_world: float = lerpf(t.walk_chest_twist, t.run_chest_twist, run) * gait * cos(TAU * u)
	# Backpedalling leans back a little instead of forward.
	var lean: float = lerpf(t.walk_lean, t.run_lean, run) * gait * (-0.4 if _backward else 1.0)
	pose["hips"] = (pose.get("hips", Vector3.ZERO) as Vector3) + Vector3(0, yaw + hips_turn, 0)
	# The chest turns back toward the facing (the target, under lock-on).
	pose["torso"] = (pose.get("torso", Vector3.ZERO) as Vector3) + Vector3(-lean, chest_world - yaw - hips_turn * t.strafe_chest_keep, 0)
	pose["head"] = (pose.get("head", Vector3.ZERO) as Vector3) + Vector3(lean * 0.5, -chest_world * t.head_steady - hips_turn * (1.0 - t.strafe_chest_keep), 0)

	# Arms swing opposite the legs, a little late. The guard keeps its hands up.
	if not _guard:
		var keep: float = lerpf(1.0, t.stance_arm_swing, _stance_w)
		var swing: float = lerpf(t.walk_arm_swing, t.run_arm_swing, run) * gait * keep
		var elbow: float = lerpf(t.walk_elbow, t.run_elbow, run) * gait * keep
		var s: float = cos(TAU * (u - t.arm_lag))
		pose["arm_r"] = (pose["arm_r"] as Vector3) + Vector3(swing * s, 0, 0)
		pose["arm_l"] = (pose["arm_l"] as Vector3) + Vector3(-swing * s, 0, 0)
		# On top of the stance's bent elbows when it's held (zero otherwise).
		pose["forearm_r"] = (pose.get("forearm_r", Vector3.ZERO) as Vector3) + Vector3(elbow + t.elbow_swing * gait * keep * maxf(s, 0.0), 0, 0)
		pose["forearm_l"] = (pose.get("forearm_l", Vector3.ZERO) as Vector3) + Vector3(elbow + t.elbow_swing * gait * keep * maxf(-s, 0.0), 0, 0)
	return pose


## Jump and fall: tuck rising, reach down falling.
func _apply_air(pose: Dictionary) -> void:
	var t: RigAnimationTuning = tuning
	var k: float = clampf(0.5 - _air_vy / 8.0, 0.0, 1.0)  # 0 rising fast .. 1 falling fast
	var air: Dictionary = {}
	for key: String in t.air_rise_pose:
		air[key] = t.air_rise_pose[key]
	for key: String in t.air_fall_pose:
		air[key] = (air.get(key, Vector3.ZERO) as Vector3).lerp(t.air_fall_pose[key], k)
	for key: String in t.air_rise_pose:
		if not t.air_fall_pose.has(key):
			air[key] = (air[key] as Vector3).lerp(Vector3.ZERO, k)
	_lay(pose, air, 1.0)


## The dash: a held lean into the travel direction (backward dashes lean back), then
## the skid out of it.
func _apply_dash(pose: Dictionary) -> void:
	var t: RigAnimationTuning = tuning
	var f: float = _dash_t
	var k: float = 1.0
	if f < 2.0:
		k = f / 2.0
	elif f > _dash_frames:
		k = 1.0 - (f - _dash_frames) / float(t.dash_skid_frames)
	var deg: float = rad_to_deg(atan2(_vel.x, -_vel.z)) if _speed > 0.5 else 0.0
	var back: bool = absf(deg) > 110.0
	var src: Dictionary = t.dash_back_pose if back else t.dash_pose
	var turn: float = -clampf(wrapf(deg - 180.0, -180.0, 180.0) if back else deg, -t.strafe_hips_max, t.strafe_hips_max)
	var over: Dictionary = {}
	for key: String in src:
		over[key] = src[key]
	over["hips"] = (over.get("hips", Vector3.ZERO) as Vector3) + Vector3(0, turn, 0)
	over["torso"] = (over.get("torso", Vector3.ZERO) as Vector3) + Vector3(0, -turn * t.strafe_chest_keep, 0)
	_lay(pose, over, clampf(k, 0.0, 1.0))
	_hips_offset.y -= t.dash_drop * clampf(k, 0.0, 1.0)


## Lays the punch over the pose, hips first: the hips and legs run `punch_lead` frames
## ahead of the arm, the chest and head part way (energy goes up the body). Returns true
## when the pose should snap.
func _apply_punch(pose: Dictionary) -> bool:
	var t: RigAnimationTuning = tuning
	var kick_keys: Array = _kick_keys()
	if not kick_keys.is_empty():
		_apply_kick_keys(pose, kick_keys)
		return true
	var out_src: Dictionary = t.heavy_pose if _punch_heavy else t.jab_pose
	var chamber_src: Dictionary = t.heavy_chamber_pose if _punch_heavy else t.chamber_pose
	if _move_kind == "dash_jab" and not t.dash_jab_pose.is_empty():
		out_src = t.dash_jab_pose
		chamber_src = t.chamber_pose
	elif _move_kind == "knee" and not t.knee_pose.is_empty():
		out_src = t.knee_pose
		chamber_src = t.knee_chamber_pose
	elif _move_kind == "front_kick" and not t.front_kick_pose.is_empty():
		out_src = t.front_kick_pose
		chamber_src = t.front_kick_chamber_pose
	elif _move_kind == "low_kick" and not t.low_kick_pose.is_empty():
		out_src = t.low_kick_pose
		chamber_src = t.low_kick_chamber_pose
	elif _move_kind == "finisher" and not t.finisher_pose.is_empty():
		out_src = t.finisher_pose
		if not t.finisher_chamber_pose.is_empty():
			chamber_src = t.finisher_chamber_pose
	var aim_src: Dictionary = t.aim_head_pose if _punch_aim == &"head" else (t.aim_gut_pose if _punch_aim == &"gut" else {})
	if not aim_src.is_empty() and (_move_kind == "jab" or _move_kind == "heavy"):
		var aimed: Dictionary = out_src.duplicate()
		for key: String in aim_src:
			aimed[key] = (aimed.get(key, Vector3.ZERO) as Vector3) + (aim_src[key] as Vector3)
		out_src = aimed
	var out: Dictionary = _side(out_src, _punch_side)
	var chamber: Dictionary = _side(chamber_src, _punch_side)
	# A kick pulls back to a re-chambered knee before the foot comes down (the recoil).
	var recoil_src: Dictionary = t.front_kick_recoil_pose if _move_kind == "front_kick" else (t.low_kick_recoil_pose if _move_kind == "low_kick" else {})
	var recoil: Dictionary = _side(recoil_src, _punch_side)
	var keys: Dictionary = {}
	for key: String in chamber:
		keys[key] = true
	for key: String in out:
		keys[key] = true
	for key: String in recoil:
		keys[key] = true
	var snap: bool = false
	var base: Dictionary = pose.duplicate()
	for key: String in keys:
		# A kicking leg is the strike, so it runs on the arm's clock, not ahead with the hips.
		var group: String = "arm" if _is_kick() and key.ends_with("_" + _punch_side) and _lead_group(key) == "hips" and key != "hips" else _lead_group(key)
		var lead: float = float(t.punch_lead.get(group, 0.0))
		var w: Vector2 = _punch_weights(_punch_t + lead)
		# Coming back from the strike, a part that has a strike pose returns straight to
		# rest instead of swinging back through the wind-up (no loop on the way home).
		if out.has(key) and _punch_t + lead >= float(_p_startup + _p_active + _follow_frames()):
			w.x = 0.0
		var v: Vector3 = base.get(key, Vector3.ZERO)
		if chamber.has(key):
			v = v.lerp(chamber[key], w.x)
		if out.has(key):
			var wy: float = w.y
			# Arcs: on the way out the upper arm leads and the elbow opens late (a heavy's
			# big arc; a jab travels nearly straight). On the way back the elbow and shoulder
			# share the return (back_*_lag) so the fist retraces its line to the guard
			# instead of drifting on past the target or looping up.
			var back: bool = _punch_t + lead >= float(_p_startup + _p_active + _follow_frames())
			# A straight (the barrage finisher) travels on a line like a jab, not a heavy's arc.
			var lag_out: float = t.elbow_lag if _punch_heavy and _move_kind != "finisher" else t.jab_elbow_lag
			var lag_fore: float = t.back_fore_lag if back else lag_out
			var lag_arm: float = t.back_arm_lag if back else 1.0 / sqrt(lag_out)
			if key == "forearm_" + _punch_side:
				wy = pow(wy, lag_fore)
			elif key == "arm_" + _punch_side:
				wy = pow(wy, lag_arm)
			v = v.lerp(out[key], wy)
		if recoil.has(key):
			v = v.lerp(recoil[key], _kick_recoil_weight(_punch_t + lead))
		pose[key] = v
	# The arm's own clock decides snapping and the stretch frame.
	var f: float = _punch_t
	var snap_start: float = float(maxi(_p_startup - t.snap_frames, 0))
	snap = f >= snap_start and f < _p_startup + _p_active + _follow_frames()
	_punch_stiff = f < snap_start
	if f >= _p_startup - t.smear_frames and f < _p_startup and _smear_left <= 0.0 and _smear_side == "" and not _is_kick():
		_smear_side = _punch_side
		_smear_left = float(t.smear_frames)
	# Weight rocks back into the wind-up, then drives forward and down into the punch.
	var wb: Vector2 = _punch_weights(_punch_t + float(t.punch_lead.get("hips", 0.0)))
	var shift: Vector2 = t.heavy_body_shift if _punch_heavy else t.jab_body_shift
	var wind: Vector2 = t.heavy_wind_shift if _punch_heavy else t.jab_wind_shift
	if _is_kick():
		shift = t.kick_body_shift
		wind = Vector2.ZERO
	_hips_offset += Vector3(0, -shift.y, -shift.x) * wb.y
	if _move_kind == "knee":
		_hips_offset.y += t.knee_hop * wb.y - t.knee_dip * wb.x * (1.0 - wb.y)
	_hips_offset += Vector3(0, -wind.y, wind.x) * wb.x * (1.0 - wb.y)
	return snap


## Lays the grab track's pose at its clock over `pose`: between two keys each part eases
## (smoothstep) from one to the other; a part only one key names fades in or out. A track
## that ends on a pose holds it until the fight state moves on. A key is
## [frame, pose name, open hands, optional hips offset (Vector3), optional "in" ease].
func _apply_track(pose: Dictionary) -> void:
	var poses: Dictionary = tuning.grab_poses
	var prev: Array = _track[0]
	var next: Array = _track[-1]
	for i: int in _track.size() - 1:
		if _track_t >= float(_track[i][0]) and _track_t < float(_track[i + 1][0]):
			prev = _track[i]
			next = _track[i + 1]
			break
	if _track_t >= float(next[0]):
		prev = next
	var span: float = maxf(float(next[0]) - float(prev[0]), 1.0)
	var u: float = clampf((_track_t - float(prev[0])) / span, 0.0, 1.0)
	# A key marked "in" is struck: the move into it speeds up all the way (fastest at
	# contact) instead of easing to a stop.
	if next.size() > 4 and String(next[4]) == "in":
		u = u * u
	else:
		u = u * u * (3.0 - 2.0 * u)
	# A key's optional hips offset (metres: x right, y up, z back), e.g. Donut's knee dip.
	var ha: Vector3 = prev[3] if prev.size() > 3 and prev[3] is Vector3 else Vector3.ZERO
	var hb: Vector3 = next[3] if next.size() > 3 and next[3] is Vector3 else Vector3.ZERO
	_hips_offset += ha.lerp(hb, u)
	var pa: Dictionary = poses.get(String(prev[1]), {})
	var pb: Dictionary = poses.get(String(next[1]), {})
	var keys: Dictionary = {}
	for k: String in pa:
		keys[k] = true
	for k: String in pb:
		keys[k] = true
	for k: String in keys:
		var base: Vector3 = pose.get(k, Vector3.ZERO)
		var va: Vector3 = pa.get(k, base)
		var vb: Vector3 = pb.get(k, base)
		pose[k] = va.lerp(vb, u)
	_track_open = bool(prev[2]) if u < 0.5 else bool(next[2])
	# A key that raises a thigh past horizontal-ish (the knee) frees that foot.
	if _track != tuning.grabbed_track and _track != tuning.impaled_track:
		_track_free = PackedStringArray()
		for side: String in SIDES:
			if ((pa.get("leg_" + side, Vector3.ZERO) as Vector3).x > 60.0) or ((pb.get("leg_" + side, Vector3.ZERO) as Vector3).x > 60.0):
				_track_free.append(side)


## Elbow and knee fillers (CharacterModel joint copies) turn half as far as their part,
## bridging the notch a sharp bend opens.
func _turn_joint_fillers() -> void:
	for key: String in ["forearm_l", "forearm_r", "shin_l", "shin_r"]:
		var part: Node3D = rig.get(key, null)
		if part == null or not is_instance_valid(part) or not part.has_meta("joint"):
			continue
		var joint: Node3D = part.get_meta("joint")
		if is_instance_valid(joint):
			joint.position = part.position
			joint.quaternion = Quaternion.IDENTITY.slerp(part.quaternion.normalized(), 0.5)


## Motion streak: while the fist travels out (after the wind-up, up to the hit), each
## frame leaves a ghost of the forearm where it is now; the fist moves on and the
## ghosts trail behind it.
func _drop_streak() -> void:
	if _punch_side == "" or _freeze_left > 0.0:
		return
	var streaks: int = tuning.heavy_streak if _punch_heavy else tuning.jab_streak
	if _move_kind == "knee" or _is_kick():
		streaks = 0
	var snap_start: float = float(maxi(_p_startup - tuning.snap_frames, 0))
	if _streak_done < streaks and _punch_t > snap_start and _punch_t < float(_p_startup):
		_spawn_afterimage(_punch_side)
		_streak_done += 1


## The keyframe track of the kick in progress, or [] (then the kick plays the punch way:
## chamber, strike and recoil poses).
func _kick_keys() -> Array:
	if _move_kind == "front_kick":
		return tuning.front_kick_keys
	if _move_kind == "low_kick":
		return tuning.low_kick_keys
	if _move_kind == "round_kick":
		return tuning.round_kick_keys
	return []


## Track time u of punch frame f: 0..1 is the startup, 1..2 the active frames and the
## hold after them (kick_follow_frames), 2..3 the rest of the recovery. So a track keeps
## its shape when the move's frame data is tuned.
func _kick_u(f: float) -> float:
	var st: float = float(maxi(_p_startup, 1))
	var hold: float = float(maxi(_p_active + _follow_frames(), 1))
	var rest: float = maxf(float(_p_recovery - _follow_frames()), 1.0)
	if _snap_kick():
		return _snap_kick_u(_move_kind, f, st, hold, rest)
	if f < st:
		return f / st
	if f < st + hold:
		return 1.0 + (f - st) / hold
	return minf(2.0 + (f - st - hold) / rest, 3.0)


## A kick with its own speed curve and foot stop (its <kick>_chamber_frames etc. tunables).
func _snap_kick() -> bool:
	if _move_kind == "round_kick":
		return true
	return (_move_kind == "front_kick" or _move_kind == "low_kick") and not _kick_keys().is_empty()


## A mocap kick's own speed curve (see round_kick_chamber_frames in the tuning; the
## front kick has the same tunables under front_kick_): slow wind-up, a held chamber, a
## fast whip into contact, a snap back, a slow settle. `kick` is the tunables' prefix.
func _snap_kick_u(kick: String, f: float, st: float, hold: float, rest: float) -> float:
	var chamber_u: float = float(tuning.get(kick + "_chamber_u"))
	var chamber_end_u: float = float(tuning.get(kick + "_chamber_end_u"))
	var snap_u: float = float(tuning.get(kick + "_snap_u"))
	if f < st:
		var c0: float = minf(float(tuning.get(kick + "_chamber_frames")), st - 2.0)
		var c1: float = minf(c0 + float(tuning.get(kick + "_chamber_hold")), st - 1.0)
		if f < c0:
			# windup_ease < 1 front-loads the wind-up, so the chamber swing (the low kick's
			# mocap foot is fastest there) doesn't outrun the whip.
			var wind_p: float = float(tuning.get(kick + "_windup_ease")) if kick + "_windup_ease" in tuning else 1.0
			return pow(f / c0, wind_p) * chamber_u
		if f < c1:
			return lerpf(chamber_u, chamber_end_u, (f - c0) / (c1 - c0))
		# The whip into contact: whip_ease > 1 starts it slower and lands it faster (the
		# low kick's mocap foot slows into full extension; this keeps it speeding up).
		var ease_p: float = float(tuning.get(kick + "_whip_ease")) if kick + "_whip_ease" in tuning else 1.0
		return lerpf(chamber_end_u, 1.0, pow((f - c1) / (st - c1), ease_p))
	if f < st + hold:
		return 1.0 + (f - st) / hold
	var r: float = f - st - hold
	var snap: float = minf(float(tuning.get(kick + "_snap_frames")), rest - 1.0)
	if r < snap:
		return 2.0 + r / snap * snap_u
	return minf(2.0 + snap_u + (r - snap) / (rest - snap) * (1.0 - snap_u), 3.0)


## Lays the kick's keyframe track over `pose` at the current frame. Each key is
## {"u": track time, "pose": {part: degrees}, "hips": metres (x right, y up, z back),
## "heel": 0..1, "turn": degrees}; a part or value a key leaves out is the stance there.
## Between keys every value follows one smooth curve through all of them (a cubic with
## Catmull-Rom tangents), so the knee and the shin move together instead of in steps.
func _apply_kick_keys(pose: Dictionary, keys: Array) -> void:
	_kick_exact = true
	var u: float = _kick_u(_punch_t)
	var times: PackedFloat32Array = []
	for k: Dictionary in keys:
		times.append(float(k.get("u", 0.0)))
	var parts: Dictionary = {}
	for k: Dictionary in keys:
		for key: String in _side(k.get("pose", {}), _punch_side):
			parts[key] = true
	var base: Dictionary = pose.duplicate()
	for key: String in parts:
		var vals: Array = []
		for k: Dictionary in keys:
			vals.append(_side(k.get("pose", {}), _punch_side).get(key, base.get(key, Vector3.ZERO)))
		pose[key] = _track_curve(times, vals, u)
	var hips_vals: Array = []
	var heel_vals: Array = []
	var turn_vals: Array = []
	var mirror: float = 1.0 if _punch_side == "r" else -1.0
	for k: Dictionary in keys:
		var h: Vector3 = k.get("hips", Vector3.ZERO)
		hips_vals.append(Vector3(h.x * mirror, h.y, h.z))
		heel_vals.append(Vector3(float(k.get("heel", 0.0)), 0, 0))
		turn_vals.append(Vector3(float(k.get("turn", 0.0)), 0, 0))
	_hips_offset += _track_curve(times, hips_vals, u) as Vector3
	_kick_heel = clampf((_track_curve(times, heel_vals, u) as Vector3).x, 0.0, 1.0)
	_kick_turn = (_track_curve(times, turn_vals, u) as Vector3).x * mirror
	if _snap_kick():
		_kick_pull(_move_kind, u)
	if _move_kind == "round_kick":
		# The kicking side's hand moves clear of the knee as it re-chambers.
		var arm: String = "arm_" + _punch_side
		var aw: float = 0.0
		if u > 1.8 and u < 2.7:
			aw = smoothstep(1.8, 2.05, u) if u < 2.05 else 1.0 - smoothstep(2.35, 2.7, u)
		var off: Vector3 = tuning.round_kick_arm_clear
		off = Vector3(off.x, off.y * mirror, off.z * mirror)
		pose[arm] = (pose.get(arm, Vector3.ZERO) as Vector3) + off * aw


## Stops a mocap kick's foot at the opponent's body instead of sinking into it: when the
## opponent stands closer than the foot reaches, the hips draw back by the overlap (only
## back, never forward), easing in through the whip and out through the snap back.
## `kick` is the tunables' prefix (round_kick_foot_reach, front_kick_foot_reach...).
func _kick_pull(kick: String, u: float) -> void:
	if not look_enabled or _rig_root == null:
		return
	var to: Vector3 = look_target - _rig_root.global_position
	to.y = 0.0
	var room: float = to.length() - float(tuning.get(kick + "_contact_depth"))
	var over: float = maxf(float(tuning.get(kick + "_foot_reach")) - room, 0.0)
	var w: float = 0.0
	var u0: float = float(tuning.get(kick + "_chamber_end_u"))
	var u3: float = 2.0 + float(tuning.get(kick + "_snap_u"))
	if u > u0 and u < u3:
		w = smoothstep(u0, 1.0, u) if u < 1.0 else (1.0 - smoothstep(2.0, u3, u) if u > 2.0 else 1.0)
	_hips_offset.z += minf(over, float(tuning.get(kick + "_pull_max"))) * w


## Value at time u of a smooth curve through vals at times (sorted): cubic Hermite with
## monotone tangents (_track_tangent), flat at both ends; holds the end values outside.
## Monotone so the curve never swings past a key: a knee that opens to -6 and holds there
## must not overshoot into a backwards bend on the way.
static func _track_curve(times: PackedFloat32Array, vals: Array, u: float) -> Vector3:
	var n: int = times.size()
	if n == 0:
		return Vector3.ZERO
	if u <= times[0]:
		return vals[0]
	if u >= times[n - 1]:
		return vals[n - 1]
	var i: int = 0
	while i < n - 2 and u >= times[i + 1]:
		i += 1
	var t0: float = times[i]
	var t1: float = times[i + 1]
	var dt: float = maxf(t1 - t0, 0.0001)
	var p0: Vector3 = vals[i]
	var p1: Vector3 = vals[i + 1]
	var m0: Vector3 = _track_tangent(times, vals, i)
	var m1: Vector3 = _track_tangent(times, vals, i + 1)
	var s: float = (u - t0) / dt
	var s2: float = s * s
	var s3: float = s2 * s
	return p0 * (2 * s3 - 3 * s2 + 1) + m0 * dt * (s3 - 2 * s2 + s) + p1 * (-2 * s3 + 3 * s2) + m1 * dt * (s3 - s2)


## Tangent at key i, per axis: Catmull-Rom, but zero at a turning point or a flat side and
## capped at 3x the smaller neighbouring slope (Fritsch-Carlson), so no axis overshoots.
static func _track_tangent(times: PackedFloat32Array, vals: Array, i: int) -> Vector3:
	var n: int = times.size()
	if i <= 0 or i >= n - 1:
		return Vector3.ZERO
	var a: Vector3 = ((vals[i] as Vector3) - (vals[i - 1] as Vector3)) / maxf(times[i] - times[i - 1], 0.0001)
	var b: Vector3 = ((vals[i + 1] as Vector3) - (vals[i] as Vector3)) / maxf(times[i + 1] - times[i], 0.0001)
	var m: Vector3 = ((vals[i + 1] as Vector3) - (vals[i - 1] as Vector3)) / maxf(times[i + 1] - times[i - 1], 0.0001)
	for ax: int in 3:
		if a[ax] * b[ax] <= 0.0:
			m[ax] = 0.0
		else:
			var cap: float = 3.0 * minf(absf(a[ax]), absf(b[ax]))
			m[ax] = clampf(m[ax], -cap, cap)
	return m


## How far a kick's recoil pose is laid on at punch frame f: rises over kick_recoil_frames
## after the hold at contact, then fades out by kick_recoil_end of the way to the end.
func _kick_recoil_weight(f: float) -> float:
	var hold_end: float = float(_p_startup + _p_active + _follow_frames())
	var g: float = f - hold_end
	if g < 0.0:
		return 0.0
	var rise: float = maxf(tuning.kick_recoil_frames, 1.0)
	var fade_end: float = maxf((float(_frames_total()) - hold_end) * tuning.kick_recoil_end, rise + 1.0)
	if g < rise:
		var k: float = g / rise
		return 1.0 - (1.0 - k) * (1.0 - k)
	var k2: float = clampf((g - rise) / (fade_end - rise), 0.0, 1.0)
	return 1.0 - k2 * k2 * (3.0 - 2.0 * k2)


func _is_kick() -> bool:
	return _move_kind == "front_kick" or _move_kind == "low_kick" or _move_kind == "round_kick"


func _follow_frames() -> int:
	if _move_kind == "round_kick":
		return tuning.round_kick_follow_frames
	if _snap_kick():
		return int(tuning.get(_move_kind + "_follow_frames"))
	if _is_kick():
		return tuning.kick_follow_frames
	return tuning.heavy_follow_frames if _punch_heavy else tuning.follow_frames


## Lays a reaction pose over the pose with overlap: see `_reaction_k`.
func _apply_timed(pose: Dictionary, over: Dictionary, f: float, total: float, hold: int) -> void:
	for key: String in over:
		var k: float = _reaction_k(key, f, total, float(hold))
		pose[key] = (pose.get(key, Vector3.ZERO) as Vector3).lerp(over[key], k)


## How far down the body's chain a part is: hips and legs drive (0), then the chest, the
## upper arms, the head and forearms, the hands last.
static func _chain_rank(key: String) -> float:
	if key == "torso":
		return 1.0
	if key.begins_with("arm_"):
		return 2.0
	if key == "head" or key.begins_with("forearm_"):
		return 3.0
	if key.begins_with("hand_"):
		return 4.0
	return 0.0


## Weight (0..1, a little over for the head snap) of a reaction pose on one part at frame
## f. The reaction lands on the whole body at once (the contact pose is what hitstop
## holds), then every part holds, leaves fast and settles slowly, each link down the chain
## `overlap_frames` later than the one before, so the arms and head drag behind the hips.
## The head whips past its pose as the body stops, then settles.
func _reaction_k(key: String, f: float, total: float, hold: float) -> float:
	var t: RigAnimationTuning = tuning
	var start: float = hold + t.overlap_frames * _chain_rank(key)
	var r: float = clampf((f - start) / maxf(total - start, 1.0), 0.0, 1.0)
	r = pow(r, t.reaction_tail_warp)
	var k: float = 1.0 - r * r * (3.0 - 2.0 * r)
	# Moving hold: through the hold the reaction keeps carrying a little further, so the
	# pose drifts instead of freezing, then eases home.
	k *= 1.0 + t.reaction_creep * clampf(f / maxf(start, 1.0), 0.0, 1.0)
	if key == "head" and t.head_snap_frames > 0.0:
		k += t.head_snap_overshoot * sin(PI * clampf(f / t.head_snap_frames, 0.0, 1.0)) * k
	return k


## Moving hold: slow, out-of-step sways on the chest, head and upper arms, so no pose
## ever freezes solid.
func _drift(pose: Dictionary) -> void:
	var t: RigAnimationTuning = tuning
	if t.hold_drift <= 0.0:
		return
	var w: float = TAU * t.hold_drift_hz * _time
	var a: float = t.hold_drift
	var add: Dictionary = {
		"torso": Vector3(sin(w) * 0.6, sin(w * 0.73 + 1.0), sin(w * 0.51 + 2.0) * 0.8) * a,
		"head": Vector3(sin(w * 0.87 + 0.5), sin(w * 0.61 + 2.5) * 1.4, sin(w * 0.43 + 1.2)) * a,
		"arm_l": Vector3(sin(w * 1.13 + 0.3), 0, sin(w * 0.79 + 1.7) * 0.6) * a,
		"arm_r": Vector3(sin(w * 1.07 + 2.1), 0, sin(w * 0.83 + 0.4) * 0.6) * a,
	}
	for key: String in add:
		pose[key] = (pose.get(key, Vector3.ZERO) as Vector3) + add[key]


## Impact squash: the struck torso and head flatten along the hit and bulge sideways, then
## rebound past rest (a damped wobble). Only the meshes scale, about their joints, so the
## limbs hanging off them stay put.
func _apply_squash() -> void:
	var t: RigAnimationTuning = tuning
	var a: float = 0.0
	if _squash_t >= 0.0:
		var u: float = _squash_t / maxf(t.hit_squash_frames, 1.0)
		a = _squash_amp * exp(-3.0 * u) * cos(TAU * t.hit_squash_wobble_hz * _squash_t / FPS) * (1.0 - u)
	_squash_part("torso", a * t.hit_squash_torso)
	_squash_part("head", a * t.hit_squash_head)


func _squash_part(part: String, a: float) -> void:
	if not rig.has(part) or not is_instance_valid(rig[part]):
		return
	var mesh: Node3D = (rig[part] as Node3D).get_node_or_null("Mesh") as Node3D
	if mesh == null:
		return
	if not mesh.has_meta("rest_position"):
		mesh.set_meta("rest_position", mesh.position)
	var rest: Vector3 = mesh.get_meta("rest_position")
	var s := Vector3(1.0 + tuning.hit_squash_bulge * a, 1.0, 1.0 - a)
	mesh.scale = s
	mesh.position = rest * s


## Which lead group a part is in (punch_lead keys: hips, torso, head, arm).
static func _lead_group(key: String) -> String:
	if key == "hips" or key.begins_with("leg_") or key.begins_with("shin_") or key.begins_with("foot_"):
		return "hips"
	if key == "torso" or key == "head":
		return key
	return "arm"


## Chamber and extension weights at punch frame f: wind up into the chamber, snap out
## (ease-in: slow out of the chamber, fast to the hit), hold through active and the
## follow-through frames, then ease back.
func _punch_weights(f: float) -> Vector2:
	var t: RigAnimationTuning = tuning
	var startup: float = float(_p_startup)
	var snap_start: float = float(maxi(_p_startup - t.snap_frames, 0))
	var hold_end: float = startup + _p_active + _follow_frames()
	if f < snap_start:
		# Anticipation: ease out into the wind-up, then hold it until the snap.
		var share: float = t.heavy_wind_share if _punch_heavy else t.jab_wind_share
		if _is_kick():
			share = t.kick_wind_share
		var wind: float = maxf(snap_start * share, 1.0)
		var k: float = clampf(f / wind, 0.0, 1.0)
		# Moving hold: once wound up, keep coiling a little deeper until the snap, so the
		# held anticipation never freezes.
		var creep: float = t.wind_creep * clampf((f - wind) / maxf(snap_start - wind, 1.0), 0.0, 1.0)
		return Vector2(1.0 - (1.0 - k) * (1.0 - k) + creep, 0.0)
	if f < startup:
		var k: float = (f - snap_start) / maxf(startup - snap_start, 1.0)
		return Vector2(1.0 + t.wind_creep * (1.0 - k), k * k)
	if f < hold_end:
		# Moving hold at contact: the body keeps driving through the target a little.
		var hk: float = (f - startup) / maxf(hold_end - startup, 1.0)
		return Vector2(1.0, 1.0 + t.contact_creep * hk)
	# Recovery in two beats: a quick recoil off the target (anime snap), then the weight
	# settles home slow-in, slow-out (Sifu), instead of one constant-speed drift.
	var span: float = maxf(float(_frames_total()) - hold_end, 1.0)
	var rf: float = minf(t.recoil_frames, span * 0.5)
	var g: float = f - hold_end
	var top: float = 1.0 + t.contact_creep
	var e: float
	if g < rf:
		var k: float = g / maxf(rf, 1.0)
		e = top - (top - (1.0 - t.recoil_share)) * (1.0 - (1.0 - k) * (1.0 - k))
	else:
		var r: float = clampf((g - rf) / maxf(span - rf, 1.0), 0.0, 1.0)
		e = (1.0 - t.recoil_share) * (1.0 - r * r * (3.0 - 2.0 * r))
	return Vector2(minf(e, 1.0), e)


## The stretch frame: the punching forearm stretches along its length just before the
## hit, then snaps back (an anime smear).
func _apply_smear(frames: float) -> void:
	for side: String in SIDES:
		var key: String = "forearm_" + side
		if rig.has(key) and is_instance_valid(rig[key]):
			var s: float = tuning.smear_stretch if (_smear_side == side and _smear_left > 0.0) else 1.0
			(rig[key] as Node3D).scale = Vector3(1.0, s, 1.0)
	if _smear_left > 0.0:
		_smear_left -= frames
	if _smear_left <= 0.0:
		_smear_side = ""
		_smear_left = 0.0


## Lays the barrage over the pose.
## Each arm runs its own cycle (snap out, a contact frame, ease back toward the chamber),
## the two arms half a cycle apart so one fist is always driving out while the other comes
## home. Every punch picks its own aim, reach and rhythm, and the chest rocks toward the
## extended arm on a spring, so the flurry never reads as one punch on a loop.
func _apply_barrage(pose: Dictionary) -> void:
	var t: RigAnimationTuning = tuning
	while _barrage_t >= _barrage_next_t:
		_barrage_index += 1
		var side_new: String = "r" if _barrage_index % 2 == 0 else "l"
		_barrage_prev[side_new] = _barrage_start.get(side_new, -1000.0)
		_barrage_start[side_new] = _barrage_next_t
		_barrage_aim[side_new] = _barrage_index
		_barrage_next_t += _barrage_interval(_barrage_index + 1)
	_lay(pose, t.barrage_pose, 1.0)
	# Both arms chambered, but the body stays square to the target: the chamber poses'
	# hip and chest twist belongs to single punches (laid on both sides it turned the
	# whole flurry off line, fists punching past the opponent).
	for side: String in SIDES:
		var ch: Dictionary = _side(t.chamber_pose, side)
		for key: String in ch:
			if key.ends_with("_" + side):
				pose[key] = ch[key]
	var ext: Dictionary = {}
	for side: String in SIDES:
		var e: float = 0.0
		var n: int = int(_barrage_aim.get(side, -1))
		if n >= 0:
			# A punch that sets off before the last one is home takes over from it smoothly.
			var e_new: float = _barrage_ext(_barrage_t - float(_barrage_start[side]))
			# A new punch starts from where the last one's retract stopped, not the chamber.
			if float(_barrage_prev.get(side, -1000.0)) > -1000.0:
				e_new = (1.0 - t.barrage_retract) + t.barrage_retract * e_new
			e = maxf(e_new, _barrage_ext(_barrage_t - float(_barrage_prev.get(side, -1000.0)), true))
		ext[side] = e
		_barrage_ext_now[side] = e
		if e <= 0.0:
			continue
		# Low-discrepancy steps: one arm's punches never repeat a spot, a reach, a hook.
		var r1: float = fposmod(n * 0.381966, 1.0) * 2.0 - 1.0
		var r2: float = fposmod(n * 0.276393 + 0.3, 1.0) * 2.0 - 1.0
		var r3: float = fposmod(n * 0.618034 + 0.1, 1.0)
		var spread: Vector2 = t.clash_spread if _clash else t.barrage_spread
		var mirror: float = 1.0 if side == "r" else -1.0
		var reach: float = 1.0 - t.barrage_reach_var * r3
		var jab: Dictionary = _side(t.jab_pose, side)
		var out: Dictionary = {}
		for key: String in ["arm_", "forearm_", "hand_"]:
			var k: String = key + side
			if jab.has(k):
				out[k] = jab[k]
		var ak: String = "arm_" + side
		if out.has(ak):
			out[ak] = (out[ak] as Vector3) + Vector3(r1 * spread.x, 0, r2 * spread.y * mirror)
		# A shorter punch keeps more bend in the elbow (a tight hook, not a stiff arm).
		var fk: String = "forearm_" + side
		if out.has(fk) and pose.has(fk):
			out[fk] = (out[fk] as Vector3).lerp(pose[fk] as Vector3, 1.0 - reach)
		_lay(pose, out, e)
	# The shoulders drive each punch: the chest turns and rolls toward the arm that's out,
	# the hips counter a little, and the head bobs with each landing fist.
	# Drive from the newest punch, not the arm difference: with both arms often out at
	# once the difference stays near zero and the chest barely turns.
	var lead: String = "r" if float(_barrage_start.get("r", -1e9)) >= float(_barrage_start.get("l", -1e9)) else "l"
	var drive: float = (1.0 if lead == "r" else -1.0) * float(ext[lead])
	var landing: float = maxf(float(ext["r"]), float(ext["l"]))
	pose["torso"] = (pose.get("torso", Vector3.ZERO) as Vector3) + Vector3(-t.barrage_rock * 0.25 * landing, t.barrage_rock * drive, t.barrage_rock * 0.35 * drive)
	pose["hips"] = (pose.get("hips", Vector3.ZERO) as Vector3) + Vector3(0, -t.barrage_rock * 0.35 * drive, 0)
	pose["head"] = (pose.get("head", Vector3.ZERO) as Vector3) + Vector3(t.barrage_head_bob * landing, -t.barrage_rock * t.barrage_head_steady * drive, 0)
	_hips_offset += Vector3(0, -t.jab_body_shift.y, -t.jab_body_shift.x * (0.7 + 0.3 * landing))
	# Lean into range: when the opponent stands beyond arm's length, the body drives
	# forward and pitches over the front foot until the fists land on them, instead of
	# punching air.
	var lean: float = _barrage_lean()
	if lean > 0.0:
		_hips_offset += Vector3(0, -lean * 0.25, -lean)
		pose["torso"] = (pose.get("torso", Vector3.ZERO) as Vector3) + Vector3(-t.barrage_lean_pitch * lean, 0, 0)
		pose["head"] = (pose.get("head", Vector3.ZERO) as Vector3) + Vector3(t.barrage_lean_pitch * lean * 0.6, 0, 0)


## The rig has no collarbone, so in a barrage the punching shoulder itself slides forward
## (and a touch in) with its fist: the punch comes from the shoulder, not a stiff arm.
func _reach_shoulders() -> void:
	for side: String in SIDES:
		var key: String = "arm_" + side
		if not rig.has(key) or not is_instance_valid(rig[key]) or not _rest_pos.has(key):
			continue
		var e: float = float(_barrage_ext_now.get(side, 0.0)) if _barrage else 0.0
		var inward: float = 1.0 if side == "r" else -1.0
		var rest: Vector3 = _rest_pos[key]
		(rig[key] as Node3D).position = rest + Vector3(-inward * 0.25, 0.1, -1.0) * tuning.barrage_shoulder_reach * e


## Metres the barrage leans forward to reach the opponent (look target): 0 within
## barrage_contact_range, up to barrage_max_lean.
func _barrage_lean() -> float:
	var t: RigAnimationTuning = tuning
	if not look_enabled or t.barrage_max_lean <= 0.0:
		return 0.0
	var me: Vector3 = _world_xf().origin
	var d: float = Vector2(look_target.x - me.x, look_target.z - me.z).length()
	return clampf(d - t.barrage_contact_range, 0.0, t.barrage_max_lean)


## The side whose barrage fist reaches full reach this frame (once per punch), or "": the
## afterimage is left where the fist lands, so the fan shows the hits, not the chamber.
func _barrage_contact_side() -> String:
	var out_f: float = maxf(float(tuning.barrage_out_frames), 1.0)
	for side: String in SIDES:
		var n: int = int(_barrage_aim.get(side, -1))
		if n < 0 or int(_barrage_imaged.get(side, -1)) == n:
			continue
		if _barrage_t - float(_barrage_start[side]) >= out_f:
			_barrage_imaged[side] = n
			return side
	return ""


## Frames until barrage punch n goes out after punch n - 1: the base period, nudged by a
## repeating uneven pattern so the rhythm stutters like hands, not like a motor.
func _barrage_interval(n: int) -> float:
	var t: RigAnimationTuning = tuning
	var pattern: Array[float] = [0.0, 0.5, -0.5, 1.0, -0.5, 0.0, -1.0, 0.5]
	return maxf(float(t.barrage_period) + t.barrage_rhythm * pattern[n % pattern.size()], 2.0)


## One barrage arm's extension (0 chamber .. 1 full reach) a frames after it set off:
## snaps out with an ease-out (fast off the chamber, slowing into the hit), holds the
## contact, then eases back in-out toward the chamber.
func _barrage_ext(a: float, returning: bool = false) -> float:
	var t: RigAnimationTuning = tuning
	var out_f: float = maxf(float(t.barrage_out_frames), 1.0)
	if a < 0.0:
		return 0.0
	if returning and a < out_f + t.barrage_contact_frames:
		return 0.0
	if a < out_f:
		var k: float = a / out_f
		return 1.0 - (1.0 - k) * (1.0 - k)
	a -= out_f + t.barrage_contact_frames
	if a < 0.0:
		return 1.0
	var r: float = clampf(a / maxf(t.barrage_back_frames, 1.0), 0.0, 1.0)
	# The fist only comes part of the way home (pistons from a half-bent arm), so the
	# arms spend most of the flurry punched out.
	return 1.0 - t.barrage_retract * r * r * (3.0 - 2.0 * r)


func _apply_hit(pose: Dictionary) -> void:
	var t: RigAnimationTuning = tuning
	var frames: float = float(t.hit_heavy_frames if _hit_heavy else t.hit_frames)
	var hold: float = float(t.hit_hold_frames)
	var k: float = _reaction_k("hips", _hit_t, frames, hold)
	var size: float = t.hit_heavy_scale if _hit_heavy else 1.0
	# Three takes in turn: straight back, then turned and tilted one way, then the other
	# (a little smaller, so the straight one reads as the big hit).
	var take: int = _hit_take
	var turn: float = 0.0 if take == 0 else (1.0 if take == 1 else -1.0)
	var twist: float = t.hit_twist * turn
	var roll: float = t.hit_variant_roll * turn
	if take != 0:
		size *= t.hit_variant_scale
	var legs: bool = _hit_zone == &"legs" and not t.hit_legs_pose.is_empty()
	var body: bool = (_hit_zone == &"gut" or _hit_zone == &"legs") and not legs
	var over: Dictionary = t.hit_pose
	if legs:
		over = t.hit_legs_pose
	elif body and not t.hit_body_pose.is_empty():
		over = t.hit_body_pose
	elif _hit_zone == &"chest" and not t.hit_chest_pose.is_empty():
		over = t.hit_chest_pose
	for key: String in over:
		var add: Vector3 = over[key]
		add.x *= _hit_sign
		pose[key] = (pose.get(key, Vector3.ZERO) as Vector3) + add * _reaction_k(key, _hit_t, frames, hold) * size
	pose["torso"] = (pose.get("torso", Vector3.ZERO) as Vector3) + Vector3(0, twist, twist * 0.3) * _reaction_k("torso", _hit_t, frames, hold)
	pose["head"] = (pose.get("head", Vector3.ZERO) as Vector3) + Vector3(0, twist * 0.6, roll) * _reaction_k("head", _hit_t, frames, hold)
	# The hips are shoved back (forward when hit from behind) and down.
	var push: Vector2 = t.hit_heavy_push if _hit_heavy else t.hit_push
	if body:
		# Folding over the blow: the hips are driven back and the knees give more.
		push = Vector2(push.x * t.hit_body_push_scale, push.y + t.hit_body_sink)
	elif legs:
		# The leg is knocked out from under: the hips drop, barely pushed back.
		push = Vector2(push.x * t.hit_legs_push_scale, push.y + t.hit_legs_sink)
	_hips_offset += Vector3(0, -push.y, push.x * _hit_sign) * k


func _apply_block(pose: Dictionary) -> void:
	var t: RigAnimationTuning = tuning
	var k: float = 1.0 - clampf(_block_t / float(t.block_frames), 0.0, 1.0)
	k = k * k
	var size: float = 1.6 if _block_heavy else 1.0
	for key: String in t.block_pose:
		pose[key] = (pose.get(key, Vector3.ZERO) as Vector3) + (t.block_pose[key] as Vector3) * k * size
	_hips_offset += Vector3(0, 0, t.block_push * size) * k


## During hitstop the struck body shivers (a few mm side to side each frame).
func _hitstop_shake() -> void:
	if _hit_t < 0.0 or not rig.has("hips") or not is_instance_valid(rig["hips"]):
		return
	var hips: Node3D = rig["hips"]
	var s: float = tuning.hitstop_shake * (1.6 if _hit_heavy else 1.0)
	var flip: float = 1.0 if int(_freeze_left * 120.0) % 2 == 0 else -1.0
	hips.position = (_rest_pos["hips"] as Vector3) + _hips_pos + Vector3(s * flip, 0, 0)


func _frames_total() -> int:
	return _p_startup + _p_active + _p_recovery


## Blends `over` into `pose` by weight k (parts `over` leaves out are untouched).
static func _lay(pose: Dictionary, over: Dictionary, k: float) -> void:
	for key: String in over:
		var a: Vector3 = pose.get(key, Vector3.ZERO)
		pose[key] = a.lerp(over[key] as Vector3, k)


## Right-hand poses as given; for the left hand, swap sides and mirror yaw and roll.
static func _side(right_pose: Dictionary, side: String) -> Dictionary:
	if side == "r":
		return right_pose
	var out: Dictionary = {}
	for key: String in right_pose:
		var v: Vector3 = right_pose[key]
		var k: String = key
		if key.ends_with("_r"):
			k = key.trim_suffix("_r") + "_l"
		elif key.ends_with("_l"):
			k = key.trim_suffix("_l") + "_r"
		out[k] = Vector3(v.x, -v.y, -v.z)
	return out


## Cyclic Catmull-Rom through evenly spaced keys (u in 0..1).
static func _key(keys: PackedFloat32Array, u: float) -> float:
	var n: int = keys.size()
	if n == 0:
		return 0.0
	var x: float = fposmod(u, 1.0) * n
	var i: int = int(x)
	var f: float = x - i
	var p0: float = keys[(i - 1 + n) % n]
	var p1: float = keys[i % n]
	var p2: float = keys[(i + 1) % n]
	var p3: float = keys[(i + 2) % n]
	return 0.5 * ((2.0 * p1) + (-p0 + p2) * f + (2.0 * p0 - 5.0 * p1 + 4.0 * p2 - p3) * f * f + (-p0 + 3.0 * p1 - 3.0 * p2 + p3) * f * f * f)


# --- Look at the opponent ----------------------------------------------------------

## Points the head at `look_target` (world), whatever the body is doing.
func look_at_point(world_point: Vector3) -> void:
	look_target = world_point
	look_enabled = true


func stop_looking() -> void:
	look_enabled = false


## Fades the look in and out, smooths where it points, and turns the chest part of the
## way (laid into the pose, so the spring smooths it).
func _look_chest(pose: Dictionary, dt: float) -> void:
	var t: RigAnimationTuning = tuning
	var want: float = 0.0
	if look_enabled and _rig_root != null:
		want = t.look_hit_weight if _hit_t >= 0.0 else 1.0
	_look_w = move_toward(_look_w, want, t.look_fade * dt)
	# A grab track poses the head itself (the headbutt, a head thrown back).
	if _track_t >= 0.0:
		_look_w = 0.0
	if _look_w <= 0.0 or _rig_root == null:
		return
	var local: Vector3 = _world_xf().affine_inverse() * look_target
	var head_y: float = (_in_rig(rig["head"]).origin.y if rig.has("head") else 1.6)
	var yaw: float = rad_to_deg(atan2(-local.x, -local.z))  # + = to the left (+Y turns left)
	var flat: float = Vector2(local.x, local.z).length()
	var pitch: float = rad_to_deg(atan2(local.y - head_y, maxf(flat, 0.01)))
	var k: float = minf(t.look_rate * dt, 1.0)
	_look_yaw = lerpf(_look_yaw, yaw, k)
	_look_pitch = lerpf(_look_pitch, pitch, k)
	var chest: float = clampf(_look_yaw * t.look_chest_share, -t.look_chest_max, t.look_chest_max) * _look_w
	pose["torso"] = (pose.get("torso", Vector3.ZERO) as Vector3) + Vector3(0, chest, 0)


## After posing: turn the head so it faces the target from wherever the chest ended up
## (punch twists, strafing, recoil), within its neck limits.
func _look_head() -> void:
	var t: RigAnimationTuning = tuning
	if _look_w <= 0.0 or not rig.has("head") or not is_instance_valid(rig["head"]):
		return
	var head: Node3D = rig["head"]
	# The smoothed look direction, in rig space, then in the chest's frame.
	var dir_rig: Vector3 = Basis(Vector3.UP, deg_to_rad(_look_yaw)) * Basis(Vector3.RIGHT, deg_to_rad(_look_pitch)) * Vector3.FORWARD
	var parent: Basis = _parent_rig_basis(head)
	var d: Vector3 = parent.inverse() * dir_rig
	var yaw: float = clampf(rad_to_deg(atan2(-d.x, -d.z)), -t.look_head_yaw, t.look_head_yaw)
	var pitch: float = clampf(rad_to_deg(atan2(d.y, Vector2(d.x, d.z).length())), -t.look_head_pitch, t.look_head_pitch)
	var cur: Vector3 = head.rotation_degrees
	head.rotation_degrees = cur.lerp(Vector3(pitch, yaw, cur.z), _look_w)


# --- Feet: planting, stepping, leg IK -------------------------------------------------
#
# Each foot has a lock: a spot on the ground (world space) and a yaw. While walking,
# a foot locks when its keyed position touches down and lets go when it lifts, so the
# small mismatch between the cycle and the real speed can't slide it. Standing, both
# feet stay locked and step (a quick lifted arc) when the keyed stance moves too far
# from them: turning on the spot, attack lunges, being pushed. Knockback, the dash and
# the air let go. A two-bone solve then bends thigh and shin to put the ankle on its
# target, and the foot keeps its locked heading flat on the ground.

func _plant_feet(dt: float, gait: float) -> void:
	if _ankle_rest_y == 0.0 or not rig.has("hips"):
		return
	var t: RigAnimationTuning = tuning
	var world: Transform3D = _world_xf()
	var to_rig: Transform3D = world.affine_inverse()
	var root_yaw: float = _yaw_of(world.basis)
	var scale: float = world.basis.get_scale().y
	var ground_y: float = world.origin.y + _ankle_rest_y * scale
	var skid: bool = _hit_t >= 0.0 or (_stunned and _speed > 0.3) or (_dash_t >= 0.0 and _dash_t >= _dash_frames)
	# The dash glides low: the back foot skids along the ground while the front knee
	# drives forward (only the air and lying down let both feet go).
	var glide: bool = _dash_t >= 0.0 and _dash_t < _dash_frames and not _airborne and plant_feet
	var free: bool = _airborne or not plant_feet
	var standing: bool = gait < 0.15 and not free and not glide
	var solves: Array = []
	var stepping_side: String = ""
	for side: String in SIDES:
		if float((_feet[side] as Dictionary)["step"]) >= 0.0:
			stepping_side = side
	# Lunging (an attack stepping in, a shove): the back foot drags along the ground and
	# the front foot steps ahead to where the body is going.
	var world_vel: Vector3 = world.basis * _vel
	var drag_side: String = ""
	if (standing or glide) and not skid and _speed > t.drag_speed and _has_leg("l") and _has_leg("r"):
		var dir_w: Vector3 = world_vel.normalized()
		var al: float = (world * _in_rig(rig["foot_l"]).origin).dot(dir_w)
		var ar: float = (world * _in_rig(rig["foot_r"]).origin).dot(dir_w)
		drag_side = "l" if al < ar else "r"
		if stepping_side == drag_side:
			(_feet[drag_side] as Dictionary)["step"] = -1.0
			stepping_side = ""
	# The flying knee's or a kick's leg leaves the ground (the punch side's rear leg, mirrored).
	var knee_leg: String = ""
	if (_move_kind == "knee" or _is_kick()) and _punch_side != "":
		knee_leg = _punch_side
	for side: String in SIDES:
		if not _has_leg(side):
			continue
		var ft: Dictionary = _feet[side]
		if side == knee_leg or (_track_t >= 0.0 and side in _track_free):
			ft["planted"] = false
			ft["step"] = -1.0
			ft["w"] = maxf(0.0, float(ft["w"]) - t.release_rate * 2.0 * dt)
			var fkw: Vector3 = world * _in_rig(rig["foot_" + side]).origin
			# A kick's track can swing the foot through the floor (a mocap kicker who winds
			# up from another stance, the hips turning before the foot lifts): it stays on
			# the ground there instead, sliding along it until the track lifts it.
			var under: bool = _kick_exact and side == knee_leg and fkw.y < ground_y
			if float(ft["w"]) > 0.0 or under:
				var goal: Vector3 = fkw.lerp(ft["lock"] as Vector3, float(ft["w"]))
				if under:
					goal.y = ground_y
				solves.append([side, to_rig * goal, 0.0, float(ft["yaw"]) - root_yaw, 0.0])
			continue
		var fk_rig: Vector3 = _in_rig(rig["foot_" + side]).origin
		var fk: Vector3 = world * fk_rig
		var fk_ground: Vector3 = Vector3(fk.x, ground_y, fk.z)
		var fk_yaw: float = root_yaw + _yaw_of(_in_rig(rig["foot_" + side]).basis)
		var fk_vel: Vector3 = Vector3.ZERO
		if bool(ft["have_prev"]):
			fk_vel = (fk_rig - (ft["prev"] as Vector3)) / dt
		ft["prev"] = fk_rig
		ft["have_prev"] = true
		var w: float = float(ft["w"])
		var target: Vector3 = fk
		var flat: float = 0.0
		if glide and side == drag_side:
			ft["planted"] = true
			ft["step"] = -1.0
			ft["lock"] = fk_ground
			ft["yaw"] = fk_yaw
			w = minf(1.0, w + t.plant_rate * dt)
			flat = 1.0
			target = fk.lerp(fk_ground, w)
		elif free or glide:
			ft["planted"] = false
			ft["step"] = -1.0
			w = maxf(0.0, w - t.release_rate * dt)
			target = fk.lerp(ft["lock"] as Vector3, w)
		elif standing:
			# A kick's support foot stays put (no stepping) and can rise onto its toes.
			var support: bool = _kick_exact and _punch_side != "" and side != _punch_side
			var dragging: bool = side == drag_side and not support
			if not bool(ft["planted"]) or skid or dragging:
				ft["planted"] = true
				ft["lock"] = fk_ground
				ft["yaw"] = fk_yaw
			var st: float = float(ft["step"])
			if st < 0.0 and stepping_side == "" and not skid and not dragging and not support:
				var off: float = Vector2(fk.x - (ft["lock"] as Vector3).x, fk.z - (ft["lock"] as Vector3).z).length()
				var turned: float = absf(rad_to_deg(wrapf(fk_yaw - float(ft["yaw"]), -PI, PI)))
				var reach: float = t.step_distance * (0.6 if drag_side != "" else 1.0)
				if off > reach * scale or turned > t.step_turn:
					st = 0.0
					ft["from"] = ft["lock"]
					ft["from_yaw"] = ft["yaw"]
					stepping_side = side
			if st >= 0.0:
				st += dt * FPS
				var s: float = clampf(st / float(t.step_frames), 0.0, 1.0)
				var e: float = s * s * (3.0 - 2.0 * s)
				# Aim where the keyed foot will be when the step lands, if the body is moving.
				var ahead: Vector3 = fk_ground + Vector3(world_vel.x, 0.0, world_vel.z) * (1.0 - s) * float(t.step_frames) / FPS
				var p: Vector3 = (ft["from"] as Vector3).lerp(ahead, e)
				p.y += t.step_height * scale * sin(PI * s)
				ft["lock"] = Vector3(p.x, ground_y, p.z)
				ft["yaw"] = lerp_angle(float(ft["from_yaw"]), fk_yaw, e)
				target = p
				if s >= 1.0:
					st = -1.0
					ft["lock"] = fk_ground
					ft["yaw"] = fk_yaw
			else:
				target = ft["lock"]
				if skid or dragging:
					target = fk_ground
			ft["step"] = st
			w = minf(1.0, w + t.plant_rate * dt)
			flat = 1.0
			target = fk.lerp(target, w)
			if support:
				target.y += _kick_heel * t.kick_heel_lift * scale
				flat = 1.0 - _kick_heel
			if st < 0.0:
				# A planted foot the body has lunged away from skids after it along the
				# ground; it never hangs in the air on a straight leg (that leg pops bent
				# the frame it comes back in reach).
				var kept: Vector3 = _keep_in_reach(side, target, world, to_rig, dt)
				if not kept.is_equal_approx(target):
					ft["lock"] = Vector3(kept.x, ground_y, kept.z)
					target = kept
		else:
			# Walking: lock at touchdown, let go as the foot lifts or swings forward.
			ft["step"] = -1.0
			var h: float = fk.y - ground_y
			var dir: Vector3 = _vel.normalized() if _speed > 0.01 else Vector3.FORWARD
			var along: float = fk_vel.dot(dir) + _speed  # foot speed over the ground, along travel
			if bool(ft["planted"]):
				var stretch: float = ((ft["lock"] as Vector3) - fk_ground).length()
				if h > t.release_height * scale or along > 0.5 * _speed + 0.3 or stretch > t.max_lock_stretch * scale:
					ft["planted"] = false
			elif h < t.plant_height * scale and along < 0.35 * _speed + 0.1:
				ft["planted"] = true
				ft["lock"] = fk_ground
				ft["yaw"] = fk_yaw
			if bool(ft["planted"]):
				w = minf(1.0, w + t.plant_rate * dt)
			else:
				w = maxf(0.0, w - t.release_rate * dt)
			target = fk.lerp(ft["lock"] as Vector3, w)
		ft["w"] = w
		if w <= 0.0001 and flat <= 0.0:
			continue
		var yaw_out: float = float(ft["yaw"]) - root_yaw
		if _kick_exact and _punch_side != "" and side != _punch_side:
			yaw_out += deg_to_rad(_kick_turn)
		solves.append([side, to_rig * target, w * flat, yaw_out, w if flat > 0.0 else 0.0])
	_drop_pelvis(solves, dt)
	for sv: Array in solves:
		_solve_leg(sv[0], sv[1], sv[2], sv[3])


## `target` (world) pulled in along the ground until the leg can reach it, allowing for as
## much as the pelvis can drop by this frame.
func _keep_in_reach(side: String, target: Vector3, world: Transform3D, to_rig: Transform3D, dt: float) -> Vector3:
	var a: Vector3 = _in_rig(rig["leg_" + side]).origin
	var lab: float = (_in_rig(rig["shin_" + side]).origin - a).length()
	var lcb: float = (_in_rig(rig["foot_" + side]).origin - _in_rig(rig["shin_" + side]).origin).length()
	var reach: float = (lab + lcb) * 0.97 * (1.0 - tuning.ik_soft * 0.5)
	var to_units: float = 1.0 / maxf(world.basis.get_scale().y, 0.0001)
	var drop: float = minf(tuning.max_pelvis_drop * to_units, _pelvis_drop + tuning.pelvis_rate * to_units * dt)
	var tr: Vector3 = to_rig * target
	var v: float = maxf(a.y - drop - tr.y, 0.0)
	if v >= reach:
		return target
	var h_max: float = sqrt(reach * reach - v * v)
	var h: Vector2 = Vector2(tr.x - a.x, tr.z - a.z)
	if h.length() <= h_max:
		return target
	h = h.normalized() * h_max
	return world * Vector3(a.x + h.x, tr.y, a.z + h.y)


## When a planted foot is out of reach (a wide lunge, a thigh swung far by a pose), the
## hips come down until it reaches, instead of the foot hanging in the air. Smoothed so
## the body settles rather than pops.
func _drop_pelvis(solves: Array, dt: float) -> void:
	var need: float = 0.0
	for sv: Array in solves:
		var w: float = sv[4]
		if w <= 0.0:
			continue
		var side: String = sv[0]
		var target: Vector3 = sv[1]
		var a: Vector3 = _in_rig(rig["leg_" + side]).origin
		var lab: float = (_in_rig(rig["shin_" + side]).origin - _in_rig(rig["leg_" + side]).origin).length()
		var lcb: float = (_in_rig(rig["foot_" + side]).origin - _in_rig(rig["shin_" + side]).origin).length()
		var reach: float = (lab + lcb) * 0.97
		var h: float = Vector2(target.x - a.x, target.z - a.z).length()
		if h >= reach:
			h = reach * 0.999
		var v: float = a.y - target.y
		need = maxf(need, (v - sqrt(reach * reach - h * h)) * w)
	# Rig space is the model's own units: metres divide by the rig's world scale.
	var to_units: float = 1.0 / maxf(_world_xf().basis.get_scale().y, 0.0001)
	need = clampf(need, 0.0, tuning.max_pelvis_drop * to_units)
	_pelvis_drop = move_toward(_pelvis_drop, need, tuning.pelvis_rate * to_units * dt)
	if _pelvis_drop > 0.0 and rig.has("hips") and is_instance_valid(rig["hips"]):
		(rig["hips"] as Node3D).position.y -= _pelvis_drop


static func _yaw_of(b: Basis) -> float:
	var z: Vector3 = b.orthonormalized().z
	return atan2(z.x, z.z)


## Two-bone IK in rig space: bends the knee (about its own hinge) so hip-to-ankle is the
## right length, turns the thigh so the ankle lands on `target`, then sets the foot's
## heading to `foot_yaw` and flat (blended by `flat_w`) or leaves its keyed world angle.
func _solve_leg(side: String, target: Vector3, flat_w: float, foot_yaw: float) -> void:
	var leg: Node3D = rig["leg_" + side]
	var shin: Node3D = rig["shin_" + side]
	var foot: Node3D = rig["foot_" + side]
	var foot_rig_before: Basis = _in_rig(foot).basis.orthonormalized()
	var a: Vector3 = _in_rig(leg).origin
	var b_xf: Transform3D = _in_rig(shin)
	var b: Vector3 = b_xf.origin
	var c: Vector3 = _in_rig(foot).origin
	var lab: float = (b - a).length()
	var lcb: float = (c - b).length()
	if lab < 0.001 or lcb < 0.001:
		return
	# Soft IK: near full reach the leg eases toward straight instead of snapping there
	# (a two-bone chain's knee angle races as it nears straight, which reads as a pop).
	var reach: float = lab + lcb
	var d: float = (target - a).length()
	var soft: float = reach * tuning.ik_soft
	if soft > 0.0 and d > reach - soft:
		d = reach - soft + soft * (1.0 - exp(-(d - (reach - soft)) / soft))
	var lat: float = clampf(d, absf(lab - lcb) + 0.001, reach * 0.999)
	# Knee: interior angle now and wanted, turned about the shin's hinge (its X axis).
	var v1: Vector3 = (a - b).normalized()
	var v2: Vector3 = (c - b).normalized()
	var now: float = acos(clampf(v1.dot(v2), -1.0, 1.0))
	var want: float = acos(clampf((lab * lab + lcb * lcb - lat * lat) / (2.0 * lab * lcb), -1.0, 1.0))
	# Turning the shin further -X (a deeper bend) always closes the knee, so the turn is
	# want - now. (Reading the bend's direction off the bones fails when the leg is near
	# straight: the sign is noise there, the knee flipped backwards, got clamped straight
	# and stayed stuck until it popped bent again.)
	var bend: float = want - now
	shin.rotate_object_local(Vector3.RIGHT, bend)
	# Never bend the knee the wrong way (shin -X is a bent knee).
	if shin.rotation.x > 0.02:
		shin.rotation.x = 0.02
	# Thigh: swing the hip-to-ankle line onto hip-to-target.
	c = _in_rig(foot).origin
	var from: Vector3 = (c - a).normalized()
	var to: Vector3 = (target - a).normalized()
	if from.cross(to).length() > 0.00001:
		var q: Quaternion = Quaternion(from, to)
		var leg_parent: Basis = _parent_rig_basis(leg)
		var leg_rig: Basis = leg_parent * leg.basis
		var new_rig: Basis = Basis(q) * leg_rig
		leg.basis = leg_parent.inverse() * new_rig
	# Foot: keep its keyed angle in the world, or lie flat along its locked heading.
	var flat: Basis = Basis(Vector3.UP, foot_yaw)
	var goal: Basis = Basis(Quaternion(foot_rig_before).slerp(Quaternion(flat), clampf(flat_w, 0.0, 1.0)))
	var shin_rig: Basis = _in_rig(shin).basis.orthonormalized()
	foot.basis = shin_rig.inverse() * goal


## A part's parent's rotation in the rig root's space.
func _parent_rig_basis(node: Node3D) -> Basis:
	var p: Node = node.get_parent()
	if p == _rig_root or not (p is Node3D):
		return Basis.IDENTITY
	return _in_rig(p as Node3D).basis.orthonormalized()


# --- Afterimages ----------------------------------------------------------------

## A ghost of the forearm and fist (single strikes) or of the whole arm (the barrage, so
## the flurry reads as many arms, not as stray fists).
func _spawn_afterimage(side: String, whole_arm: bool = false) -> void:
	var part: Node3D = rig.get(("arm_" if whole_arm else "forearm_") + side, null)
	if part == null or _rig_root == null:
		return
	var copy: Node3D = part.duplicate() as Node3D
	copy.set_script(null)
	copy.transform = _in_rig(part)
	_make_ghost(copy)
	_rig_root.add_child(copy)
	afterimages.push_front(copy)
	_image_age.push_front(0.0)
	while afterimages.size() > tuning.afterimage_max:
		_drop_last_afterimage()
	_fade_afterimages()


func _age_afterimages(frames: float) -> void:
	for i: int in _image_age.size():
		_image_age[i] += frames
	while not _image_age.is_empty() and _image_age[-1] >= tuning.afterimage_life:
		_drop_last_afterimage()
	_fade_afterimages()


func _fade_afterimages() -> void:
	for i: int in afterimages.size():
		var mat: StandardMaterial3D = afterimages[i].get_meta("fade") as StandardMaterial3D
		mat.albedo_color.a = afterimage_alpha(i)


## One see-through material per copy (vertex colours, like the voxel meshes), so the
## fade works on every renderer, including Compatibility.
func _make_ghost(copy: Node3D) -> void:
	var mat := StandardMaterial3D.new()
	mat.vertex_color_use_as_albedo = true
	mat.vertex_color_is_srgb = true
	mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mat.albedo_color = Color(1, 1, 1, tuning.afterimage_alpha)
	copy.set_meta("fade", mat)
	for g: Node in copy.find_children("*", "GeometryInstance3D", true, false):
		(g as GeometryInstance3D).material_override = mat
		(g as GeometryInstance3D).cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF


## One detached ghost fist somewhere in the wall in front of the chest, at full reach,
## pointing at the target. Positions step through a low-discrepancy sequence so the wall
## fills evenly instead of clumping.
func _spawn_wall_fist() -> void:
	var t: RigAnimationTuning = tuning
	_wall_n += 1
	var side: String = "r" if _wall_n % 2 == 0 else "l"
	var hand: Node3D = rig.get("hand_" + side, null)
	var arm_l: Node3D = rig.get("arm_l", null)
	var arm_r: Node3D = rig.get("arm_r", null)
	if hand == null or arm_l == null or arm_r == null or _rig_root == null:
		return
	var sl: Vector3 = _in_rig(arm_l).origin
	var sr: Vector3 = _in_rig(arm_r).origin
	var reach: float = _arm_length(side)
	var centre: Vector3 = (sl + sr) * 0.5 + Vector3(0, -t.barrage_wall_drop, -reach)
	var u: float = fposmod(_wall_n * 0.754877, 1.0) * 2.0 - 1.0
	var v: float = fposmod(_wall_n * 0.569840, 1.0) * 2.0 - 1.0
	var w: float = fposmod(_wall_n * 0.381966, 1.0)
	var spread: Vector2 = t.barrage_wall_size
	var copy: Node3D = hand.duplicate() as Node3D
	copy.set_script(null)
	var b := Basis(Vector3.RIGHT, deg_to_rad(90.0)) * Basis(Vector3.UP, deg_to_rad(u * 25.0))
	copy.transform = Transform3D(b, centre + Vector3(u * spread.x, v * spread.y, -w * t.barrage_wall_depth))
	_make_ghost(copy)
	(copy.get_meta("fade") as StandardMaterial3D).albedo_color.a = t.barrage_wall_alpha
	_rig_root.add_child(copy)
	wall_fists.push_back(copy)
	_wall_age.push_back(0.0)


## Shoulder to knuckles, from the rig's rest layout.
func _arm_length(side: String) -> float:
	var n: float = 0.0
	for key: String in ["forearm_" + side, "hand_" + side]:
		n += (_rest_pos.get(key, Vector3.ZERO) as Vector3).length()
	return n * 1.15


func _age_wall(frames: float) -> void:
	var life: float = maxf(tuning.barrage_wall_life, 1.0)
	var i: int = 0
	while i < wall_fists.size():
		_wall_age[i] += frames
		var img: Node3D = wall_fists[i]
		if _wall_age[i] >= life or not is_instance_valid(img):
			if is_instance_valid(img):
				if img.is_inside_tree():
					img.queue_free()
				else:
					img.free()
			wall_fists.remove_at(i)
			_wall_age.remove_at(i)
			continue
		# Each fist snaps forward as it fades: a punch seen only at its end.
		img.position.z -= tuning.barrage_wall_drive * frames
		var mat: StandardMaterial3D = img.get_meta("fade") as StandardMaterial3D
		mat.albedo_color.a = tuning.barrage_wall_alpha * (1.0 - _wall_age[i] / life)
		i += 1


func _drop_last_afterimage() -> void:
	var img: Node3D = afterimages.pop_back()
	_image_age.pop_back()
	if is_instance_valid(img):
		if img.is_inside_tree():
			img.queue_free()
		else:
			img.free()


func _clear_afterimages() -> void:
	while not afterimages.is_empty():
		_drop_last_afterimage()


## A part's transform in the rig root's space (works outside the scene tree too).
func _in_rig(node: Node3D) -> Transform3D:
	var xf: Transform3D = node.transform
	var p: Node = node.get_parent()
	while p != null and p != _rig_root and p is Node3D:
		xf = (p as Node3D).transform * xf
		p = p.get_parent()
	return xf
