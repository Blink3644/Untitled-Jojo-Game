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
## Dev (--record-side): films the duel from the side so both fighters stay in view, for
## review videos. Only while locked on.
var film_side: bool = false

var _shake: float = 0.0
var _side: float = 0.0
## Which side --record-side films from (+1 / -1).
var _film_sign: float = 1.0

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
		if lock_target == null:
			yaw -= motion.relative.x * tuning.mouse_sensitivity
		pitch -= motion.relative.y * tuning.mouse_sensitivity
	elif event is InputEventMouseButton and event.is_pressed() and Input.mouse_mode != Input.MOUSE_MODE_CAPTURED \
			and not PauseMenu.is_open:
		Input.mouse_mode = Input.MOUSE_MODE_CAPTURED


func _process(delta: float) -> void:
	if _target == null:
		return
	if not is_instance_valid(lock_target):
		lock_target = null
	var stick: Vector2 = Vector2.ZERO if PauseMenu.is_open else Input.get_vector(&"look_left", &"look_right", &"look_up", &"look_down")
	if lock_target != null and is_instance_valid(lock_target):
		var to: Vector3 = lock_target.global_position - _target.global_position
		if Vector2(to.x, to.z).length_squared() > 0.01:
			yaw = lerp_angle(yaw, atan2(-to.x, -to.z), 1.0 - exp(-tuning.lock_turn_rate * delta))
	else:
		yaw -= stick.x * tuning.stick_sensitivity * delta
	pitch -= stick.y * tuning.stick_sensitivity * delta
	yaw = wrapf(yaw, -PI, PI)
	pitch = clampf(pitch, deg_to_rad(tuning.pitch_min_deg), deg_to_rad(tuning.pitch_max_deg))
	global_position = _target.global_position + Vector3.UP * tuning.height
	rotation = Vector3(pitch, yaw, 0.0)
	if film_side and lock_target != null:
		var mid: Vector3 = (_target.global_position + lock_target.global_position) * 0.5
		global_position = mid + Vector3.UP * (tuning.height - 0.3)
		# Film from the side with more room (toward the arena's centre), so walls don't
		# pull the camera into the fighters. Switches only when clearly better.
		var to_centre := Vector3(-mid.x, 0.0, -mid.z)
		var back_here: Vector3 = Basis(Vector3.UP, yaw + PI * 0.5 * _film_sign) * Vector3.BACK
		if Lobby.film_side_fixed != 0:
			_film_sign = float(Lobby.film_side_fixed)
		elif back_here.dot(to_centre) < -2.0:
			_film_sign = -_film_sign
		rotation = Vector3(deg_to_rad(-8.0), yaw + PI * 0.5 * _film_sign, 0.0)
	if Lobby.film_donut and lock_target != null and is_instance_valid(lock_target):
		_film_close(delta)
	# Shake: a quick random nudge that dies away.
	_shake = maxf(0.0, _shake - delta * tuning.shake_decay)
	# Locked on, the camera slides right so your own body doesn't hide the opponent.
	var side_goal: float = tuning.lock_side_offset if lock_target != null and not film_side and not Lobby.film_donut else 0.0
	_side = lerpf(_side, side_goal, 1.0 - exp(-6.0 * delta))
	_camera.h_offset = _side + randf_range(-1.0, 1.0) * _shake * 0.25
	_camera.v_offset = randf_range(-1.0, 1.0) * _shake * 0.25


## Dev (--film-donut): close on the target from behind its shoulder, looking the way it
## faces, at gut height. Eases after it so knockback doesn't whip the view.
func _film_close(delta: float) -> void:
	var body: Node3D = lock_target.get_node_or_null(^"Visual") as Node3D
	if body == null:
		body = lock_target
	var goal: Vector3 = body.global_position + Vector3.UP * 1.2
	if Lobby.film_dist > 2.3 and _target != null:
		# Wide: framed on the middle of the two fighters.
		goal = (body.global_position + _target.global_position) * 0.5 + Vector3.UP * 1.0
	var k: float = 1.0 - exp(-10.0 * delta)
	# The view doesn't turn while the target hangs on the arm, so the hold reads.
	var victim := lock_target as Player
	var turn: float = k
	if victim != null and victim.display_fight != null and victim.display_fight.action == FighterState.Action.IMPALED:
		turn = 0.0
	if _film_at == Vector3.INF:
		_film_at = goal
	_film_at = _film_at.lerp(goal, k)
	# Their facing, not the drawn body (which turns to lie along the arm when impaled).
	var base_yaw: float = victim.facing_yaw() if victim != null else body.global_rotation.y
	_film_yaw = lerp_angle(_film_yaw, base_yaw + deg_to_rad(Lobby.film_donut_angle), turn)
	global_position = _film_at
	rotation = Vector3(deg_to_rad(-4.0 if Lobby.film_dist <= 2.3 else -14.0), _film_yaw, 0.0)
	if _film_fill == null:
		# Dev film mode only: a soft fill light from the camera so dark costumes read.
		_film_fill = DirectionalLight3D.new()
		_film_fill.light_energy = 0.9
		_film_fill.shadow_enabled = false
		add_child(_film_fill)
	_film_fill.global_rotation = Vector3(deg_to_rad(-35.0), _film_yaw, 0.0)
	_arm.spring_length = Lobby.film_dist
	_camera.fov = 40.0 if Lobby.film_dist <= 2.3 else 50.0


var _film_fill: DirectionalLight3D
var _film_at: Vector3 = Vector3.INF
var _film_yaw: float = 0.0


## Shakes the camera (strength about 0.1 for a light hit, 0.3 for a heavy one).
func shake(strength: float) -> void:
	_shake = maxf(_shake, strength)
