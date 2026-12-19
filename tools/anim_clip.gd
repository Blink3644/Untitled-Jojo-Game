extends SceneTree
## Records the animation review clip: one fighter runs, strafes and backpedals under
## lock-on, dashes in, throws a jab string and a heavy, blocks, takes a hit, jumps and
## barrages, against a sparring partner. The same script records the before and after
## clips, so they show the same moves frame for frame. Needs the josuke and dio models
## (user://characters/ or a character pack).
##   xvfb-run godot --rendering-method gl_compatibility --resolution 1280x720 --fixed-fps 30 \
##     --write-movie out/f.png --script res://tools/anim_clip.gd
## Feeds the animator what Player._animate feeds it; newer animator calls are used only
## when the animator has them, so older branches record too.

const FPS: float = 30.0
const RUN: float = 5.0        # data/movement_tuning.tres walk_speed (the normal move speed)
const DASH: float = 14.0      # combat_tuning dash_speed, dash_move_frames 10 @ 60 fps
const JUMP_V: float = 6.5
const GRAVITY: float = 20.0

var frame: int = 0
var hero_pivot: Node3D
var foe_pivot: Node3D
var hero: CharacterModel
var foe: CharacterModel
var ha: RigAnimator
var fa: RigAnimator
var cam: Camera3D
var cam_focus: Vector3 = Vector3.ZERO
var label: Label

var hero_vel: Vector3 = Vector3.ZERO
var hero_speed_seen: float = 0.0
var hero_last: Vector3 = Vector3.ZERO
var foe_last: Vector3 = Vector3.ZERO
var foe_speed_seen: float = 0.0
var foe_push: float = 0.0
var hero_push: float = 0.0
var hero_air_v: float = 0.0
var hero_y: float = 0.0

# Timeline, in 30 fps frames: [start, end, what].
var beats: Array = [
	[0, 24, "idle"],
	[24, 54, "run"],
	[54, 78, "stop"],
	[78, 102, "strafe_l"],
	[102, 126, "strafe_r"],
	[126, 150, "back"],
	[150, 162, "stop"],
	[162, 170, "dash"],
	[170, 180, "stop"],
	[180, 270, "string"],
	[270, 330, "block"],
	[330, 372, "get_hit"],
	[372, 410, "jump"],
	[410, 470, "barrage"],
	[470, 500, "idle"],
]
# Attack schedule (frames at 30 fps), each: [frame, who, kind, side, startup, active, recovery, lunge, hitstop]
# Startup/active/recovery are the game's 60 fps frame data (data/combat/*.tres).
var attacks: Array = [
	[180, "hero", "jab", "l", 7, 3, 16, 0.5, 0.06],
	[194, "hero", "jab", "r", 7, 3, 16, 0.5, 0.06],
	[208, "hero", "jab3", "l", 9, 3, 22, 0.7, 0.09],
	[230, "hero", "heavy", "r", 18, 4, 28, 0.9, 0.12],
	[278, "foe", "jab", "l", 7, 3, 16, 0.5, 0.06],
	[292, "foe", "jab", "r", 7, 3, 16, 0.5, 0.06],
	[334, "foe", "heavy", "r", 18, 4, 28, 0.9, 0.12],
]
var lunges: Array = []  # [who, frames_left, metres_per_frame]
var pending_hits: Array = []  # [frame, who_hit, heavy, hitstop, blocked]


func _initialize() -> void:
	if not CharacterModel.require_rigged(self, ["josuke", "dio"]):
		return
	var w := Node3D.new()
	root.add_child(w)
	_build_stage(w)

	hero_pivot = Node3D.new()
	hero_pivot.position = Vector3(-7.0, 0, 0)
	hero_pivot.rotation.y = -PI * 0.5  # faces +X
	w.add_child(hero_pivot)
	hero = CharacterModel.new()
	hero.model_id = "josuke"
	hero_pivot.add_child(hero)
	ha = RigAnimator.new()
	hero.add_child(ha)

	foe_pivot = Node3D.new()
	foe_pivot.position = Vector3(_foe_x(), 0, 0)
	foe_pivot.rotation.y = PI * 0.5  # faces -X
	w.add_child(foe_pivot)
	foe = CharacterModel.new()
	foe.model_id = "dio"
	foe_pivot.add_child(foe)
	fa = RigAnimator.new()
	foe.add_child(fa)

	hero_last = hero_pivot.position
	foe_last = foe_pivot.position
	cam_focus = hero_pivot.position
	cam = Camera3D.new()
	cam.fov = 40
	w.add_child(cam)
	cam.current = true

	var layer := CanvasLayer.new()
	root.add_child(layer)
	label = Label.new()
	label.position = Vector2(24, 18)
	label.add_theme_font_size_override("font_size", 26)
	label.add_theme_color_override("font_color", Color(1, 1, 1))
	label.add_theme_color_override("font_outline_color", Color(0, 0, 0))
	label.add_theme_constant_override("outline_size", 6)
	layer.add_child(label)
	var tag: String = OS.get_environment("CLIP_TAG")
	if tag != "":
		var t := Label.new()
		t.text = tag
		t.position = Vector2(24, 660)
		t.add_theme_font_size_override("font_size", 30)
		t.add_theme_color_override("font_color", Color(1, 0.85, 0.3))
		t.add_theme_color_override("font_outline_color", Color(0, 0, 0))
		t.add_theme_constant_override("outline_size", 8)
		layer.add_child(t)


## Where the partner stands: just in jab range (1.45 m) of where the hero ends up after
## the run, the backpedal and the dash (-2.88, from a CLIP_PROBE=1 run).
func _foe_x() -> float:
	return -2.88 + 1.45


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
	# A checker floor, 0.5 m squares, so any foot slide shows against it.
	var img := Image.create(2, 2, false, Image.FORMAT_RGB8)
	img.set_pixel(0, 0, Color(0.22, 0.19, 0.22))
	img.set_pixel(1, 1, Color(0.22, 0.19, 0.22))
	img.set_pixel(1, 0, Color(0.3, 0.26, 0.28))
	img.set_pixel(0, 1, Color(0.3, 0.26, 0.28))
	var tex := ImageTexture.create_from_image(img)
	var floor := MeshInstance3D.new()
	var pm := PlaneMesh.new()
	pm.size = Vector2(40, 40)
	floor.mesh = pm
	var fm := StandardMaterial3D.new()
	fm.albedo_texture = tex
	fm.texture_filter = BaseMaterial3D.TEXTURE_FILTER_NEAREST
	fm.uv1_scale = Vector3(40, 40, 1)
	floor.material_override = fm
	w.add_child(floor)


func _beat() -> String:
	for b: Array in beats:
		if frame >= int(b[0]) and frame < int(b[1]):
			return b[2]
	return "idle"


func _process(delta: float) -> bool:
	if frame == 2:
		ha.setup_from_model(hero)
		fa.setup_from_model(foe)
		# CLIP_BLOCK_STYLE=cross shows the crossed-arms block; CLIP_CLOSE=1 frames the
		# hero's upper body (for checking block poses and joints).
		if OS.get_environment("CLIP_BLOCK_STYLE") != "" and "guard_style" in ha:
			ha.set("guard_style", OS.get_environment("CLIP_BLOCK_STYLE"))
	# The animators posed last frame after this script ran, so measure that pose now,
	# before anything moves.
	if frame > 3:
		frame -= 1
		_measure_slide(_beat())
		frame += 1
	var beat: String = _beat()
	label.text = beat.replace("_", " ").replace("strafe l", "strafe (locked on)").replace("strafe r", "strafe (locked on)").replace("back", "backpedal (locked on)").replace("string", "jab x3 + heavy").replace("get hit", "take a heavy")

	# Hero movement: velocity eases toward the beat's goal like the player's accel.
	var goal := Vector3.ZERO
	var face: float = -PI * 0.5
	match beat:
		"run":
			goal = Vector3(RUN, 0, 0)
		"strafe_l":
			goal = Vector3(0, 0, -RUN * 0.8)
		"strafe_r":
			goal = Vector3(0, 0, RUN * 0.8)
		"back":
			goal = Vector3(-RUN, 0, 0)
		"dash":
			goal = Vector3(DASH, 0, 0) if frame < 167 else Vector3.ZERO
	if frame == 162 and ha.has_method("dash"):
		ha.call("dash", 16)
	if beat == "dash" and frame < 167:
		hero_vel = goal
	else:
		hero_vel = hero_vel.lerp(goal, 1.0 - exp(-14.0 * delta))
	var moving: bool = beat in ["run", "strafe_l", "strafe_r", "back", "dash", "stop", "idle"]
	if not moving:
		hero_vel = Vector3.ZERO
	hero_pivot.position += hero_vel * delta
	hero_pivot.rotation.y = face

	# Jump.
	if frame == 376:
		hero_air_v = JUMP_V
		if ha.has_method("set_airborne"):
			ha.call("set_airborne", true, hero_air_v)
	if hero_air_v != 0.0 or hero_y > 0.0:
		hero_y += hero_air_v * delta
		hero_air_v -= GRAVITY * delta
		if hero_y <= 0.0:
			hero_y = 0.0
			hero_air_v = 0.0
			if ha.has_method("set_airborne"):
				ha.call("set_airborne", false, 0.0)
		elif ha.has_method("set_airborne"):
			ha.call("set_airborne", true, hero_air_v)
	hero_pivot.position.y = hero_y

	# Attacks: start the move, step forward over startup (the lunge), land on active.
	for a: Array in attacks:
		if int(a[0]) != frame:
			continue
		var anim: RigAnimator = ha if a[1] == "hero" else fa
		var heavy: bool = a[2] != "jab"
		anim.play_move(a[3], heavy, int(a[4]), int(a[5]), int(a[6]))
		var startup30: int = maxi(1, int(round(int(a[4]) / 2.0)))
		lunges.append([a[1], startup30, float(a[7]) / startup30])
		var blocked: bool = a[1] == "foe" and beat == "block"
		pending_hits.append([frame + startup30, "foe" if a[1] == "hero" else "hero", heavy, float(a[8]), blocked, float(a[7])])
	for l: Array in lunges:
		if int(l[1]) <= 0:
			continue
		var p: Node3D = hero_pivot if l[0] == "hero" else foe_pivot
		p.position += -p.global_basis.z * float(l[2])
		l[1] = int(l[1]) - 1
	for h: Array in pending_hits:
		if int(h[0]) != frame:
			continue
		var victim: RigAnimator = fa if h[1] == "foe" else ha
		var striker: RigAnimator = ha if h[1] == "foe" else fa
		victim.freeze(float(h[3]))
		striker.freeze(float(h[3]))
		if bool(h[4]):
			if victim.has_method("block_hit"):
				victim.call("block_hit", bool(h[2]))
			hero_push += float(h[5])
		else:
			victim.cancel_moves()
			if victim.has_method("hit_by"):
				# Heavies land on the body (the victim folds), jabs on the head.
				victim.call("hit_by", true, bool(h[2]), &"body" if bool(h[2]) else &"head")
			else:
				victim.hit(true)
			# Knocked back about as far as the striker stepped in, so the spacing holds.
			if h[1] == "foe":
				foe_push += float(h[5]) + 0.05
			else:
				hero_push += float(h[5]) + 0.05
	# Knockback slides the victim back over a few frames.
	var fp: float = minf(foe_push, 0.12)
	foe_pivot.position.x += fp
	foe_push -= fp
	var hp: float = minf(hero_push, 0.12)
	hero_pivot.position.x -= hp
	hero_push -= hp

	ha.set_guard(false)
	fa.set_guard(beat == "string" and frame > 240 and frame < 262)
	if beat == "block":
		ha.set_guard(true)
	if beat == "barrage" and frame == 410:
		ha.cancel_moves()
		ha.start_barrage()
	if beat != "barrage" and frame == 470:
		ha.stop_barrage()
	if beat == "barrage" and frame % 4 == 0:
		fa.freeze(0.03)
		if fa.has_method("hit_by"):
			fa.call("hit_by", true, false)
		else:
			fa.hit(true)
		foe_push += 0.03

	# Lock-on: each looks at the other's head (animators that can).
	if ha.has_method("look_at_point") and ha.rig.has("head") and fa.rig.has("head"):
		ha.call("look_at_point", (fa.rig["head"] as Node3D).global_position + Vector3(0, 0.08, 0))
		fa.call("look_at_point", (ha.rig["head"] as Node3D).global_position + Vector3(0, 0.08, 0))
	# Locked on the whole clip: the fight stance (animators that have it).
	if "fight_stance" in ha:
		ha.set("fight_stance", true)
		fa.set("fight_stance", true)
	_feed(ha, hero_pivot, hero_last, delta, true)
	_feed(fa, foe_pivot, foe_last, delta, false)
	hero_last = hero_pivot.position
	foe_last = foe_pivot.position

	# Camera: a three-quarter shot that follows the midpoint smoothly.
	var mid: Vector3 = hero_pivot.position.lerp(foe_pivot.position, 0.35 if frame > 160 else 0.0)
	mid.y = 0.0
	cam_focus = cam_focus.lerp(mid, 1.0 - exp(-4.0 * delta))
	# Closer and more side-on for the exchange, so the attacks' key poses read.
	var close: float = clampf(1.0 - absf(float(frame) - 255.0) / 90.0, 0.0, 1.0) * 1.6
	close = clampf(close, 0.0, 1.0)
	cam.position = cam_focus + Vector3(0.8, 2.1, 5.2).lerp(Vector3(0.6, 1.6, 3.9), close)
	cam.look_at(cam_focus + Vector3(0.4, 1.0, 0), Vector3.UP)
	if OS.get_environment("CLIP_CLOSE") != "" and ha.rig.has("torso"):
		var c: Vector3 = (ha.rig["torso"] as Node3D).global_position
		cam.position = c + Vector3(1.9, 0.35, 1.5)
		cam.look_at(c + Vector3(0.25, 0.1, 0), Vector3.UP)
	if frame == 179 and OS.get_environment("CLIP_PROBE") != "":
		print("hero x at string: ", hero_pivot.position.x)
		return true
	frame += 1
	if frame >= 500 and OS.get_environment("CLIP_SLIDE") != "":
		for b: String in slide:
			var d: Array = slide[b]
			print("%-10s foot slide on the ground: %.3f m/s (%d foot-frames)" % [b, float(d[0]) / maxf(float(d[1]) / FPS, 0.001), int(d[1])])
	# CLIP_END=N stops early (quick looks at the first part of the clip).
	var end: int = int(OS.get_environment("CLIP_END")) if OS.get_environment("CLIP_END") != "" else 500
	return frame >= end


## Foot slide: how fast the hero's ankles move over the ground while touching it
## (ankle within 4 cm of its standing height), per beat. 0 = perfectly planted.
var slide: Dictionary = {}
var last_ankle: Dictionary = {}

func _measure_slide(beat: String) -> void:
	if not ha.rig.has("foot_l"):
		return
	var rest_y: float = 0.105
	for side: String in ["l", "r"]:
		var p: Vector3 = (ha.rig["foot_" + side] as Node3D).global_position
		if last_ankle.has(side) and p.y < rest_y + 0.04 and (last_ankle[side] as Vector3).y < rest_y + 0.04:
			var d: Vector3 = p - (last_ankle[side] as Vector3)
			var e: Array = slide.get(beat, [0.0, 0])
			e[0] = float(e[0]) + Vector2(d.x, d.z).length()
			e[1] = int(e[1]) + 1
			slide[beat] = e
		last_ankle[side] = p


## What Player._animate does: speed from the drawn displacement, smoothed. Newer
## animators also get the direction of travel in the body's frame.
func _feed(anim: RigAnimator, p: Node3D, last: Vector3, delta: float, is_hero: bool) -> void:
	var moved: Vector3 = p.position - last
	moved.y = 0.0
	var v: Vector3 = moved / delta
	var seen: float = hero_speed_seen if is_hero else foe_speed_seen
	seen = lerpf(seen, minf(v.length(), 20.0), 1.0 - exp(-12.0 * delta))
	if is_hero:
		hero_speed_seen = seen
	else:
		foe_speed_seen = seen
	if anim.has_method("set_velocity"):
		anim.call("set_velocity", p.global_basis.inverse() * v)
	else:
		anim.set_move_speed(seen)
