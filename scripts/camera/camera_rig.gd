class_name CameraRig
extends Node3D
## Third-person orbit camera for the local player. Mouse and right stick both steer it.
## Its yaw is what "forward" means for movement input.

@export var tuning: CameraTuning

var yaw: float = 0.0
var pitch: float = 0.0
## While set, the camera swings to look past the player at this target, and the mouse
## only tilts it.
var lock_target: Node3D = null

## While true (and not locked on), the camera swings to _recenter_yaw, behind the player.
var _recentering: bool = false
var _recenter_yaw: float = 0.0
var _shake: float = 0.0
var _side: float = 0.0

var _target: Node3D

@onready var _arm: SpringArm3D = $SpringArm3D
@onready var _camera: Camera3D = $SpringArm3D/Camera3D


func activate(target: Node3D, owner_body: CollisionObject3D) -> void:
	_target = target
	top_level = true
	pitch = deg_to_rad(tuning.default_pitch_deg)
	_arm.spring_length = tuning.distance
	_arm.add_excluded_object(owner_body.get_rid())
	_camera.current = true
	Input.mouse_mode = Input.MOUSE_MODE_CAPTURED


func _exit_tree() -> void:
	if _target != null:
		Input.mouse_mode = Input.MOUSE_MODE_VISIBLE


func _unhandled_input(event: InputEvent) -> void:
	if _target == null:
		return
	if event is InputEventMouseMotion and Input.mouse_mode == Input.MOUSE_MODE_CAPTURED:
		var motion := event as InputEventMouseMotion
		# Locked on, the camera frames the fight by itself and the mouse is ignored.
		if lock_target == null:
			yaw -= motion.relative.x * tuning.mouse_sensitivity
			pitch -= motion.relative.y * tuning.mouse_sensitivity
			if motion.relative.length_squared() > 4.0:
				_recentering = false
	elif event.is_action_pressed(&"release_mouse"):
		Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	elif event is InputEventMouseButton and event.is_pressed() and Input.mouse_mode != Input.MOUSE_MODE_CAPTURED:
		Input.mouse_mode = Input.MOUSE_MODE_CAPTURED


func _process(delta: float) -> void:
	if _target == null:
		return
	if not is_instance_valid(lock_target):
		lock_target = null
	var stick: Vector2 = Input.get_vector(&"look_left", &"look_right", &"look_up", &"look_down")
	if lock_target != null:
		_frame_lock_target(delta)
	else:
		if stick.length_squared() > 0.04:
			_recentering = false
		if _recentering:
			yaw = lerp_angle(yaw, _recenter_yaw, 1.0 - exp(-tuning.recenter_rate * delta))
			pitch = lerpf(pitch, deg_to_rad(tuning.default_pitch_deg), 1.0 - exp(-tuning.recenter_rate * delta))
			if absf(angle_difference(yaw, _recenter_yaw)) < 0.01:
				_recentering = false
		yaw -= stick.x * tuning.stick_sensitivity * delta
		pitch -= stick.y * tuning.stick_sensitivity * delta
	yaw = wrapf(yaw, -PI, PI)
	pitch = clampf(pitch, deg_to_rad(tuning.pitch_min_deg), deg_to_rad(tuning.pitch_max_deg))
	global_position = _target.global_position + Vector3.UP * tuning.height
	rotation = Vector3(pitch, yaw, 0.0)
	# Shake: a quick random nudge that dies away.
	_shake = maxf(0.0, _shake - delta * tuning.shake_decay)
	# Locked on, the camera slides right so your own body doesn't hide the opponent.
	var side_goal: float = tuning.lock_side_offset if lock_target != null else 0.0
	_side = lerpf(_side, side_goal, 1.0 - exp(-6.0 * delta))
	_camera.h_offset = _side + randf_range(-1.0, 1.0) * _shake * 0.25
	_camera.v_offset = randf_range(-1.0, 1.0) * _shake * 0.25


## Locked on: turn toward the opponent and tilt down to keep both fighters in shot.
## Up close the turn slows, so a dash past you doesn't whip the view round.
func _frame_lock_target(delta: float) -> void:
	_recentering = false
	var pivot: Vector3 = _target.global_position + Vector3.UP * tuning.height
	var aim: Vector3 = lock_target.global_position + Vector3.UP * tuning.lock_aim_height
	var to: Vector3 = aim - pivot
	var flat: float = Vector2(to.x, to.z).length()
	if flat > 0.1:
		var rate: float = tuning.lock_turn_rate * lock_turn_scale(flat, tuning)
		yaw = lerp_angle(yaw, atan2(-to.x, -to.z), 1.0 - exp(-rate * delta))
	pitch = lerpf(pitch, lock_goal_pitch(to, tuning), 1.0 - exp(-tuning.lock_pitch_rate * delta))


## Fraction of the full lock-on turn rate at this flat distance: slower up close.
static func lock_turn_scale(flat_distance: float, t: CameraTuning) -> float:
	return clampf(flat_distance / t.lock_near_distance, t.lock_near_turn_scale, 1.0)


## The camera tilt (radians) that frames an opponent at `to` from the camera pivot.
static func lock_goal_pitch(to: Vector3, t: CameraTuning) -> float:
	var flat: float = maxf(Vector2(to.x, to.z).length(), 0.1)
	var goal: float = atan2(to.y, flat) + deg_to_rad(t.lock_pitch_bias_deg)
	return clampf(goal, deg_to_rad(t.lock_pitch_min_deg), deg_to_rad(t.lock_pitch_max_deg))


## Swings the camera behind the player (to this yaw), Souls-style, when lock-on finds nobody.
func recenter(goal_yaw: float) -> void:
	_recenter_yaw = goal_yaw
	_recentering = true


## The point the camera looks out from, for line-of-sight checks.
func eye_position() -> Vector3:
	return _camera.global_position


## Shakes the camera (strength about 0.1 for a light hit, 0.3 for a heavy one).
func shake(strength: float) -> void:
	_shake = maxf(_shake, strength)
