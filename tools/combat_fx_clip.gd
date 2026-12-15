extends SceneTree
## Mockup clip for the combat effects (not wired into gameplay): perfect block guard
## spark + slow time (with a slowed replay), perfect dash slow time, and the barrage clash
## with both tug-of-war options (A: on the fighters, B: HUD bar). Uses original blocky
## stand-in fighters (tools/fx_mannequin.gd), so it needs no character pack.
##   VK_ICD_FILENAMES=/opt/lavapipe/lvp_icd.json xvfb-run -a -s "-screen 0 1280x720x24" \
##     godot --rendering-method forward_plus --resolution 1280x720 --fixed-fps 30 \
##     --write-movie out/clip.avi --script res://tools/combat_fx_clip.gd [-- --only=block|dash|clash_a|clash_b]

const HEIR: Color = Color(1.0, 0.32, 0.22)
const USURPER: Color = Color(0.68, 0.36, 1.0)

var w: Node3D
var hero_pivot: Node3D
var foe_pivot: Node3D
var hero: FxMannequin
var foe: FxMannequin
var ha: RigAnimator
var fa: RigAnimator
var cam: Camera3D
var caption: Label
var sub: Label
var slow_fx: SlowTimeFx
var clash_fx: ClashFx
var clash_bar: ClashBar
var impact: ImpactFrame

## The running segment: [name, caption, length in game seconds, playback speed].
var segments: Array = []
var seg: int = -1
var t: float = 0.0  # game seconds into the segment
var fired: Dictionary = {}
var slow_left: float = 0.0
var break_slow_left: float = 0.0
var lunges: Array = []  # [pivot, seconds_left, metres_per_second]
var seg_speed: float = 1.0
var cam_push: float = 0.0
var taps: Vector2 = Vector2.ZERO
var rng := RandomNumberGenerator.new()
var done: bool = false
var tail: int = 0
var parry_style: StringName = &"glint"


func _initialize() -> void:
	rng.seed = 12
	var only: String = ""
	for a: String in OS.get_cmdline_user_args():
		if a.begins_with("--only="):
			only = a.substr(7)
		if a == "--parry=star":
			parry_style = &"star"
	var all: Array = [
		["block", "Perfect block", 2.1, 1.0],
		["block", "Perfect block  (replay x0.25)", 2.1, 0.25],
		["dash", "Perfect dash", 1.9, 1.0],
		["clash_a", "Barrage clash  -  option A: tug-of-war on the fighters", 4.2, 1.0],
		["clash_b", "Barrage clash  -  option B: HUD bar", 4.2, 1.0],
	]
	for s: Array in all:
		if only == "" or s[0] == only:
			segments.append(s)
	_build_world()


func _build_world() -> void:
	w = Node3D.new()
	root.add_child(w)
	var env := WorldEnvironment.new()
	var e := Environment.new()
	var sky := Sky.new()
	var sm := ProceduralSkyMaterial.new()
	sm.sky_top_color = Color(0.2, 0.14, 0.32)
	sm.sky_horizon_color = Color(0.85, 0.42, 0.32)
	sm.ground_horizon_color = Color(0.3, 0.2, 0.26)
	sm.ground_bottom_color = Color(0.08, 0.06, 0.1)
	sky.sky_material = sm
	e.background_mode = Environment.BG_SKY
	e.sky = sky
	e.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	e.ambient_light_color = Color(0.55, 0.5, 0.62)
	e.ambient_light_energy = 0.7
	e.tonemap_mode = Environment.TONE_MAPPER_FILMIC
	e.glow_enabled = true
	e.glow_intensity = 0.8
	e.glow_strength = 1.0
	e.glow_bloom = 0.0
	e.glow_hdr_threshold = 1.0
	e.glow_blend_mode = Environment.GLOW_BLEND_MODE_SCREEN
	env.environment = e
	w.add_child(env)
	var sun := DirectionalLight3D.new()
	sun.rotation_degrees = Vector3(-42, 28, 0)
	sun.light_color = Color(1.0, 0.92, 0.82)
	sun.shadow_enabled = true
	w.add_child(sun)
	var rim := DirectionalLight3D.new()
	rim.rotation_degrees = Vector3(-15, 205, 0)
	rim.light_color = Color(0.7, 0.5, 1.0)
	rim.light_energy = 0.7
	w.add_child(rim)
	# A plain yard floor with a few crates, so warps and the slow-time wash have
	# something to work on.
	var floor := MeshInstance3D.new()
	var pm := PlaneMesh.new()
	pm.size = Vector2(40, 40)
	floor.mesh = pm
	var fm := StandardMaterial3D.new()
	fm.albedo_color = Color(0.36, 0.3, 0.3)
	fm.diffuse_mode = BaseMaterial3D.DIFFUSE_TOON
	floor.material_override = fm
	w.add_child(floor)
	var crate_cols: Array[Color] = [Color(0.55, 0.36, 0.2), Color(0.25, 0.4, 0.45), Color(0.6, 0.5, 0.25)]
	for i: int in 9:
		var c := MeshInstance3D.new()
		var b := BoxMesh.new()
		var s: float = rng.randf_range(0.6, 1.4)
		b.size = Vector3(s, s, s)
		c.mesh = b
		var cm := StandardMaterial3D.new()
		cm.albedo_color = crate_cols[i % 3]
		cm.diffuse_mode = BaseMaterial3D.DIFFUSE_TOON
		c.material_override = cm
		c.position = Vector3(rng.randf_range(-7, 7), s * 0.5, rng.randf_range(-9, -3))
		c.rotation.y = rng.randf_range(0, PI)
		w.add_child(c)

	hero_pivot = Node3D.new()
	hero_pivot.rotation.y = -PI * 0.5
	w.add_child(hero_pivot)
	hero = FxMannequin.new()
	hero_pivot.add_child(hero)
	ha = RigAnimator.new()
	hero.add_child(ha)
	foe_pivot = Node3D.new()
	foe_pivot.rotation.y = PI * 0.5
	w.add_child(foe_pivot)
	foe = FxMannequin.new()
	foe.main = Color(0.38, 0.16, 0.6)
	foe.second = Color(0.12, 0.1, 0.16)
	foe.skin = Color(0.9, 0.84, 0.86)
	foe.accent = Color(0.75, 0.95, 0.4)
	foe.hair = Color(0.95, 0.9, 0.7)
	foe_pivot.add_child(foe)
	fa = RigAnimator.new()
	foe.add_child(fa)
	ha.setup(hero.build())
	fa.setup(foe.build())
	for a: RigAnimator in [ha, fa]:
		a.fight_stance = true

	slow_fx = SlowTimeFx.new()
	w.add_child(slow_fx)
	impact = ImpactFrame.new()
	w.add_child(impact)
	clash_fx = ClashFx.new()
	clash_fx.color_a = HEIR
	clash_fx.color_b = USURPER
	w.add_child(clash_fx)
	cam = Camera3D.new()
	cam.fov = 38
	w.add_child(cam)
	cam.current = true

	var layer := CanvasLayer.new()
	root.add_child(layer)
	clash_bar = ClashBar.new()
	clash_bar.color_a = HEIR
	clash_bar.color_b = USURPER
	layer.add_child(clash_bar)
	caption = Label.new()
	caption.position = Vector2(28, 84)
	caption.add_theme_font_size_override("font_size", 30)
	caption.add_theme_color_override("font_outline_color", Color(0.1, 0.07, 0.12))
	caption.add_theme_constant_override("outline_size", 8)
	layer.add_child(caption)
	sub = Label.new()
	sub.position = Vector2(30, 124)
	sub.add_theme_font_size_override("font_size", 20)
	sub.add_theme_color_override("font_color", Color(1.0, 0.85, 0.4))
	sub.add_theme_color_override("font_outline_color", Color(0.1, 0.07, 0.12))
	sub.add_theme_constant_override("outline_size", 6)
	layer.add_child(sub)
	_next_segment()


func _next_segment() -> void:
	seg += 1
	if seg >= segments.size():
		done = true
		return
	var s: Array = segments[seg]
	caption.text = s[1]
	sub.text = ""
	seg_speed = float(s[3])
	t = 0.0
	fired.clear()
	lunges.clear()
	slow_left = 0.0
	break_slow_left = 0.0
	taps = Vector2.ZERO
	var gap: float = 1.25 if String(s[0]).begins_with("clash") else 1.5
	hero_pivot.position = Vector3(-gap * 0.5, 0, 0)
	foe_pivot.position = Vector3(gap * 0.5, 0, 0)
	for a: RigAnimator in [ha, fa]:
		a.cancel_moves()
		a.set_clash(false)
		a.set_guard(false)
	clash_fx.show_balance = s[0] == "clash_a"


func _at(key: String, when: float) -> bool:
	if t >= when and not fired.has(key):
		fired[key] = true
		print("[mark] %s %s frame %d" % [segments[seg][0], key, Engine.get_process_frames()])
		return true
	return false


func _lunge(p: Node3D, metres: float, seconds: float) -> void:
	lunges.append([p, seconds, metres / seconds])


func _process(delta: float) -> bool:
	if done:
		tail += 1
		return tail > 10
	var name: String = segments[seg][0]
	match name:
		"block":
			_block_beat()
		"dash":
			_dash_beat()
		_:
			_clash_beat(name == "clash_b")
	for l: Array in lunges:
		if float(l[1]) > 0.0:
			var p: Node3D = l[0]
			var step: float = minf(delta, float(l[1]))
			p.position += -p.global_basis.z * float(l[2]) * step
			l[1] = float(l[1]) - step
	# Slow time (both fighters at 40%) and slow-mo on key moments, on top of the
	# segment's playback speed.
	var scale: float = seg_speed
	if slow_left > 0.0:
		slow_left -= delta
		scale *= 0.4
	if break_slow_left > 0.0:
		break_slow_left -= delta
		scale *= 0.3
	Engine.time_scale = scale
	if ha.rig.has("head") and fa.rig.has("head"):
		ha.look_at_point((fa.rig["head"] as Node3D).global_position)
		fa.look_at_point((ha.rig["head"] as Node3D).global_position)
	_camera(name, delta)
	t += delta
	if t >= float(segments[seg][2]):
		_next_segment()
	return false


func _camera(name: String, delta: float) -> void:
	var mid: Vector3 = (hero_pivot.position + foe_pivot.position) * 0.5
	var close: bool = name.begins_with("clash")
	var target_push: float = 1.0 if close and clash_fx.active else 0.0
	cam_push = lerpf(cam_push, target_push, 1.0 - exp(-delta * 1.5))
	var dist: float = lerpf(4.3, 3.4, cam_push)
	cam.position = mid + Vector3(0.9 * (1.0 - cam_push * 0.4), 1.45, dist)
	cam.look_at(mid + Vector3(0, 1.2, 0), Vector3.UP)


## Game seconds this frame (30 fps movie, scaled by the current time scale).
func _dt() -> float:
	return (1.0 / 30.0) * Engine.time_scale


func _bodies() -> Array[Node3D]:
	var b: Array[Node3D] = [hero_pivot, foe_pivot]
	return b


func _block_beat() -> void:
	if _at("guard", 0.05):
		ha.set_guard(true)
		sub.text = "rival throws a heavy, hero taps guard just before it lands"
	if _at("swing", 0.35):
		fa.play_move_kind("r", &"heavy", 18, 4, 28)
		_lunge(foe_pivot, 0.35, 0.15)
	if _at("contact", 0.65):
		var at: Vector3 = (ha.rig["hand_l"] as Node3D).global_position.lerp((fa.rig["hand_r"] as Node3D).global_position, 0.5)
		at.y = maxf(at.y, 1.35)
		ha.set_guard(false)
		ha.perfect_block()
		fa.stagger(40)
		ha.freeze(0.08)
		fa.freeze(0.08)
		DeflectFx.play(w, at, Vector3(-1, 0, 0), 1.0, parry_style)
		slow_left = 0.3 * 0.4  # 0.3 s of game time at 40% speed
		slow_fx.start(0.3 * 0.4 * seg_speed, _bodies(), at)
		sub.text = "guard spark + slow time (both fighters 40%, 0.3 s)"
	if _at("punish", 1.3):
		ha.play_move_kind("r", &"jab", 6, 3, 12)
		_lunge(hero_pivot, 0.3, 0.1)
		sub.text = "the opening: rival is staggered"
	if _at("punish_hit", 1.42):
		fa.hit_by(true, false)
		HitFx.impact(w, (fa.rig["torso"] as Node3D).global_position + Vector3(0, 0.25, 0), HitFx.Kind.LIGHT, Vector3(1, 0, 0))
		ha.freeze(0.06)
		fa.freeze(0.06)


func _dash_beat() -> void:
	if _at("intro", 0.05):
		sub.text = "rival jabs, hero dashes through it in the first frames"
	if _at("swing", 0.26):
		fa.play_move_kind("r", &"jab", 8, 3, 14)
		_lunge(foe_pivot, 0.25, 0.1)
	if _at("dash", 0.36):
		ha.dash(10)
	if _at("perfect", 0.41):
		var at: Vector3 = (hero_pivot.position + foe_pivot.position) * 0.5 + Vector3(0, 1.3, 0)
		slow_left = 0.3 * 0.4
		slow_fx.start(0.3 * 0.4 * seg_speed, _bodies(), at)
		sub.text = "perfect dash: same slow time"
		var cols: Gradient = FxKit.ramp([Color(1, 1, 1, 1), Color(0.5, 0.95, 1.0, 1.0), Color(0.3, 0.5, 1.0, 0.0)], [0.0, 0.4, 1.0])
		FxKit.streak_burst(w, hero_pivot.position + Vector3(0, 1.1, 0), Vector3(-1, 0.2, 0), 25.0, 14, 6.0, 0.45, cols, 0.35)
		FxKit.spawn_ring(w, hero_pivot.position + Vector3(0, 1.1, 0), FxKit.facing_camera(w, hero_pivot.position), 0.1, 0.7, 0.25, Color(0.6, 0.95, 1.0), 2.5)
	# The quickstep: forward through the jab and out past the rival's side (i-frames).
	if fired.has("dash") and t < 0.62:
		hero_pivot.position += Vector3(3.8, 0.0, 2.4) * _dt()


func _clash_beat(hud: bool) -> void:
	var a_pt: Vector3 = hero_pivot.position + Vector3(0.55, 1.3, 0)
	var b_pt: Vector3 = foe_pivot.position + Vector3(-0.55, 1.3, 0)
	if _at("barrage", 0.25):
		for an: RigAnimator in [ha, fa]:
			an.start_barrage()
		sub.text = "both barrage into each other"
	if _at("lock", 0.5):
		for an: RigAnimator in [ha, fa]:
			an.set_clash(true)
		clash_fx.start(a_pt, b_pt)
		if hud:
			clash_bar.show_clash(true)
		sub.text = "clash: mash E to push" + ("" if hud else " (the meeting point and colours show who's ahead)")
	if clash_fx.active:
		clash_fx.set_points(a_pt, b_pt)
		# Scripted mashing: even at first, then the winner pulls ahead.
		var winner: float = -1.0 if hud else 1.0
		var k: float = clampf((t - 0.5) / 2.6, 0.0, 1.0)
		var rate_a: float = 7.0 + (3.0 * k if winner > 0 else -2.5 * k)
		var rate_b: float = 7.0 + (3.0 * k if winner < 0 else -2.5 * k)
		var dt: float = _dt()
		if rng.randf() < rate_a * dt:
			taps.x += 1
			clash_fx.tap(1)
			if hud:
				clash_bar.tap()
		if rng.randf() < rate_b * dt:
			taps.y += 1
			clash_fx.tap(-1)
		var bal: float = clampf((taps.x - taps.y) / 6.0, -1.0, 1.0)
		clash_fx.balance = bal
		clash_bar.balance = bal
		# The losing side gets shoved back a little.
		hero_pivot.position.x = -0.625 - maxf(0.0, -bal) * 0.12
		foe_pivot.position.x = 0.625 + maxf(0.0, bal) * 0.12
	if _at("slowmo", 3.05):
		break_slow_left = 0.25
		sub.text = "the break (slowed down here)"
	if _at("break", 3.15):
		var win: int = -1 if hud else 1
		var at: Vector3 = clash_fx.contact()
		clash_fx.balance = float(win)
		clash_fx.finish(win)
		if hud:
			clash_bar.finish(win)
		impact.flash(0.12, _bodies(), at)
		for an: RigAnimator in [ha, fa]:
			an.set_clash(false)
			an.stop_barrage()
		var loser: RigAnimator = fa if win > 0 else ha
		var winner_a: RigAnimator = ha if win > 0 else fa
		loser.hit_by(true, true)
		winner_a.play_move_kind("r", &"heavy", 2, 4, 20)
		ha.freeze(0.12)
		fa.freeze(0.12)
		_lunge(foe_pivot if win > 0 else hero_pivot, -1.4, 0.35)
		sub.text = ("hero" if win > 0 else "rival") + " wins the clash"
