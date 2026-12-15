extends Node3D
## Look at every character model (built-in and user://characters) without starting a match.
##
##   godot --path <project> res://tools/model_viewer.tscn
##
## Left / Right: previous / next model. Drag with the mouse (or hold Q / E) to turn it.
## R: reload from disk (after converting again). Esc: quit.
## Animation (RigAnimator, needs a model with parts): 1 stand, 2 guard on/off, 3 walk,
## 4 run, F jab (alternates hands), H heavy, hold B barrage, X take a hit (with hitstop).

const CharacterModelScript := preload("res://scripts/art/character_model.gd")
const RigAnimatorScript := preload("res://scripts/art/rig_animator.gd")

var ids: PackedStringArray = []
var current: int = 0
var model: MeshInstance3D
var label: Label
var dragging: bool = false
var animator: RigAnimator
var guard: bool = false
var jab_side: String = "l"


func _ready() -> void:
	var env := WorldEnvironment.new()
	env.environment = Environment.new()
	env.environment.background_mode = Environment.BG_COLOR
	env.environment.background_color = Color("#2a2338")
	env.environment.ambient_light_color = Color("#8c7fa8")
	env.environment.ambient_light_energy = 0.6
	add_child(env)
	var sun := DirectionalLight3D.new()
	sun.rotation_degrees = Vector3(-40, 30, 0)
	add_child(sun)
	var cam := Camera3D.new()
	cam.position = Vector3(0, 1.2, 3.6)
	cam.rotation_degrees.x = -8.0
	add_child(cam)
	var floor_mesh := MeshInstance3D.new()
	var plane := PlaneMesh.new()
	plane.size = Vector2(3, 3)
	floor_mesh.mesh = plane
	add_child(floor_mesh)

	model = CharacterModelScript.new()
	add_child(model)
	animator = RigAnimatorScript.new()
	animator.treadmill = true  # walks in place; the feet plant as if moving
	model.add_child(animator)
	var ui := CanvasLayer.new()
	add_child(ui)
	label = Label.new()
	label.position = Vector2(16, 12)
	ui.add_child(label)
	_refresh_list()
	_show()


func _refresh_list() -> void:
	ids = CharacterModelScript.list_models()
	ids.sort()
	current = clampi(current, 0, maxi(ids.size() - 1, 0))


func _show() -> void:
	if ids.is_empty():
		label.text = "No .vox models found in res://assets/characters or user://characters"
		return
	model.model_id = ids[current]
	model.reload()
	model.rotation.y = PI  # models face -Z; turn to face the camera
	animator.setup_from_model(model)
	var path: String = CharacterModelScript.resolve_path(ids[current])
	var credit: String = ""
	var side: String = path.get_basename() + ".json"
	if FileAccess.file_exists(side):
		var data: Variant = JSON.parse_string(FileAccess.get_file_as_string(side))
		if data is Dictionary and (data as Dictionary).has("credits"):
			var c: Dictionary = data["credits"]
			credit = "\nBased on \"%s\" by %s (%s)" % [c.get("title", "?"), c.get("author", "?"), c.get("license", "?")]
	label.text = "%s  (%d / %d)\n%s%s\nLeft/Right: switch   Drag or Q/E: turn   R: reload   Esc: quit\n1 stand  2 guard  3 walk  4 run  F jab  H heavy  hold B barrage  X hit" % [
		ids[current], current + 1, ids.size(), ProjectSettings.globalize_path(path), credit]


func _unhandled_input(event: InputEvent) -> void:
	if event is InputEventKey and event.pressed and not event.echo:
		match event.keycode:
			KEY_RIGHT:
				current = (current + 1) % maxi(ids.size(), 1)
				_show()
			KEY_LEFT:
				current = (current - 1 + ids.size()) % maxi(ids.size(), 1)
				_show()
			KEY_R:
				_refresh_list()
				_show()
			KEY_ESCAPE:
				get_tree().quit()
			KEY_1:
				animator.set_move_speed(0.0)
			KEY_2:
				guard = not guard
				animator.set_guard(guard)
			KEY_3:
				animator.set_move_speed(animator.tuning.walk_speed)
			KEY_4:
				animator.set_move_speed(animator.tuning.run_speed)
			KEY_F:
				if animator.play_punch(jab_side, false):
					jab_side = "r" if jab_side == "l" else "l"
			KEY_H:
				animator.play_punch("r", true)
			KEY_B:
				animator.start_barrage()
			KEY_X:
				animator.hit(true)
				animator.freeze(0.15)
	elif event is InputEventKey and not event.pressed and event.keycode == KEY_B:
		animator.stop_barrage()
	elif event is InputEventMouseButton and event.button_index == MOUSE_BUTTON_LEFT:
		dragging = event.pressed
	elif event is InputEventMouseMotion and dragging:
		model.rotate_y(event.relative.x * 0.01)


func _process(delta: float) -> void:
	if Input.is_key_pressed(KEY_Q):
		model.rotate_y(-2.0 * delta)
	if Input.is_key_pressed(KEY_E):
		model.rotate_y(2.0 * delta)
