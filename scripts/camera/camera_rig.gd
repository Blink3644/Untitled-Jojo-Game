class_name CameraRig
extends Node3D
## Third-person orbit camera for the local player. Mouse and right stick both steer it.
## Its yaw is what "forward" means for movement input.

@export var tuning: CameraTuning

var yaw: float = 0.0
var pitch: float = 0.0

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
		yaw -= motion.relative.x * tuning.mouse_sensitivity
		pitch -= motion.relative.y * tuning.mouse_sensitivity
	elif event.is_action_pressed(&"release_mouse"):
		Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	elif event is InputEventMouseButton and event.is_pressed() and Input.mouse_mode != Input.MOUSE_MODE_CAPTURED:
		Input.mouse_mode = Input.MOUSE_MODE_CAPTURED


func _process(delta: float) -> void:
	if _target == null:
		return
	var stick: Vector2 = Input.get_vector(&"look_left", &"look_right", &"look_up", &"look_down")
	yaw -= stick.x * tuning.stick_sensitivity * delta
	pitch -= stick.y * tuning.stick_sensitivity * delta
	yaw = wrapf(yaw, -PI, PI)
	pitch = clampf(pitch, deg_to_rad(tuning.pitch_min_deg), deg_to_rad(tuning.pitch_max_deg))
	global_position = _target.global_position + Vector3.UP * tuning.height
	rotation = Vector3(pitch, yaw, 0.0)
