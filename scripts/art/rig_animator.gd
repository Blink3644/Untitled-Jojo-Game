class_name RigAnimator
extends Node
## Poses a converted character's 15-part voxel rig from code: idle breathing, a guard
## stance, walk and run from move speed, jab and heavy punches from frame data, a
## barrage with afterimages, hit recoil and hitstop. Works on any converted model,
## because it only turns the part nodes at their joints.
##
## Each frame it builds a target pose (part -> Euler degrees, plus a hips offset) and
## moves each part toward it at `smooth_rate` (head and hands slower, so they trail).
## Punch extension, barrage punches and hit recoil snap with no smoothing, so hits read.
##
## Use: add as a child, call setup_from_model(character_model) (or setup(rig) with
## your own nodes), then set_move_speed / set_guard / play_punch / ... All numbers come
## from `tuning` (res://data/animation/rig_animation_default.tres).
## The player drives it from its fight state (Player._animate).

const DEFAULT_TUNING: String = "res://data/animation/rig_animation_default.tres"
const FPS: float = 60.0
const TRAILING: PackedStringArray = ["head", "hand_l", "hand_r"]
## Legs follow their keys tightly: smoothing at the walk cycle's speed would shrink the
## stride and slide the planted foot.
const LEGS: PackedStringArray = ["leg_l", "leg_r", "shin_l", "shin_r", "foot_l", "foot_r"]

@export var tuning: RigAnimationTuning

## Part key (VoxelParts.PART_NAMES) -> Node3D. Missing parts are skipped.
var rig: Dictionary = {}
## Locomotion cycle position, in cycles (u = fract(phase); 0 = left foot contact).
var phase: float = 0.0
## Keeps the cycle where it is (for posed previews and tests).
var hold_phase: bool = false
## Live afterimage copies, newest first.
var afterimages: Array[Node3D] = []

var _speed: float = 0.0
var _guard: bool = false
var _time: float = 0.0
var _freeze_left: float = 0.0
var _rest_pos: Dictionary = {}
var _target: Dictionary = {}
var _hips_offset: Vector3 = Vector3.ZERO
var _rig_root: Node3D = null
# Punch state: side "l"/"r" or "" when idle; clock in 60 fps frames.
var _punch_side: String = ""
var _punch_heavy: bool = false
var _punch_t: float = 0.0
## Frame data of the punch in progress (from tuning, or given to play_move).
var _p_startup: int = 0
var _p_active: int = 0
var _p_recovery: int = 0
var _barrage: bool = false
var _barrage_t: float = 0.0
var _barrage_index: int = -1
var _image_age: Array[float] = []
var _hit_t: float = -1.0
var _hit_sign: float = 1.0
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
	_rig_root = null
	for key: String in rig:
		var n: Node3D = rig[key]
		_rest_pos[key] = n.position
	var top: Node3D = rig.get("hips", rig.get("torso", null))
	if top == null and not rig.is_empty():
		top = rig.values()[0]
	if top != null and top.get_parent() is Node3D:
		_rig_root = top.get_parent() as Node3D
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


func set_move_speed(metres_per_second: float) -> void:
	_speed = maxf(metres_per_second, 0.0)


func set_guard(on: bool) -> void:
	_guard = on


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
func play_move(side: String, heavy: bool, startup: int, active: int, recovery: int) -> void:
	if side != "l" and side != "r":
		return
	_barrage = false
	_start_punch(side, heavy, maxi(startup, 1), maxi(active, 1), maxi(recovery, 1))


## Drops any punch or barrage (for when the fighter is hit out of a move).
func cancel_moves() -> void:
	_punch_side = ""
	_barrage = false


func _start_punch(side: String, heavy: bool, startup: int, active: int, recovery: int) -> void:
	_punch_side = side
	_punch_heavy = heavy
	_punch_t = 0.0
	_p_startup = startup
	_p_active = active
	_p_recovery = recovery


func start_barrage() -> void:
	if _barrage:
		return
	_barrage = true
	_barrage_t = 0.0
	_barrage_index = -1


func stop_barrage() -> void:
	_barrage = false


## Recoil from a hit, from the front or from behind. Snaps, then eases back.
func hit(from_front: bool) -> void:
	_hit_t = 0.0
	_hit_sign = 1.0 if from_front else -1.0


## Hitstop: holds the pose and every clock for this long.
func freeze(seconds: float) -> void:
	_freeze_left = maxf(_freeze_left, seconds)


func is_busy() -> bool:
	return _punch_side != "" or _barrage


## Frames since the current punch started (0 when none).
func punch_frame() -> int:
	return int(_punch_t + 0.0001) if _punch_side != "" else 0


## The pose a part is heading for this frame, in degrees.
func target_rotation(part: String) -> Vector3:
	return _target.get(part, Vector3.ZERO)


func afterimage_alpha(index: int) -> float:
	if index < 0 or index >= _image_age.size():
		return 0.0
	return tuning.afterimage_alpha * clampf(1.0 - _image_age[index] / float(tuning.afterimage_life), 0.0, 1.0)


func step(dt: float) -> void:
	if dt <= 0.0 or tuning == null:
		return
	var frames: float = dt * FPS
	if _freeze_left > 0.0:
		_freeze_left -= dt
		if _hit_t != 0.0:
			return
		# A fresh hit shows its recoil at once; then hitstop holds it.
		frames = 0.0
	else:
		_time += dt
	if not hold_phase and _speed > 0.0 and frames > 0.0:
		phase += cycle_rate() * dt

	var pose: Dictionary = _base_pose()
	var snap: bool = false
	if _punch_side != "":
		# Advance first, so the pose shown after N frames is frame N of the move.
		_punch_t += frames
		if _punch_t >= _frames_total():
			_punch_side = ""
		else:
			snap = _apply_punch(pose)
	var new_barrage_punch: bool = false
	if _barrage:
		new_barrage_punch = _apply_barrage(pose)
		snap = true
		_barrage_t += frames
	if _hit_t >= 0.0:
		_apply_hit(pose)
		snap = true
		_hit_t += frames
		if _hit_t >= tuning.hit_frames:
			_hit_t = -1.0

	_target = pose
	# Legs and the hips bob follow tightly while walking; standing poses (guard) keep the
	# softer smoothing.
	var gait_rate: float = lerpf(tuning.smooth_rate, tuning.leg_rate, clampf(_speed / tuning.walk_speed, 0.0, 1.0))
	for key: String in rig:
		if not is_instance_valid(rig[key]):
			continue  # the model reloaded and setup() wasn't called again
		var n: Node3D = rig[key]
		var goal: Vector3 = pose.get(key, Vector3.ZERO)
		if snap:
			n.rotation_degrees = goal
		else:
			var rate: float = tuning.smooth_rate
			if key in TRAILING:
				rate = tuning.trail_rate
			elif key in LEGS:
				rate = gait_rate
			n.rotation_degrees = n.rotation_degrees.lerp(goal, minf(rate * dt, 1.0))
	if rig.has("hips") and is_instance_valid(rig["hips"]):
		var hips: Node3D = rig["hips"]
		var goal_pos: Vector3 = (_rest_pos["hips"] as Vector3) + _hips_offset
		# The bob is part of the gait, so it follows as tightly as the legs.
		hips.position = goal_pos if snap else hips.position.lerp(goal_pos, minf(gait_rate * dt, 1.0))

	# Fists close to fight (guard, punches, barrage) and open otherwise.
	_set_fists(_guard or _punch_side != "" or _barrage)

	_age_afterimages(frames)
	if new_barrage_punch:
		_spawn_afterimage("r" if _barrage_index % 2 == 0 else "l")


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


## Metres the left ankle moves backward per cycle while it's planted (lowest, within 2%
## of the leg's length of the lowest point), for one set of leg keys, from the rig's own
## joint offsets. Hips yaw and foot roll are left out: they barely move the ankle along
## the walk. 0 when the rig has no leg.
func stance_travel(thigh_keys: PackedFloat32Array, knee_keys: PackedFloat32Array, bob: float) -> float:
	if not (rig.has("leg_l") and rig.has("shin_l") and rig.has("foot_l")):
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


## Idle or guard, with locomotion laid in by speed.
func _base_pose() -> Dictionary:
	var t: RigAnimationTuning = tuning
	var pose: Dictionary = {}
	_hips_offset = Vector3.ZERO
	# How much of a stride: grows to a full walk, then blends walk -> run.
	var stride: float = clampf(_speed / t.walk_speed, 0.0, 1.0)
	var run: float = clampf((_speed - t.walk_speed) / (t.run_speed - t.walk_speed), 0.0, 1.0)
	var u: float = fposmod(phase, 1.0)

	# Idle breathing: chest pitch, arms hang slightly out.
	var breath: float = sin(TAU * _time / t.breath_period) * t.breath_degrees
	pose["torso"] = Vector3(breath, 0, 0)
	pose["arm_l"] = Vector3(0, 0, -t.arm_hang_out)
	pose["arm_r"] = Vector3(0, 0, t.arm_hang_out)

	if _guard:
		for key: String in t.guard_pose:
			pose[key] = t.guard_pose[key]
		pose["torso"] = (pose.get("torso", Vector3.ZERO) as Vector3) + Vector3(breath, 0, 0)
		_hips_offset.y = -t.guard_drop

	if stride <= 0.0:
		return pose

	# Legs: keyed curves, the right leg half a cycle behind the left.
	var boost: float = _stride_boost()  # the thigh swings wider when sprinting
	for side: String in ["l", "r"]:
		var lu: float = u if side == "l" else fposmod(u + 0.5, 1.0)
		var thigh: float = lerpf(_key(t.walk_thigh, lu), _key(t.run_thigh, lu), run) * boost
		var knee: float = lerpf(_key(t.walk_knee, lu), _key(t.run_knee, lu), run)
		var foot: float = lerpf(_key(t.walk_foot, lu), _key(t.run_foot, lu), run)
		for pair: Array in [["leg_", Vector3(thigh, 0, 0)], ["shin_", Vector3(knee, 0, 0)], ["foot_", Vector3(foot, 0, 0)]]:
			var key: String = (pair[0] as String) + side
			var still: Vector3 = pose.get(key, Vector3.ZERO)
			pose[key] = still.lerp(pair[1] as Vector3, stride)

	# Hips: bob twice a cycle (lowest just after each contact), yaw with the legs.
	var bob: float = lerpf(t.walk_bob, t.run_bob, run) * stride
	_hips_offset.y += -bob * cos(TAU * 2.0 * (u - 0.125))
	var yaw: float = -lerpf(t.walk_pelvis_yaw, t.run_pelvis_yaw, run) * stride * cos(TAU * u)
	var chest_world: float = lerpf(t.walk_chest_twist, t.run_chest_twist, run) * stride * cos(TAU * u)
	var lean: float = lerpf(t.walk_lean, t.run_lean, run) * stride
	pose["hips"] = (pose.get("hips", Vector3.ZERO) as Vector3) + Vector3(0, yaw, 0)
	pose["torso"] = (pose.get("torso", Vector3.ZERO) as Vector3) + Vector3(-lean, chest_world - yaw, 0)
	pose["head"] = (pose.get("head", Vector3.ZERO) as Vector3) + Vector3(lean * 0.5, -chest_world * t.head_steady, 0)

	# Arms swing opposite the legs, a little late. The guard keeps its hands up.
	if not _guard:
		var swing: float = lerpf(t.walk_arm_swing, t.run_arm_swing, run) * stride
		var elbow: float = lerpf(t.walk_elbow, t.run_elbow, run) * stride
		var s: float = cos(TAU * (u - t.arm_lag))
		pose["arm_r"] = (pose["arm_r"] as Vector3) + Vector3(swing * s, 0, 0)
		pose["arm_l"] = (pose["arm_l"] as Vector3) + Vector3(-swing * s, 0, 0)
		pose["forearm_r"] = Vector3(elbow + t.elbow_swing * stride * maxf(s, 0.0), 0, 0)
		pose["forearm_l"] = Vector3(elbow + t.elbow_swing * stride * maxf(-s, 0.0), 0, 0)
	return pose


## Lays the punch over the pose. Returns true when the pose should snap.
func _apply_punch(pose: Dictionary) -> bool:
	var t: RigAnimationTuning = tuning
	var startup: int = _p_startup
	var active: int = _p_active
	var out: Dictionary = _side(t.heavy_pose if _punch_heavy else t.jab_pose, _punch_side)
	var chamber: Dictionary = _side(t.chamber_pose, _punch_side)
	var f: float = _punch_t
	var snap_start: float = float(maxi(startup - t.snap_frames, 0))
	if f < snap_start:
		# Anticipation: wind back into the chamber (smoothed, so it reads as a load-up).
		_lay(pose, chamber, 1.0)
		return false
	if f < startup:
		# The snap: chamber -> extension, ease-in (slow out of the chamber, fast to the hit).
		var k: float = (f - snap_start) / maxf(float(startup) - snap_start, 1.0)
		_lay(pose, chamber, 1.0)
		_lay(pose, out, k * k)
		return true
	if f < startup + active:
		_lay(pose, out, 1.0)
		return true
	# Recovery: ease back out of the extension toward the base pose.
	var r: float = (f - startup - active) / float(_frames_total() - startup - active)
	_lay(pose, out, (1.0 - r) * (1.0 - r))
	return false


## Lays the barrage over the pose. Returns true on the frame a new punch goes out.
func _apply_barrage(pose: Dictionary) -> bool:
	var t: RigAnimationTuning = tuning
	var index: int = int(_barrage_t / float(t.barrage_period))
	var local: float = _barrage_t - index * t.barrage_period
	var side: String = "r" if index % 2 == 0 else "l"
	_lay(pose, t.barrage_pose, 1.0)
	_lay(pose, _side(t.chamber_pose, "l"), 1.0)
	_lay(pose, _side(t.chamber_pose, "r"), 1.0)
	# Both arms come back to the chamber between punches; only the punching arm goes out.
	var out: Dictionary = {}
	var jab: Dictionary = _side(t.jab_pose, side)
	for key: String in ["arm_", "forearm_", "hand_"]:
		var k: String = key + side
		if jab.has(k):
			out[k] = jab[k]
	# Each fist lands somewhere new (pitch, yaw), so the afterimages fan out.
	var k: String = "arm_" + side
	if out.has(k):
		# Low-discrepancy steps: one arm's punches (every other index) never repeat a spot.
		var r1: float = fposmod(index * 0.381966, 1.0) * 2.0 - 1.0
		var r2: float = fposmod(index * 0.276393 + 0.3, 1.0) * 2.0 - 1.0
		out[k] = (out[k] as Vector3) + Vector3(r1 * t.barrage_spread.x, 0, r2 * t.barrage_spread.y * (1.0 if side == "r" else -1.0))
	_lay(pose, out, 1.0 if local < t.barrage_out_frames else 0.0)
	var jitter: float = sin(_barrage_t * 1.7) * t.barrage_jitter
	pose["torso"] = (pose.get("torso", Vector3.ZERO) as Vector3) + Vector3(0, jitter, jitter * 0.3)
	pose["hips"] = (pose.get("hips", Vector3.ZERO) as Vector3) + Vector3(0, -jitter * 0.5, 0)
	var fresh: bool = index != _barrage_index
	_barrage_index = index
	return fresh


func _apply_hit(pose: Dictionary) -> void:
	var k: float = 1.0 - clampf(_hit_t / float(tuning.hit_frames), 0.0, 1.0)
	k = k * k * (3.0 - 2.0 * k)  # smoothstep: holds the recoil, then settles
	for key: String in tuning.hit_pose:
		var add: Vector3 = tuning.hit_pose[key]
		add.x *= _hit_sign
		pose[key] = (pose.get(key, Vector3.ZERO) as Vector3) + add * k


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


# --- Afterimages ----------------------------------------------------------------

func _spawn_afterimage(side: String) -> void:
	var forearm: Node3D = rig.get("forearm_" + side, null)
	if forearm == null or _rig_root == null:
		return
	var copy: Node3D = forearm.duplicate() as Node3D
	copy.set_script(null)
	copy.transform = _in_rig(forearm)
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
