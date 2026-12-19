extends SceneTree
## Films one move (or a chain of moves) between two characters, for mockups and reviews.
## Use tools/clip.sh, which runs this, then tools/clip.py (full- and half-speed mp4 plus a
## storyboard PNG). Arguments come after `--` as key=value:
##   move=   heavy | jab | jab1 | jab2 | jab3 | jabs (all three) | hamon_strike | hamon_special
##           | dash_jab | knee | barrage | barrage_finisher | dash_barrage | clash | dash, chained with commas
##           (move=jabs,heavy), or a res:// path to a mockup move (tools/clip_move.gd).
##   a=      attacker model id (default josuke)       b= defender model id (default dio)
##   react=  hit | block | perfect | dash | none (what the defender does; default hit)
##   hold=   barrage length in fight frames (default 60)
##   gap=    start distance between the fighters' feet in metres (default: from the move)
##   fx=     1 | 0, hit sparks (default 1)            title= text for the top label
##   finisher= a punch option for the barrage finisher (tools/clip_moves/finisher_options.gd)
##   kick=     a front kick option (tools/clip_moves/kick_options.gd)
##   view=   camera angle in degrees from the side view toward the defender (default 0; 35 = 3/4)
##   out=    folder for the frames' log (clip.json)
## Frame data comes from data/combat/ and data/animation/, and each move is started the way
## Player._start_animation and Player.show_hit start it, so the clip shows what the game
## does. Frames are written at 60 fps; clip.py plays them at 60 (full) and 30 (half speed).

const PRE: int = 18
const POST: int = 42
const COMBAT_PATH: String = "res://data/combat/combat_tuning.tres"
const MOVEMENT: MovementTuning = preload("res://data/movement_tuning.tres")
const MoveScript := preload("res://tools/clip_move.gd")

var combat: CombatTuning
var opts: Dictionary = {}
var world: Node3D
var a_pivot: Node3D
var b_pivot: Node3D
var a_model: CharacterModel
var b_model: CharacterModel
var a_anim: RigAnimator
var b_anim: RigAnimator
var cam: Camera3D
## Camera shake strength (as CameraRig.shake: ~0.1 light, 0.3 heavy), dying away.
var cam_shake: float = 0.0
var cam_mid: Vector3 = Vector3.ZERO
var title_label: Label
var caption_label: Label
var frame_label: Label

## The chain: each item {kind, move (MoveData or null), script (mockup or null), start}.
var chain: Array = []
var current: int = -1
var move_f: int = 0          # fight frames into the current move (stops during hitstop)
var combo: int = 0
var frame: int = 0           # render frames (60 per second of video)
var end_frame: int = -1
var hitstop_left: float = 0.0
var slow_ticks_left: int = 0
var slow_acc: float = 0.0
var a_vel: float = 0.0       # along the line between the fighters, + = toward the defender
var b_vel: float = 0.0       # + = away from the attacker
var a_last: Vector3
var b_last: Vector3
var dash_left: int = 0
var dash_dir: float = 1.0
var dash_who: Node3D
var lunge_left: int = 0
var lunge_step: float = 0.0
var hits: int = 0
var parried: bool = false
var guard_broken: bool = false
var caption_text: String = ""
var caption_left: int = 0

## For the storyboard: [{frame, label}], and the phase of every render frame.
var keys: Array = []
var phases: Array = []
var pending_keys: Array = []   # [render frame, label]
## Fight frames the defender stays knocked down (a move with knockdown landed), or -1.
var b_down: int = -1
## The defender's height off the ground and vertical speed (a knockdown's flight).
var b_y: float = 0.0
var b_vy: float = 0.0
var b_down_move: MoveData = null
var finisher_option: Dictionary = {}
const FinisherOptions := preload("res://tools/clip_moves/finisher_options.gd")
const KickOptions := preload("res://tools/clip_moves/kick_options.gd")


func _initialize() -> void:
	combat = load(COMBAT_PATH) as CombatTuning
	_read_opts()
	if not CharacterModel.require_rigged(self, [str(opts.a), str(opts.b)]):
		return
	_build_stage()
	a_pivot = _fighter(str(opts.a), -1.0)
	b_pivot = _fighter(str(opts.b), 1.0)
	a_model = a_pivot.get_child(0) as CharacterModel
	b_model = b_pivot.get_child(0) as CharacterModel
	a_anim = a_model.get_child(0) as RigAnimator
	b_anim = b_model.get_child(0) as RigAnimator
	_build_chain()
	if opts.has("finisher"):
		finisher_option = FinisherOptions.apply(a_anim, str(opts.finisher))
		if finisher_option.is_empty():
			push_error("clip: unknown finisher option '%s'" % opts.finisher)
			quit(1)
			return
		for c: Dictionary in chain:
			if c.move != null and _is_finisher(str(c.kind)):
				c.move = (c.move as MoveData).duplicate()
				(c.move as MoveData).lunge = float(finisher_option["lunge"])
	if opts.has("kick"):
		finisher_option = KickOptions.apply(a_anim, str(opts.kick))
		if finisher_option.is_empty():
			push_error("clip: unknown kick option '%s'" % opts.kick)
			quit(1)
			return
	var gap: float = float(opts.gap) if opts.has("gap") else _default_gap()
	a_pivot.position = Vector3(-gap * 0.5, 0, 0)
	b_pivot.position = Vector3(gap * 0.5, 0, 0)
	a_last = a_pivot.position
	b_last = b_pivot.position
	cam_mid = (a_pivot.position + b_pivot.position) * 0.5
	cam = Camera3D.new()
	cam.fov = 38
	world.add_child(cam)
	cam.current = true
	var layer := CanvasLayer.new()
	root.add_child(layer)
	title_label = _label(layer, Vector2(24, 16), 30, Color(1, 0.86, 0.3))
	caption_label = _label(layer, Vector2(26, 58), 22, Color(1, 1, 1))
	frame_label = _label(layer, Vector2(26, 0), 18, Color(0.85, 0.85, 0.9))
	frame_label.anchor_top = 1.0
	frame_label.anchor_bottom = 1.0
	frame_label.offset_top = -34
	title_label.text = str(opts.get("title", _default_title()))
	for c: Dictionary in chain:
		if c.script != null:
			c.script.begin()


func _read_opts() -> void:
	opts = {"move": "heavy", "a": "josuke", "b": "dio", "react": "hit", "hold": "60", "fx": "1", "out": "user://clip"}
	for arg: String in OS.get_cmdline_user_args():
		var eq: int = arg.find("=")
		if eq > 0:
			opts[arg.substr(0, eq).trim_prefix("--")] = arg.substr(eq + 1)


func _fighter(id: String, side: float) -> Node3D:
	var pivot := Node3D.new()
	# Attacker on the left facing +X, defender on the right facing -X (models face -Z).
	pivot.rotation.y = -PI * 0.5 if side < 0.0 else PI * 0.5
	world.add_child(pivot)
	var model := CharacterModel.new()
	model.model_id = id
	pivot.add_child(model)
	var anim := RigAnimator.new()
	model.add_child(anim)
	return pivot


func _label(layer: CanvasLayer, at: Vector2, size: int, col: Color) -> Label:
	var l := Label.new()
	l.position = at
	l.add_theme_font_size_override("font_size", size)
	l.add_theme_color_override("font_color", col)
	l.add_theme_color_override("font_outline_color", Color(0, 0, 0))
	l.add_theme_constant_override("outline_size", 7)
	layer.add_child(l)
	return l


## A dusk sky, a checker floor and two crates: enough depth to read motion, cheap to draw.
func _build_stage() -> void:
	world = Node3D.new()
	root.add_child(world)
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
	pm.size = Vector2(60, 60)
	floor.mesh = pm
	var fm := StandardMaterial3D.new()
	fm.albedo_texture = ImageTexture.create_from_image(img)
	fm.texture_filter = BaseMaterial3D.TEXTURE_FILTER_NEAREST
	fm.uv1_scale = Vector3(60, 60, 1)
	floor.material_override = fm
	world.add_child(floor)
	for c: Array in [[Vector3(-3.2, 0.5, 4.5), 1.0], [Vector3(-2.1, 0.35, 4.9), 0.7], [Vector3(3.6, 0.6, 5.2), 1.2]]:
		var box := MeshInstance3D.new()
		var bm := BoxMesh.new()
		bm.size = Vector3.ONE * float(c[1])
		box.mesh = bm
		var mat := StandardMaterial3D.new()
		mat.albedo_color = Color(0.45, 0.3, 0.22)
		box.material_override = mat
		box.position = c[0]
		world.add_child(box)


# --- The chain ------------------------------------------------------------------------

func _build_chain() -> void:
	var names: PackedStringArray = []
	for n: String in str(opts.move).split(",", false):
		if n.strip_edges() == "jabs":
			names.append_array(["jab", "jab", "jab"])
		else:
			names.append(n.strip_edges())
	for n: String in names:
		var item: Dictionary = {"kind": n, "move": null, "script": null}
		if n.begins_with("res://"):
			var s: Variant = (load(n) as GDScript).new()
			assert(s is MoveScript, "clip: %s must extend res://tools/clip_move.gd" % n)
			s.clip = self
			item.script = s
			item.kind = s.title()
		else:
			item.move = _move_data(n, chain.size())
			if item.move == null and n != "dash" and n != "clash":
				push_error("clip: unknown move '%s'" % n)
				quit(1)
				return
		chain.append(item)


func _move_data(n: String, index: int) -> MoveData:
	match n:
		"jab":
			var j: int = 0
			for c: Dictionary in chain:
				j = j + 1 if str(c.kind).begins_with("jab") else 0
			return combat.jabs[mini(j, combat.jabs.size() - 1)]
		"jab1", "jab2", "jab3":
			return combat.jabs[int(n.substr(3)) - 1]
		"heavy":
			return combat.heavy
		"hamon_strike":
			return load("res://data/combat/hamon_strike.tres") as MoveData
		"hamon_special":
			return load("res://data/combat/hamon_special.tres") as MoveData
		"dash_jab":
			return combat.dash_jab
		"knee", "dash_heavy":
			return combat.dash_heavy
		"barrage":
			return combat.barrage
		"dash_barrage":
			return combat.dash_barrage
		"barrage_finisher", "finisher":
			return combat.barrage_finisher
		"front_kick":
			return combat.front_kick
		"low_kick":
			return combat.low_kick
		"round_kick":
			return combat.round_kick
		"clash":
			return combat.barrage
	return null


## Start distance: the first move should just reach, after its lunge and any dash.
func _default_gap() -> float:
	var c: Dictionary = chain[0]
	if c.script != null:
		return c.script.start_gap()
	var k: String = c.kind
	if k == "clash":
		return 1.5
	if k == "dash":
		return 3.0
	var m: MoveData = c.move
	var g: float = m.reach + m.lunge * 0.8
	if _is_dash_attack(k):
		g += combat.dash_speed * float(combat.dash_attack_from) / 60.0
	return maxf(g, combat.personal_space + 0.15)


func _default_title() -> String:
	var parts: PackedStringArray = []
	for c: Dictionary in chain:
		parts.append(str(c.kind).replace("_", " ").to_upper())
	var react: String = {"hit": "", "block": "  vs block", "perfect": "  vs perfect block",
		"dash": "  vs dash", "none": ""}.get(str(opts.react), "")
	var option: String = ("  [%s]" % finisher_option["title"]) if not finisher_option.is_empty() else ""
	return "%s%s%s    %s (right) on %s (left)" % [" > ".join(parts), option, react, opts.a, opts.b]


func _is_finisher(k: String) -> bool:
	return k == "barrage_finisher" or k == "finisher"


func _is_dash_attack(k: String) -> bool:
	return k == "dash_jab" or k == "knee" or k == "dash_heavy" or k == "dash_barrage"


## Fight frames the move takes before the next one may start.
func _length_of(i: int) -> int:
	var c: Dictionary = chain[i]
	if c.script != null:
		return c.script.length()
	var k: String = c.kind
	if k == "dash":
		return combat.dash_frames
	if k == "clash":
		return combat.clash_frames + 30
	var m: MoveData = c.move
	var lead: int = combat.dash_attack_from if _is_dash_attack(k) else 0
	if k.contains("barrage") and not _is_finisher(k):
		# Let go: in the game the finisher starts on the next frame.
		if i + 1 < chain.size() and _is_finisher(str(chain[i + 1].kind)):
			return lead + m.startup + int(opts.hold)
		return lead + m.startup + int(opts.hold) + 12
	# A jab into another jab cancels at the combo cancel frame, as in the game.
	if k.begins_with("jab") and i + 1 < chain.size() and str(chain[i + 1].kind).begins_with("jab"):
		return combat.combo_cancel_frame
	return lead + m.total_frames()


func _start(i: int) -> void:
	current = i
	move_f = 0
	var c: Dictionary = chain[i]
	if c.script != null:
		c.script.start()
		return
	var k: String = c.kind
	var m: MoveData = c.move
	if k == "dash" or _is_dash_attack(k):
		_dash(a_pivot, 1.0)
		a_anim.dash(combat.dash_move_frames)
	if not _is_dash_attack(k):
		_animate_start(k, m)


## What Player._start_animation does for this move.
func _animate_start(k: String, m: MoveData) -> void:
	if k.begins_with("jab"):
		var side: String = "l" if combo % 2 == 0 else "r"
		a_anim.play_move(side, combo >= 2, m.startup, m.active, m.recovery, m.zone_for_hit(0))
		combo += 1
	elif k == "heavy":
		a_anim.play_move("r", true, m.startup, m.active, m.recovery, m.zone_for_hit(0))
	elif _is_finisher(k):
		a_anim.play_move_kind("r", &"finisher", m.startup, m.active, m.recovery)
	elif k == "hamon_strike" or k == "hamon_special":
		a_anim.play_move("r" if k == "hamon_special" else "l", true, m.startup, m.active, m.recovery)
	elif k == "dash_jab" or k == "knee" or k == "dash_heavy":
		a_anim.play_move_kind("r", &"knee" if k != "dash_jab" else &"dash_jab", m.startup, m.active, m.recovery)
	elif k == "front_kick" or k == "low_kick" or k == "round_kick":
		a_anim.play_move_kind("r", StringName(k), m.startup, m.active, m.recovery)
	elif k.contains("barrage") and not _is_finisher(k):
		a_anim.cancel_moves()
		a_anim.start_barrage()
	elif k == "clash":
		for an: RigAnimator in [a_anim, b_anim]:
			an.cancel_moves()
			an.start_barrage()
			an.set_clash(true)
	if not k.begins_with("jab"):
		combo = 0
	if m != null and m.lunge > 0.0:
		lunge_left = m.lunge_length()
		lunge_step = m.lunge / float(lunge_left)
	if m != null and k != "clash":
		pending_keys.append([frame + int(m.startup * 0.6), "wind-up"])


## One fight frame of the current move (not called during hitstop).
func _tick_move() -> void:
	var c: Dictionary = chain[current]
	if c.script != null:
		c.script.tick(move_f)
		return
	var k: String = c.kind
	var m: MoveData = c.move
	var f: int = move_f
	if _is_dash_attack(k):
		if f == combat.dash_attack_from:
			_animate_start(k, m)
		f -= combat.dash_attack_from
		if f < 0:
			return
	if k == "clash":
		if f == combat.clash_frames:
			for an: RigAnimator in [a_anim, b_anim]:
				an.set_clash(false)
				an.stop_barrage()
			_land(combat.clash_finisher, &"head", "CLASH WON: finisher")
		elif f > 0 and f % 15 == 0:
			_caption("barrage clash: mash", 20)
			if f == 45:
				_key("clash")
		return
	if k.contains("barrage") and not _is_finisher(k):
		if f == m.startup + int(opts.hold):
			a_anim.stop_barrage()
			_caption("barrage ends", 20)
		elif f >= m.startup and f < m.startup + int(opts.hold) and m.hits_on_frame(f):
			_land(m, m.zone_for_hit(m.hit_index(f)), "")
		return
	if k == "dash":
		return
	if f == m.startup:
		_land(m, m.zone_for_hit(0), "")


## The hit lands (or is blocked, deflected or dodged), as Player.show_hit shows it.
func _land(m: MoveData, zone: StringName, label: String) -> void:
	var react: String = str(opts.react)
	var heavy: bool = m.hitstop >= HitFx.tuning().heavy_hitstop
	var point: Vector3 = _contact_point()
	_print_contact_height(m, zone)
	var first: bool = hits == 0
	hits += 1
	if react == "dash":
		if first:
			_caption("DODGED", 30)
			_key("dodged")
		return
	if react == "perfect" and first:
		b_anim.perfect_block()
		a_anim.stagger(combat.parry_stagger_frames)
		_freeze(0.08)
		slow_ticks_left = combat.slow_ticks
		parried = true
		_fx(point, HitFx.Kind.BLOCK)
		_caption("PERFECT BLOCK: attacker staggered, slow time %d%%" % combat.slow_rate_percent, 60)
		_key("contact: perfect block")
		pending_keys.append([frame + 30, "stagger"])
		return
	var blocked: bool = (react == "block" or react == "perfect") and not m.guard_break and not guard_broken
	if blocked:
		b_anim.block_hit(heavy)
		b_vel = m.knockback * combat.block_knockback_scale
		_fx(point, HitFx.Kind.BLOCK)
		_caption(label if label != "" else "BLOCKED", 30)
	else:
		if react == "block" or react == "perfect":
			guard_broken = true
			b_anim.set_guard(false)
			label = "GUARD BREAK" if label == "" else label
		b_anim.hit_by(true, heavy, zone)
		b_vel = m.knockback
		if m.knockdown:
			b_down = combat.knockdown_frames
			b_down_move = m
			b_vy = m.knockback_up
			label = "KNOCKDOWN" if label == "" else label
			pending_keys.append([frame + int(m.hitstop * 60.0) + combat.knockdown_frames - combat.knockdown_rise_frames, "gets up"])
		_fx(point, HitFx.Kind.HEAVY if heavy else HitFx.Kind.LIGHT)
		_caption(label if label != "" else ("HIT %s  (hitstop %.2f s)" % [String(zone).to_upper(), m.hitstop]), 30)
	_freeze(m.hitstop)
	if m.hit_interval <= 0 or hits == 1 or hits % 4 == 0:
		_key(("contact" if m.hit_interval <= 0 else "hit %d" % hits) + ": " + String(zone))
	if m.hit_interval <= 0:
		pending_keys.append([frame + int(m.hitstop * 60.0) + 10, "reaction"])


func _freeze(seconds: float) -> void:
	a_anim.freeze(seconds)
	b_anim.freeze(seconds)
	hitstop_left = maxf(hitstop_left, seconds)


func _fx(point: Vector3, kind: HitFx.Kind) -> void:
	if str(opts.fx) != "0":
		HitFx.impact(world, point, kind, Vector3(1, 0, 0))


## Logs where the striking limb really is at contact next to the zone the move is tagged
## with, so a tag that doesn't match the picture shows up (heights above the victim's feet).
func _print_contact_height(m: MoveData, zone: StringName) -> void:
	var best_y: float = NAN
	var best_d: float = INF
	for part: String in ["hand_l", "hand_r", "shin_l", "shin_r", "foot_l", "foot_r"]:
		var n: Node3D = a_model.get_part(part)
		if n == null:
			continue
		var d: float = absf(n.global_position.x - b_pivot.global_position.x)
		if d < best_d:
			best_d = d
			best_y = n.global_position.y - b_pivot.global_position.y
	var head: Node3D = b_model.get_part("head")
	var torso: Node3D = b_model.get_part("torso")
	var knee: Node3D = b_model.get_part("shin_l")
	print("[contact] %s hit %d tagged %s: limb at %.2f m (victim neck %.2f, waist %.2f, knee %.2f)" % [
		m.resource_path.get_file().get_basename(), hits + 1, zone, best_y,
		head.global_position.y - b_pivot.global_position.y if head != null else NAN,
		torso.global_position.y - b_pivot.global_position.y if torso != null else NAN,
		knee.global_position.y - b_pivot.global_position.y if knee != null else NAN])


## Between the attacker's leading fist and the defender's chest, like Arena.contact_point.
func _contact_point() -> Vector3:
	var chest: Vector3 = b_pivot.position + Vector3(-0.3, 1.3, 0)
	return chest


func _dash(who: Node3D, dir: float) -> void:
	dash_who = who
	dash_dir = dir
	dash_left = combat.dash_move_frames


# --- Called by mockup moves -----------------------------------------------------------

## Shows `text` under the title for `frames` render frames.
func caption(text: String, frames: int = 40) -> void:
	_caption(text, frames)


## Shakes the camera like CameraRig.shake (strength ~0.1 light, 0.3 heavy).
func shake(strength: float) -> void:
	cam_shake = maxf(cam_shake, strength)


## Puts the current render frame in the storyboard with this label.
func key(label: String) -> void:
	_key(label)


## Hitstop on both fighters; the move clock stops while it lasts.
func hitstop(seconds: float) -> void:
	_freeze(seconds)


## A hit spark at `point` (world space).
func impact(point: Vector3, heavy: bool = false) -> void:
	_fx(point, HitFx.Kind.HEAVY if heavy else HitFx.Kind.LIGHT)


## A node that lays poses over what RigAnimator drew this frame (see clip_move.gd).
func pose_layer(attacker: bool) -> Node:
	var layer: Node = MoveScript.PoseLayer.new()
	layer.anim = a_anim if attacker else b_anim
	layer.pivot = a_pivot if attacker else b_pivot
	layer.process_priority = 50 if attacker else 60
	world.add_child(layer)
	return layer


func _caption(text: String, frames: int) -> void:
	caption_text = text
	caption_left = frames


func _key(label: String) -> void:
	keys.append({"frame": frame, "label": label})


# --- Frame loop -----------------------------------------------------------------------

func _process(delta: float) -> bool:
	if frame == 1:
		for an: RigAnimator in [a_anim, b_anim]:
			an.setup_from_model(an.get_parent() as CharacterModel)
			an.fight_stance = true
		if str(opts.react) == "block" or str(opts.react) == "perfect":
			b_anim.set_guard(str(opts.react) == "block")
	if frame == 0:
		_place_camera(1.0)
	if frame == 1:
		_key("stance")
	# Fight frames this render frame: none in hitstop, fewer in slow time.
	var ticks: int = 1
	var rate: float = 1.0
	if hitstop_left > 0.0:
		hitstop_left -= delta
		ticks = 0
	elif slow_ticks_left > 0:
		rate = float(combat.slow_rate_percent) / 100.0
		slow_acc += rate
		ticks = int(slow_acc)
		slow_acc -= ticks
		slow_ticks_left -= ticks
	for an: RigAnimator in [a_anim, b_anim]:
		an.time_scale = rate
	for i: int in ticks:
		_tick()
	_track_velocity(delta)
	cam_shake = maxf(0.0, cam_shake - delta * 2.0)
	# Knocked down: on its back like Player._animate draws it, up again over the rise frames.
	var lie: float = PI * 0.5 if b_down > combat.knockdown_rise_frames else 0.0
	if b_down > combat.knockdown_rise_frames and (b_y > 0.0 or b_vy > 0.0):
		lie = deg_to_rad(b_anim.tuning.knockdown_fly_lean)
	b_model.rotation.x = lerpf(b_model.rotation.x, lie, 1.0 - exp(-8.0 * delta))
	# A knockdown flies fast: the camera keeps up so the landing stays in frame.
	_place_camera(0.3 if b_down > 0 else 0.12)
	_labels()
	for p: Array in pending_keys.duplicate():
		if int(p[0]) == frame:
			_key(str(p[1]))
			pending_keys.erase(p)
	phases.append(_phase())
	frame += 1
	if end_frame >= 0 and frame >= end_frame:
		_key("end")
		_write_log()
		return true
	return false


## One fight frame: start moves, run the current one, move the fighters.
func _tick() -> void:
	if frame >= PRE and current < 0 and not chain.is_empty():
		_start(0)
	elif current >= 0 and end_frame < 0:
		move_f += 1
		var parry_stop: bool = parried and move_f >= combat.parry_stagger_frames + 10
		if move_f >= _length_of(current) or parry_stop:
			if current + 1 < chain.size() and not parried:
				_start(current + 1)
			else:
				end_frame = frame + POST
				a_anim.stop_barrage()
				current = chain.size()
	if current >= 0 and current < chain.size() and end_frame < 0 and not (parried and chain[current].script == null):
		_tick_move()
	if str(opts.react) == "perfect" and current >= 0 and current < chain.size() and hits == 0 and not parried:
		# A fresh guard press just before the hit, inside the perfect block window.
		var c: Dictionary = chain[current]
		if c.move != null:
			var lead: int = combat.dash_attack_from if _is_dash_attack(c.kind) else 0
			if move_f == lead + (c.move as MoveData).startup - 4:
				b_anim.set_guard(true)
	if str(opts.react) == "dash" and current >= 0 and current < chain.size() and dash_left == 0 and hits == 0:
		var cd: Dictionary = chain[current]
		if cd.move != null:
			var lead_d: int = combat.dash_attack_from if _is_dash_attack(cd.kind) else 0
			if move_f == lead_d + (cd.move as MoveData).startup - 5:
				_dash(b_pivot, -1.0)
				b_anim.dash(combat.dash_move_frames)
				_caption("defender dashes out", 30)
	_move_fighters(1.0 / 60.0)


func _move_fighters(dt: float) -> void:
	var gap: float = b_pivot.position.x - a_pivot.position.x
	if lunge_left > 0:
		lunge_left -= 1
		var room: float = maxf(gap - combat.personal_space, 0.0)
		a_pivot.position.x += minf(lunge_step, room)
	if dash_left > 0:
		dash_left -= 1
		var step: float = combat.dash_speed * dt
		if dash_who == a_pivot:
			step = minf(step, maxf(gap - combat.personal_space, 0.0))
			a_pivot.position.x += step
		else:
			b_pivot.position.x += step
	if b_down > 0:
		b_down -= 1
	# A knockdown flies first (as Player._simulate: gravity, little slowdown in the air),
	# then lands and stops quickly.
	var flying: bool = b_y > 0.0 or b_vy > 0.0
	if flying:
		b_y += b_vy * dt
		b_vy -= MOVEMENT.gravity * dt
		if b_y <= 0.0:
			b_y = 0.0
			b_vy = 0.0
	b_pivot.position.y = b_y
	if b_vel > 0.0:
		var friction: float = combat.knockback_friction
		if b_down > 0:
			friction = combat.knockdown_air_friction if flying else combat.knockdown_land_friction
		b_pivot.position.x += b_vel * dt
		b_vel = maxf(b_vel - friction * dt, 0.0)
	# Sliding (hit or blocked) the feet skid with the body instead of stepping.
	b_anim.set_stunned(b_vel > 0.5 and not guard_broken)
	b_anim.set_airborne(b_y > 0.0, b_vy)
	b_anim.plant_feet = b_down <= combat.knockdown_rise_frames


## The animator reads walk/skid from the body's speed.
func _track_velocity(delta: float) -> void:
	if delta <= 0.0:
		return
	a_anim.set_world_velocity((a_pivot.position - a_last) / delta)
	b_anim.set_world_velocity((b_pivot.position - b_last) / delta)
	a_last = a_pivot.position
	b_last = b_pivot.position
	if a_anim.rig.has("head") and b_anim.rig.has("head"):
		a_anim.look_at_point((b_anim.rig["head"] as Node3D).global_position)
		b_anim.look_at_point((a_anim.rig["head"] as Node3D).global_position)


## Side view from the attacker's lead side, framing both fighters, eased.
func _place_camera(ease_k: float) -> void:
	var mid: Vector3 = (a_pivot.position + b_pivot.position) * 0.5
	cam_mid = cam_mid.lerp(mid, ease_k)
	var span: float = absf(b_pivot.position.x - a_pivot.position.x)
	# 38 deg vertical fov: 2.7 m of height needs 3.9 m; width needs (span + 1.6) / 1.22.
	var dist: float = maxf(3.9, (span + 1.6) / 1.22)
	# view= degrees round toward the defender's side (0: square side view), so a 3/4 view
	# shows the attacker's front.
	var ang: float = deg_to_rad(float(opts.get("view", "0")))
	cam.position = cam_mid + Vector3(-0.3 + dist * sin(ang), 1.35, -dist * cos(ang))
	cam.look_at(cam_mid + Vector3(0, 1.0, 0), Vector3.UP)
	cam.h_offset = randf_range(-1.0, 1.0) * cam_shake * 0.25
	cam.v_offset = randf_range(-1.0, 1.0) * cam_shake * 0.25


func _labels() -> void:
	if caption_left > 0:
		caption_left -= 1
	var ph: String = _phase()
	caption_label.text = caption_text if caption_left > 0 else ph
	frame_label.text = "frame %d  (60 fps)%s" % [frame, "   SLOW TIME" if slow_ticks_left > 0 else ""]


## The current move's phase, for the caption and the storyboard timeline.
func _phase() -> String:
	if current < 0:
		return "stance"
	if current >= chain.size():
		return "recovered"
	var c: Dictionary = chain[current]
	if c.script != null:
		return c.script.phase(move_f)
	var m: MoveData = c.move
	var f: int = move_f
	var k: String = c.kind
	if _is_dash_attack(k) or k == "dash":
		if f < combat.dash_attack_from or k == "dash":
			return "dash"
		f -= combat.dash_attack_from
	if m == null or k == "clash":
		return "clash"
	if hitstop_left > 0.0:
		return "hitstop"
	if f < m.startup:
		return "startup %d/%d" % [f + 1, m.startup]
	var active: int = int(opts.hold) if k.contains("barrage") and not _is_finisher(k) else m.active
	if f < m.startup + active:
		return "active"
	return "recovery"


func _write_log() -> void:
	var dir: String = str(opts.out)
	DirAccess.make_dir_recursive_absolute(dir)
	var f := FileAccess.open(dir.path_join("clip.json"), FileAccess.WRITE)
	if f == null:
		push_error("clip: can't write %s" % dir)
		return
	f.store_string(JSON.stringify({"title": title_label.text, "frames": frame, "keys": keys,
		"phases": phases, "opts": opts}))
	f.close()
