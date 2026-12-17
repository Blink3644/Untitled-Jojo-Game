extends SceneTree
## Stills of the Donut hole on a model, before and after, from the front and three
## quarters, for review. Run with a renderer (xvfb on the cloud):
##   godot --rendering-method gl_compatibility --script res://tools/donut_hole_shot.gd -- model=dio out=/tmp/hole
## Writes <out>/hole_<view>.png (whole and holed side by side per view).

const Combat: CombatTuning = preload("res://data/combat/combat_tuning.tres")

var _frame: int = 0
var _model: CharacterModel
var _cam: Camera3D
var _out: String = "/tmp/hole"
var _shots: Array = []
var _views: Array = [["front", 0.0], ["three_quarter", 35.0], ["side", 80.0]]


func _initialize() -> void:
	var args: Dictionary[String, String] = NetCodec.parse_user_args(OS.get_cmdline_user_args())
	_out = args.get("out", _out)
	DirAccess.make_dir_recursive_absolute(_out)
	var world := Node3D.new()
	root.add_child(world)
	var env := WorldEnvironment.new()
	env.environment = Environment.new()
	env.environment.background_mode = Environment.BG_COLOR
	env.environment.background_color = Color(0.35, 0.55, 0.75)
	env.environment.ambient_light_color = Color(0.8, 0.8, 0.8)
	env.environment.ambient_light_energy = 0.6
	world.add_child(env)
	var sun := DirectionalLight3D.new()
	sun.rotation_degrees = Vector3(-40, 30, 0)
	world.add_child(sun)
	_model = CharacterModel.new()
	_model.model_id = args.get("model", "dio")
	world.add_child(_model)
	_cam = Camera3D.new()
	_cam.fov = 30.0
	world.add_child(_cam)
	for v: Array in _views:
		_shots.append([v[0], v[1], false])
		_shots.append([v[0], v[1], true])


func _process(_delta: float) -> bool:
	_frame += 1
	var i: int = _frame / 6 - 1
	if i < 0:
		return false
	if _frame % 6 == 1 and i < _shots.size():
		var s: Array = _shots[i]
		if bool(s[2]) and not _model.has_hole():
			_model.punch_hole(Combat.donut_hole_height, Combat.donut_hole_radius)
		elif not bool(s[2]) and _model.has_hole():
			_model.clear_hole()
		var yaw: float = deg_to_rad(float(s[1]))
		var h: float = Combat.donut_hole_height * 1.9
		_cam.position = Vector3(sin(yaw), 0.0, -cos(yaw)) * 3.2 + Vector3.UP * h
		_cam.look_at(Vector3.UP * h, Vector3.UP)
		return false
	if _frame % 6 == 5 and i < _shots.size():
		var img: Image = root.get_texture().get_image()
		_shots[i].append(img)
		return false
	if i >= _shots.size():
		for k: int in range(0, _shots.size(), 2):
			var a: Image = _shots[k][3]
			var b: Image = _shots[k + 1][3]
			var w: int = a.get_width()
			var both := Image.create(w * 2, a.get_height(), false, a.get_format())
			both.blit_rect(a, Rect2i(0, 0, w, a.get_height()), Vector2i.ZERO)
			both.blit_rect(b, Rect2i(0, 0, w, b.get_height()), Vector2i(w, 0))
			both.save_png(_out.path_join("hole_%s.png" % _shots[k][0]))
		print("[hole-shot] wrote %d views to %s" % [_shots.size() / 2, _out])
		return true
	return false
