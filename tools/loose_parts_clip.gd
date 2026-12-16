extends SceneTree
## Records the follow-through clip: one fighter runs, stops hard, dashes, throws a heavy,
## turns, runs back, jumps and lands, with LooseParts on or off. Record both and put them
## side by side; the motion is the same frame for frame.
##   CLIP_CHAR=josuke LOOSE=1 CLIP_TAG="Springs on" xvfb-run -a godot --rendering-method \
##     gl_compatibility --resolution 640x720 --fixed-fps 30 --write-movie out/f.png \
##     --script res://tools/loose_parts_clip.gd
## Needs the character's model with a "loose" list in its sidecar (user://characters/ or
## a character pack). Key moments play at 0.4x speed (marked on screen).

const RUN: float = 5.0
const DASH: float = 14.0
const JUMP_V: float = 6.5
const GRAVITY: float = 20.0
const SLOW: float = 0.4

var t: float = 0.0
var pivot: Node3D
var model: CharacterModel
var anim: RigAnimator
var cam: Camera3D
var label: Label
var slow_label: Label
var vel: Vector3 = Vector3.ZERO
var last: Vector3 = Vector3.ZERO
var y: float = 0.0
var vy: float = 0.0
var yaw: float = -PI * 0.5
var cam_x: float = 0.0
var done: Dictionary = {}
var lunge_left: float = 0.0
var freeze_left: float = 0.0

# [start, end, beat] in game seconds.
const BEATS: Array = [
	[0.0, 0.6, "idle"], [0.6, 2.0, "run"], [2.0, 3.0, "hard stop"], [3.0, 3.3, "idle"],
	[3.3, 4.3, "dash"], [4.3, 6.0, "heavy"], [6.0, 6.35, "turn"], [6.35, 7.6, "run"],
	[7.6, 8.4, "hard stop"], [8.4, 9.6, "jump"], [9.6, 10.6, "idle"],
]
# Played at SLOW speed: [start, end].
const SLOW_SPANS: Array = [[1.85, 3.0], [3.3, 4.2], [4.5, 5.6], [7.5, 8.4], [9.2, 9.9]]


func _initialize() -> void:
	var w := Node3D.new()
	root.add_child(w)
	_build_stage(w)
	pivot = Node3D.new()
	pivot.position = Vector3(-4.0, 0, 0)
	pivot.rotation.y = yaw
	w.add_child(pivot)
	model = CharacterModel.new()
	model.model_id = OS.get_environment("CLIP_CHAR") if OS.get_environment("CLIP_CHAR") != "" else "josuke"
	pivot.add_child(model)
	anim = RigAnimator.new()
	model.add_child(anim)
	last = pivot.position
	cam_x = pivot.position.x
	cam = Camera3D.new()
	cam.fov = 38
	w.add_child(cam)
	cam.current = true
	var layer := CanvasLayer.new()
	root.add_child(layer)
	label = _label(layer, Vector2(20, 16), 24, Color(1, 1, 1))
	slow_label = _label(layer, Vector2(20, 50), 20, Color(1, 0.85, 0.3))
	var tag: Label = _label(layer, Vector2(20, 670), 28, Color(1, 0.85, 0.3))
	tag.text = OS.get_environment("CLIP_TAG")


func _label(layer: CanvasLayer, at: Vector2, size: int, col: Color) -> Label:
	var l := Label.new()
	l.position = at
	l.add_theme_font_size_override("font_size", size)
	l.add_theme_color_override("font_color", col)
	l.add_theme_color_override("font_outline_color", Color(0, 0, 0))
	l.add_theme_constant_override("outline_size", 6)
	layer.add_child(l)
	return l


func _build_stage(w: Node3D) -> void:
	var env := WorldEnvironment.new()
	var e := Environment.new()
	var sky := Sky.new()
	var sm := ProceduralSkyMaterial.new()
	sm.sky_top_color = Color(0.32, 0.18, 0.45)
	sm.sky_horizon_color = Color(0.95, 0.55, 0.35)
	sm.ground_horizon_color = Color(0.35, 0.22, 0.3)
	sm.ground_bottom_color = Color(0.1, 0.08, 0.12)
	sky.sky_material = sm
	e.background_mode = Environment.BG_SKY
	e.sky = sky
	e.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	e.ambient_light_color = Color(0.6, 0.55, 0.65)
	e.ambient_light_energy = 0.85
	e.tonemap_mode = Environment.TONE_MAPPER_FILMIC
	env.environment = e
	w.add_child(env)
	var sun := DirectionalLight3D.new()
	sun.rotation_degrees = Vector3(-50, 30, 0)
	sun.light_color = Color(1.0, 0.92, 0.82)
	sun.shadow_enabled = true
	w.add_child(sun)
	var img := Image.create(2, 2, false, Image.FORMAT_RGB8)
	img.set_pixel(0, 0, Color(0.22, 0.19, 0.22))
	img.set_pixel(1, 1, Color(0.22, 0.19, 0.22))
	img.set_pixel(1, 0, Color(0.3, 0.26, 0.28))
	img.set_pixel(0, 1, Color(0.3, 0.26, 0.28))
	var floor := MeshInstance3D.new()
	var pm := PlaneMesh.new()
	pm.size = Vector2(40, 40)
	floor.mesh = pm
	var fm := StandardMaterial3D.new()
	fm.albedo_texture = ImageTexture.create_from_image(img)
	fm.texture_filter = BaseMaterial3D.TEXTURE_FILTER_NEAREST
	fm.uv1_scale = Vector3(40, 40, 1)
	floor.material_override = fm
	w.add_child(floor)


func _beat() -> String:
	for b: Array in BEATS:
		if t >= float(b[0]) and t < float(b[1]):
			return b[2]
	return "idle"


func _once(key: String) -> bool:
	if done.has(key):
		return false
	done[key] = true
	return true


func _process(real_delta: float) -> bool:
	# Engine.time_scale was applied last frame; real_delta is already game time.
	var delta: float = real_delta
	if t == 0.0 and _once("setup"):
		anim.setup_from_model(model)
		var lp: LooseParts = model.get_loose()
		if lp != null:
			lp.enabled = OS.get_environment("LOOSE") != "0"
			print("loose pieces: ", lp._pieces.size())
	var slow: bool = false
	for s: Array in SLOW_SPANS:
		if t >= float(s[0]) and t < float(s[1]):
			slow = true
	Engine.time_scale = SLOW if slow else 1.0
	slow_label.text = "%.1fx speed" % SLOW if slow else ""
	var beat: String = _beat()
	label.text = beat

	var goal := Vector3.ZERO
	var dir: float = 1.0 if t < 6.0 else -1.0
	match beat:
		"run":
			goal = Vector3(RUN * dir, 0, 0)
		"dash":
			if _once("dash"):
				anim.dash(10)
			goal = Vector3(DASH, 0, 0) if t < 3.3 + 10.0 / 60.0 else Vector3.ZERO
	if beat == "dash" and t < 3.3 + 10.0 / 60.0:
		vel = goal
	elif beat == "hard stop":
		vel = vel.lerp(Vector3.ZERO, 1.0 - exp(-18.0 * delta))
	else:
		vel = vel.lerp(goal, 1.0 - exp(-12.0 * delta))
	if beat == "heavy" and t >= 4.5 and _once("heavy"):
		anim.play_move("r", true, 18, 4, 28)
		lunge_left = 0.9
	if lunge_left > 0.0:
		var step: float = minf(lunge_left, 0.9 / (18.0 / 60.0) * delta)
		pivot.position.x += step
		lunge_left -= step
		if lunge_left <= 0.0:
			anim.freeze(0.12)
			freeze_left = 0.12
	if beat == "turn":
		yaw = lerp_angle(yaw, PI * 0.5, 1.0 - exp(-16.0 * delta))
	pivot.rotation.y = yaw
	pivot.position += vel * delta
	if beat == "jump" and _once("jump"):
		vy = JUMP_V
	if vy != 0.0 or y > 0.0:
		y += vy * delta
		vy -= GRAVITY * delta
		if y <= 0.0:
			y = 0.0
			vy = 0.0
			anim.set_airborne(false, 0.0)
		else:
			anim.set_airborne(true, vy)
	pivot.position.y = y

	# Hitstop freezes the cloth with the body.
	var lp2: LooseParts = model.get_loose()
	if freeze_left > 0.0:
		freeze_left -= delta
		if lp2 != null:
			lp2.time_scale = 0.0
	elif lp2 != null:
		lp2.time_scale = 1.0

	var moved: Vector3 = pivot.position - last
	moved.y = 0.0
	last = pivot.position
	if delta > 0.0:
		anim.set_world_velocity(moved / delta)

	cam_x = lerpf(cam_x, pivot.position.x, 1.0 - exp(-25.0 * delta))
	cam.position = Vector3(cam_x + 0.7, 1.35, 3.3)
	cam.look_at(Vector3(cam_x, 1.0, 0.0), Vector3.UP)
	if OS.get_environment("CLIP_PROBE") != "" and int(t * 30.0) % 30 == 0:
		var hips: Node3D = model.get_part("hips")
		print("t=%.2f pivot=%s hips=%s cam=%s vp=%s" % [t, pivot.global_position, hips.global_position if hips else Vector3.ZERO, cam.global_position, root.get_visible_rect().size])
	t += delta
	return t >= 10.6
