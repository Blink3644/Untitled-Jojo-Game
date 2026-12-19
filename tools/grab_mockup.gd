extends SceneTree
## Mockup clip for the grab (collar grab, knee, shove throw), its whiff and a throw
## break. Poses are laid over RigAnimator's fight stance by a keyframe track per fighter,
## so this is a preview of the look, not the game code. Needs pack models with parts
## (josuke, dio) in user://characters/.
##   VK_ICD_FILENAMES=/opt/lavapipe/lvp_icd.json xvfb-run -a godot --rendering-method forward_plus \
##     --resolution 1280x720 --fixed-fps 60 --write-movie out/f.png --script res://tools/grab_mockup.gd
## Frame numbers below are fight frames (60 per second).

const GAP: float = 1.15  # distance between the two fighters' feet at the start

var f: int = 0
var world: Node3D
var a_pivot: Node3D
var b_pivot: Node3D
var a_model: CharacterModel
var b_model: CharacterModel
var a_anim: RigAnimator
var b_anim: RigAnimator
var cam: Camera3D
var title: Label
var sub: Label
var tag: Label
var fx_done: Dictionary = {}
var a_over: Overrider
var b_over: Overrider

# Poses (degrees, same convention as data/animation/rig_animation_default.tres). The lead
# (left) hand grabs, the rear (right) knee drives in, then both palms shove.
const REACH: Dictionary = {
	"hips": Vector3(0, -12, 0), "torso": Vector3(-8, 4, 0), "head": Vector3(-6, 6, 0),
	"arm_l": Vector3(100, 0, 14), "forearm_l": Vector3(8, 0, 0), "hand_l": Vector3(-10, 0, 0),
	"arm_r": Vector3(45, 0, 12), "forearm_r": Vector3(105, 0, 0),
	"leg_l": Vector3(28, 12, -4), "shin_l": Vector3(-26, 0, 0), "leg_r": Vector3(-22, 12, 4), "shin_r": Vector3(-12, 0, 0),
}
const HOLD: Dictionary = {
	"hips": Vector3(0, -10, 0), "torso": Vector3(2, 4, 0), "head": Vector3(-10, 4, 0),
	"arm_l": Vector3(102, 0, 10), "forearm_l": Vector3(14, 0, 0), "hand_l": Vector3(-20, 0, 0),
	"arm_r": Vector3(40, 0, 14), "forearm_r": Vector3(110, 0, 0),
	"leg_l": Vector3(20, 12, -4), "shin_l": Vector3(-22, 0, 0), "leg_r": Vector3(-18, 12, 4), "shin_r": Vector3(-16, 0, 0),
}
const KNEE_UP: Dictionary = {
	"hips": Vector3(0, -6, 0), "torso": Vector3(-4, 2, 0), "head": Vector3(-12, 0, 0),
	"arm_l": Vector3(96, 0, 10), "forearm_l": Vector3(22, 0, 0), "hand_l": Vector3(-20, 0, 0),
	"arm_r": Vector3(20, 0, 22), "forearm_r": Vector3(100, 0, 0),
	"leg_l": Vector3(-4, 8, 0), "shin_l": Vector3(-14, 0, 0), "leg_r": Vector3(40, 6, 0), "shin_r": Vector3(-110, 0, 0),
	"foot_r": Vector3(-20, 0, 0),
}
const KNEE_HIT: Dictionary = {
	"hips": Vector3(-8, -4, 0), "torso": Vector3(6, 2, 0), "head": Vector3(-14, 0, 0),
	"arm_l": Vector3(84, 0, 8), "forearm_l": Vector3(38, 0, 0), "hand_l": Vector3(-25, 0, 0),
	"arm_r": Vector3(-10, 0, 26), "forearm_r": Vector3(95, 0, 0),
	"leg_l": Vector3(-10, 6, 0), "shin_l": Vector3(-8, 0, 0), "leg_r": Vector3(100, 4, 0), "shin_r": Vector3(-120, 0, 0),
	"foot_r": Vector3(-35, 0, 0),
}
const SHOVE: Dictionary = {
	"hips": Vector3(0, -2, 0), "torso": Vector3(-14, 0, 0), "head": Vector3(-8, 0, 0),
	"arm_l": Vector3(92, 0, 10), "forearm_l": Vector3(6, 0, 0), "hand_l": Vector3(-55, 0, 0),
	"arm_r": Vector3(92, 0, -10), "forearm_r": Vector3(6, 0, 0), "hand_r": Vector3(-55, 0, 0),
	"leg_l": Vector3(34, 4, 0), "shin_l": Vector3(-30, 0, 0), "leg_r": Vector3(-30, 4, 0), "shin_r": Vector3(-4, 0, 0),
}
# Headbutt finisher: the grip yanks them in as the head cocks back, then snaps into theirs.
const HB_WIND: Dictionary = {
	"hips": Vector3(0, -8, 0), "torso": Vector3(14, 2, 0), "head": Vector3(20, 0, 0),
	"arm_l": Vector3(104, 0, 10), "forearm_l": Vector3(34, 0, 0), "hand_l": Vector3(-20, 0, 0),
	"arm_r": Vector3(10, 0, 24), "forearm_r": Vector3(90, 0, 0),
	"leg_l": Vector3(24, 10, -4), "shin_l": Vector3(-26, 0, 0), "leg_r": Vector3(-20, 10, 4), "shin_r": Vector3(-18, 0, 0),
}
const HB_HIT: Dictionary = {
	"hips": Vector3(-6, -4, 0), "torso": Vector3(-22, 0, 0), "head": Vector3(-30, 0, 0),
	"arm_l": Vector3(84, 0, 10), "forearm_l": Vector3(62, 0, 0), "hand_l": Vector3(-25, 0, 0),
	"arm_r": Vector3(-14, 0, 26), "forearm_r": Vector3(80, 0, 0),
	"leg_l": Vector3(38, 6, -4), "shin_l": Vector3(-36, 0, 0), "leg_r": Vector3(-30, 6, 4), "shin_r": Vector3(-6, 0, 0),
}
const HEADBUTTED: Dictionary = {
	"hips": Vector3(0, 0, 0), "torso": Vector3(18, 0, 0), "head": Vector3(42, 0, 0),
	"arm_l": Vector3(60, 0, 20), "forearm_l": Vector3(50, 0, 0),
	"arm_r": Vector3(30, 0, -50), "forearm_r": Vector3(30, 0, 0),
	"leg_l": Vector3(10, 0, 0), "shin_l": Vector3(-20, 0, 0), "foot_l": Vector3(30, 0, 0),
	"leg_r": Vector3(-6, 0, 0), "shin_r": Vector3(-26, 0, 0), "foot_r": Vector3(34, 0, 0),
}
const WHIFF: Dictionary = {
	"hips": Vector3(0, -20, 0), "torso": Vector3(-14, 10, 0), "head": Vector3(-4, 12, 0),
	"arm_l": Vector3(96, 0, 20), "forearm_l": Vector3(4, 0, 0), "hand_l": Vector3(-5, 0, 0),
	"arm_r": Vector3(20, 0, 30), "forearm_r": Vector3(80, 0, 0),
	"leg_l": Vector3(34, 14, -4), "shin_l": Vector3(-32, 0, 0), "leg_r": Vector3(-30, 14, 4), "shin_r": Vector3(-6, 0, 0),
}
# Victim poses.
const CAUGHT: Dictionary = {
	"hips": Vector3(0, 0, 0), "torso": Vector3(-6, 0, 0), "head": Vector3(22, 0, 0),
	"arm_l": Vector3(70, 0, 10), "forearm_l": Vector3(70, 0, 0), "hand_l": Vector3(-20, 0, 0),
	"arm_r": Vector3(14, 0, -40), "forearm_r": Vector3(30, 0, 0), "hand_r": Vector3(-10, 0, 0),
	"leg_l": Vector3(8, 0, 0), "shin_l": Vector3(-14, 0, 0), "foot_l": Vector3(30, 0, 0),
	"leg_r": Vector3(-4, 0, 0), "shin_r": Vector3(-22, 0, 0), "foot_r": Vector3(34, 0, 0),
}
const FOLDED: Dictionary = {
	"hips": Vector3(0, 0, 0), "torso": Vector3(-34, 0, 0), "head": Vector3(-18, 0, 0),
	"arm_l": Vector3(70, 0, 10), "forearm_l": Vector3(90, 0, 0),
	"arm_r": Vector3(60, 0, -10), "forearm_r": Vector3(100, 0, 0),
	"leg_l": Vector3(34, 0, 0), "shin_l": Vector3(-50, 0, 0), "foot_l": Vector3(20, 0, 0),
	"leg_r": Vector3(24, 0, 0), "shin_r": Vector3(-60, 0, 0), "foot_r": Vector3(24, 0, 0),
}
const FLUNG: Dictionary = {
	"hips": Vector3(0, 0, 0), "torso": Vector3(24, 0, 0), "head": Vector3(22, 0, 0),
	"arm_l": Vector3(40, 0, -70), "forearm_l": Vector3(30, 0, 0),
	"arm_r": Vector3(40, 0, 70), "forearm_r": Vector3(30, 0, 0),
	"leg_l": Vector3(46, 0, 0), "shin_l": Vector3(-40, 0, 0),
	"leg_r": Vector3(26, 0, 0), "shin_r": Vector3(-60, 0, 0),
}
const LANDED: Dictionary = {
	"hips": Vector3(0, 0, 0), "torso": Vector3(-20, 0, 0), "head": Vector3(-6, 0, 0),
	"arm_l": Vector3(30, 0, -30), "forearm_l": Vector3(40, 0, 0),
	"arm_r": Vector3(40, 0, 30), "forearm_r": Vector3(40, 0, 0),
	"leg_l": Vector3(50, 0, -10), "shin_l": Vector3(-90, 0, 0),
	"leg_r": Vector3(10, 0, 10), "shin_r": Vector3(-60, 0, 0),
}
const BLOCK: Dictionary = {
	"arm_l": Vector3(95, 0, 45), "arm_r": Vector3(95, 0, -45), "forearm_l": Vector3(90, 0, 20), "forearm_r": Vector3(90, 0, -20),
	"hand_l": Vector3(-10, 0, 0), "hand_r": Vector3(-10, 0, 0), "head": Vector3(-8, 0, 0), "torso": Vector3(-7, 8, 0),
}
const BREAK_A: Dictionary = {
	"hips": Vector3(0, -6, 0), "torso": Vector3(14, 0, 0), "head": Vector3(10, 0, 0),
	"arm_l": Vector3(120, 0, -40), "forearm_l": Vector3(30, 0, 0), "arm_r": Vector3(70, 0, 40), "forearm_r": Vector3(60, 0, 0),
	"leg_l": Vector3(10, 10, 0), "shin_l": Vector3(-16, 0, 0), "leg_r": Vector3(-26, 10, 0), "shin_r": Vector3(-24, 0, 0),
}

# Segments: [start, end, title, subtitle].
const SEGMENTS: Array = [
	[0, 150, "GRAB  vs  BLOCK", "Grab beats block: collar grab, knee, headbutt"],
	[150, 250, "GRAB WHIFF", "Nothing to catch: long recovery, open to a punish"],
	[250, 340, "THROW BREAK", "Press grab back within 0.2 s of being caught"],
]

# Tracks: [frame, pose, open hands, pivot forward m, pivot up m]. Pose {} = the stance.
var a_track: Array = []
var b_track: Array = []


func _initialize() -> void:
	if not CharacterModel.require_rigged(self, ["josuke", "dio"]):
		return
	world = Node3D.new()
	root.add_child(world)
	_build_stage()
	a_pivot = Node3D.new()
	world.add_child(a_pivot)
	a_model = CharacterModel.new()
	a_model.model_id = "josuke"
	a_pivot.add_child(a_model)
	a_anim = RigAnimator.new()
	a_model.add_child(a_anim)
	b_pivot = Node3D.new()
	world.add_child(b_pivot)
	b_model = CharacterModel.new()
	b_model.model_id = "dio"
	b_pivot.add_child(b_model)
	b_anim = RigAnimator.new()
	b_model.add_child(b_anim)
	a_over = Overrider.new()
	a_over.process_priority = 50
	world.add_child(a_over)
	b_over = Overrider.new()
	b_over.process_priority = 50
	world.add_child(b_over)
	cam = Camera3D.new()
	cam.fov = 34
	world.add_child(cam)
	cam.current = true
	var layer := CanvasLayer.new()
	root.add_child(layer)
	title = _label(layer, Vector2(36, 24), 40, Color(1, 0.86, 0.3))
	sub = _label(layer, Vector2(38, 76), 24, Color(1, 1, 1))
	tag = _label(layer, Vector2(38, 640), 30, Color(1, 1, 1))


func _label(layer: CanvasLayer, at: Vector2, size: int, col: Color) -> Label:
	var l := Label.new()
	l.position = at
	l.add_theme_font_size_override("font_size", size)
	l.add_theme_color_override("font_color", col)
	l.add_theme_color_override("font_outline_color", Color(0, 0, 0))
	l.add_theme_constant_override("outline_size", 8)
	layer.add_child(l)
	return l


func _build_stage() -> void:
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
	e.glow_enabled = true
	e.glow_intensity = 0.6
	e.glow_hdr_threshold = 1.2
	env.environment = e
	world.add_child(env)
	var sun := DirectionalLight3D.new()
	sun.rotation_degrees = Vector3(-48, 215, 0)
	sun.light_color = Color(1.0, 0.92, 0.82)
	sun.shadow_enabled = true
	world.add_child(sun)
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
	world.add_child(floor)
	# A few crates behind the fighters for depth.
	for c: Array in [[Vector3(-3.2, 0.5, -4.5), 1.0], [Vector3(-2.1, 0.35, -4.9), 0.7], [Vector3(3.6, 0.6, -5.2), 1.2]]:
		var box := MeshInstance3D.new()
		var bm := BoxMesh.new()
		bm.size = Vector3.ONE * float(c[1])
		box.mesh = bm
		var mat := StandardMaterial3D.new()
		mat.albedo_color = Color(0.45, 0.3, 0.22)
		box.material_override = mat
		box.position = c[0]
		world.add_child(box)


func _segment() -> Array:
	for s: Array in SEGMENTS:
		if f >= int(s[0]) and f < int(s[1]):
			return s
	return SEGMENTS[-1]


## Builds both tracks for the segment that starts at `s0`.
func _tracks_for(s0: int) -> void:
	if s0 == 0:
		# Defender holds block; attacker reaches (startup 8), catches (hitstop), lifts,
		# knees (hit), shoves (throw), recovers. Defender is lifted, folds, is flung, lands.
		# The caught fighter's collar is pinned to the thrower's grabbing hand (last value:
		# 1 = pinned), so the grip always lands, wherever the two stand.
		a_track = [[0, {}, false, 0.0, 0.0], [12, {}, false, 0.0, 0.0], [20, REACH, true, 0.22, 0.0], [23, REACH, false, 0.22, 0.0],
			[38, HOLD, false, 0.18, 0.0], [46, KNEE_UP, false, 0.18, 0.0], [52, KNEE_HIT, false, 0.2, 0.0], [62, KNEE_HIT, false, 0.2, 0.0],
			[69, HB_WIND, false, 0.18, 0.0], [73, HB_HIT, false, 0.24, 0.0], [80, HB_HIT, false, 0.24, 0.0], [112, {}, false, 0.24, 0.0], [150, {}, false, 0.24, 0.0]]
		b_track = [[0, BLOCK, false, 0.0, 0.0, 0.0], [18, BLOCK, false, 0.0, 0.0, 0.0], [21, CAUGHT, true, 0.0, 0.0, 1.0],
			[38, CAUGHT, true, 0.0, 0.0, 1.0], [46, CAUGHT, true, 0.0, 0.0, 1.0], [52, FOLDED, false, 0.0, 0.0, 1.0], [62, FOLDED, false, 0.0, 0.0, 1.0],
			[69, CAUGHT, false, 0.0, 0.0, 1.0], [73, HEADBUTTED, false, 0.0, 0.0, 1.0], [80, HEADBUTTED, false, 0.0, 0.0, 1.0],
			[84, FLUNG, false, -0.3, 0.3, 0.0], [92, FLUNG, false, -1.0, 0.5, 0.0], [102, FLUNG, false, -1.8, 0.2, 0.0],
			[108, LANDED, false, -2.1, 0.0, 0.0], [124, LANDED, false, -2.3, 0.0, 0.0], [150, {}, false, -2.3, 0.0, 0.0]]
	elif s0 == 150:
		# Defender back-steps out of range; the attacker grabs air and stumbles.
		a_track = [[0, {}, false, 0.0, 0.0], [14, {}, false, 0.0, 0.0], [22, REACH, true, 0.22, 0.0], [28, WHIFF, true, 0.34, 0.0],
			[58, WHIFF, true, 0.36, 0.0], [76, {}, false, 0.36, 0.0], [100, {}, false, 0.36, 0.0]]
		b_track = [[0, {}, false, 0.0, 0.0], [12, {}, false, 0.0, 0.0], [22, {}, false, -0.55, 0.0], [100, {}, false, -0.55, 0.0]]
	else:
		# Both reach; the defender answers inside the window and the hands knock apart.
		a_track = [[0, {}, false, 0.0, 0.0], [12, {}, false, 0.0, 0.0], [20, REACH, true, 0.22, 0.0], [24, REACH, true, 0.22, 0.0],
			[32, BREAK_A, true, -0.35, 0.0], [44, BREAK_A, true, -0.45, 0.0], [70, {}, false, -0.45, 0.0], [90, {}, false, -0.45, 0.0]]
		b_track = [[0, {}, false, 0.0, 0.0], [20, {}, false, 0.0, 0.0], [23, CAUGHT, true, 0.0, 0.0, 1.0], [27, CAUGHT, true, 0.0, 0.0, 1.0], [32, BREAK_A, true, -0.35, 0.0, 0.0],
			[44, BREAK_A, true, -0.45, 0.0], [70, {}, false, -0.45, 0.0], [90, {}, false, -0.45, 0.0]]


func _process(_delta: float) -> bool:
	var seg: Array = _segment()
	var s0: int = int(seg[0])
	var lf: int = f - s0
	if lf == 0:
		_tracks_for(s0)
		fx_done.clear()
		a_pivot.position = Vector3(-GAP * 0.5, 0, 0)
		a_pivot.rotation.y = -PI * 0.5
		b_pivot.position = Vector3(GAP * 0.5, 0, 0)
		b_pivot.rotation.y = PI * 0.5
		if f == 0:
			a_anim.setup_from_model(a_model)
			b_anim.setup_from_model(b_model)
		for anim: RigAnimator in [a_anim, b_anim]:
			anim.fight_stance = true
			anim.look_enabled = false
		a_over.setup(a_anim, a_model)
		b_over.setup(b_anim, b_model)
	title.text = seg[2]
	sub.text = seg[3]
	var a_now: Array = _sample(a_track, lf)
	var b_now: Array = _sample(b_track, lf)
	a_over.pose = a_now[0]
	a_over.weight = a_now[1]
	a_over.open = a_now[2]
	b_over.pose = b_now[0]
	b_over.weight = b_now[1]
	b_over.open = b_now[2]
	b_over.pin = float(b_now[5])
	b_over.pin_hand = a_anim.rig.get("hand_l") as Node3D
	b_over.pin_forearm = a_anim.rig.get("forearm_l") as Node3D
	b_over.pivot = b_pivot
	a_over.process_priority = 50
	b_over.process_priority = 60
	if f % 30 == 0 and b_over.pin > 0.0:
		print("pin gap ", b_over.last_gap)
	a_pivot.position = Vector3(-GAP * 0.5 + float(a_now[3]), float(a_now[4]), 0)
	b_pivot.position = Vector3(GAP * 0.5 - float(b_now[3]), float(b_now[4]), 0)
	_beats(s0, lf)
	var mid: Vector3 = (a_pivot.position + b_pivot.position) * 0.5
	mid.x = clampf(mid.x, -0.3, 1.2)
	# From the fighters' lead-hand side (the attacker's left), so the grabbing arm shows.
	cam.position = Vector3(mid.x - 0.4, 1.6, -5.6)
	cam.look_at(Vector3(mid.x, 1.0 + 0.2 * clampf(float(b_now[5]), 0.0, 1.0), 0), Vector3.UP)
	cam.fov = lerpf(34.0, 27.0, clampf(float(b_now[5]), 0.0, 1.0))
	f += 1
	return f >= int(SEGMENTS[-1][1])


## Labels and effects for each beat.
func _beats(s0: int, lf: int) -> void:
	var text: String = ""
	var contact: Vector3 = (a_pivot.position + b_pivot.position) * 0.5 + Vector3(0, 1.45, 0)
	if s0 == 0:
		if lf < 12:
			text = "Defender holds block"
		elif lf < 20:
			text = "Startup 8f: lead hand shoots out"
		elif lf < 38:
			text = "Caught: lifted by the collar (break window 0.2 s)"
		elif lf < 62:
			text = "Knee to the gut"
		elif lf < 100:
			text = "Headbutt: launched, 14 damage total"
		else:
			text = "Thrower recovers first"
		if lf == 20 and _once("catch"):
			a_anim.freeze(0.08)
			b_anim.freeze(0.08)
		if lf == 52 and _once("knee"):
			HitFx.impact(world, contact + Vector3(0, -0.45, 0), HitFx.Kind.LIGHT, Vector3(1, 0, 0))
		if lf == 73 and _once("headbutt"):
			var heads: Vector3 = ((a_anim.rig["head"] as Node3D).global_position + (b_anim.rig["head"] as Node3D).global_position) * 0.5 + Vector3(0, 0.1, 0)
			HitFx.impact(world, heads, HitFx.Kind.HEAVY, Vector3(1, 0, 0))
	elif s0 == 150:
		if lf < 14:
			text = "Defender reads it and steps back"
		elif lf < 28:
			text = "Startup 8f"
		elif lf < 76:
			text = "Whiff: 30f stuck reaching"
		else:
			text = "Back to stance"
	else:
		if lf < 20:
			text = "Both go for the grab"
		elif lf < 32:
			text = "Caught, but the defender presses grab in time"
		else:
			text = "THROW BREAK: pushed apart, no damage"
		if lf == 26 and _once("break"):
			HitFx.impact(world, contact, HitFx.Kind.BLOCK, Vector3(1, 0, 0))
	tag.text = text


func _once(key: String) -> bool:
	if fx_done.has(key):
		return false
	fx_done[key] = true
	return true


## The pose at frame `lf`: [pose, weight, open hands, forward, up]. Between two keys the
## parts ease (smoothstep); a key with an empty pose fades the overlay out.
func _sample(track: Array, lf: int) -> Array:
	var prev: Array = track[0]
	var next: Array = track[-1]
	for i: int in track.size() - 1:
		if lf >= int(track[i][0]) and lf < int(track[i + 1][0]):
			prev = track[i]
			next = track[i + 1]
			break
	if lf >= int(track[-1][0]):
		prev = track[-1]
		next = track[-1]
	var span: float = maxf(float(next[0]) - float(prev[0]), 1.0)
	var u: float = clampf((lf - float(prev[0])) / span, 0.0, 1.0)
	u = u * u * (3.0 - 2.0 * u)
	var pa: Dictionary = prev[1]
	var pb: Dictionary = next[1]
	var pose: Dictionary = {}
	var weight: Dictionary = {}
	var keys: Dictionary = {}
	for k: String in pa:
		keys[k] = true
	for k: String in pb:
		keys[k] = true
	for k: String in keys:
		var wa: float = 1.0 if pa.has(k) else 0.0
		var wb: float = 1.0 if pb.has(k) else 0.0
		var va: Vector3 = pa.get(k, pb.get(k, Vector3.ZERO))
		var vb: Vector3 = pb.get(k, pa.get(k, Vector3.ZERO))
		pose[k] = va.lerp(vb, u)
		weight[k] = lerpf(wa, wb, u)
	var open: bool = bool(prev[2]) if u < 0.5 else bool(next[2])
	var pin_a: float = float(prev[5]) if prev.size() > 5 else 0.0
	var pin_b: float = float(next[5]) if next.size() > 5 else 0.0
	return [pose, weight, open, lerpf(float(prev[3]), float(next[3]), u), lerpf(float(prev[4]), float(next[4]), u), lerpf(pin_a, pin_b, u)]


## Lays the track's pose over what RigAnimator drew this frame (runs after it).
class Overrider:
	extends Node
	var anim: RigAnimator
	var model: CharacterModel
	var pose: Dictionary = {}
	var weight: Dictionary = {}
	var open: bool = false
	## Pinning: the collar is moved onto the thrower's grip by moving `pivot`.
	var pin: float = 0.0
	var pin_hand: Node3D
	var pin_forearm: Node3D
	var pivot: Node3D
	var last_gap: float = 0.0

	func setup(a: RigAnimator, m: CharacterModel) -> void:
		anim = a
		model = m

	func _process(_delta: float) -> void:
		if anim == null:
			return
		for key: String in pose:
			if not anim.rig.has(key):
				continue
			var n: Node3D = anim.rig[key]
			var w: float = float(weight.get(key, 1.0))
			n.rotation_degrees = n.rotation_degrees.lerp(pose[key], w)
		if open:
			for key: String in ["hand_l", "hand_r"]:
				if not anim.rig.has(key):
					continue
				var hand: Node3D = anim.rig[key]
				var fist: Node3D = hand.get_node_or_null("Fist") as Node3D
				var mesh: Node3D = hand.get_node_or_null("Mesh") as Node3D
				if fist != null and mesh != null:
					fist.visible = false
					mesh.visible = true
		if pin > 0.0 and pin_hand != null and pivot != null and anim.rig.has("head"):
			var hand: Vector3 = pin_hand.global_position
			var along: Vector3 = (hand - pin_forearm.global_position).normalized() if pin_forearm != null else Vector3.ZERO
			var grip: Vector3 = hand + along * 0.06
			var head: Node3D = anim.rig["head"]
			var fwd: Vector3 = -pivot.global_transform.basis.z
			var collar: Vector3 = head.global_position + fwd * 0.2 - Vector3.UP * 0.1
			var gap: Vector3 = grip - collar
			last_gap = gap.length()
			pivot.global_position += gap * pin
