extends SceneTree
## Motion study: plays one move on one fighter against a flat background, writes every
## frame (--write-movie) plus a JSON log of where the fists, head, hips and feet are on
## screen and every part's target and actual rotation. tools/motion_study.py turns that
## into one image: onion skin, a dot per frame along each path (spacing and arcs), and
## joint curves over time (a graph editor), so motion can be judged without a video.
##   MOVE=heavy xvfb-run -a godot --rendering-method gl_compatibility --resolution 960x720 \
##     --fixed-fps 60 --write-movie out/f.png --script res://tools/motion_study.gd
##   python3 tools/motion_study.py out
## MOVE: jab, heavy, barrage_finisher, barrage_hit (taking a barrage), dash_jab, knee, front_kick, low_kick, deflect, stagger, hit, heavy_hit, body_hit, legs_hit, barrage, clash.
## AIM=head|gut aims a jab or heavy there (RigAnimator.play_move). MODEL picks the character (default josuke). SIDE=r|l picks the striking side.

const PRE: int = 20
const POST: int = 40
const BG := Color(0.93, 0.93, 0.95)
const POINTS: PackedStringArray = ["hand_l", "hand_r", "head", "hips", "foot_l", "foot_r"]

var frame: int = 0
var end_frame: int = 100000
var pivot: Node3D
var model: CharacterModel
var anim: RigAnimator
var cam: Camera3D
var move: String = "heavy"
var side: String = "r"
var log_frames: Array = []
var out_dir: String = ""
var phases: Dictionary = {}


func _initialize() -> void:
	if not CharacterModel.require_rigged(self, [OS.get_environment("MODEL") if OS.get_environment("MODEL") != "" else "josuke"]):
		return
	move = OS.get_environment("MOVE") if OS.get_environment("MOVE") != "" else "heavy"
	side = OS.get_environment("SIDE") if OS.get_environment("SIDE") != "" else "r"
	var w := Node3D.new()
	root.add_child(w)
	var env := WorldEnvironment.new()
	var e := Environment.new()
	e.background_mode = Environment.BG_COLOR
	e.background_color = BG
	e.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	e.ambient_light_color = Color(0.7, 0.7, 0.72)
	env.environment = e
	w.add_child(env)
	var sun := DirectionalLight3D.new()
	sun.rotation_degrees = Vector3(-40, -60, 0)
	w.add_child(sun)
	pivot = Node3D.new()
	# Faces screen-right, seen from its left side (the lead arm toward the camera).
	pivot.rotation.y = -PI * 0.5
	w.add_child(pivot)
	model = CharacterModel.new()
	model.model_id = OS.get_environment("MODEL") if OS.get_environment("MODEL") != "" else "josuke"
	pivot.add_child(model)
	anim = RigAnimator.new()
	model.add_child(anim)
	cam = Camera3D.new()
	cam.projection = Camera3D.PROJECTION_ORTHOGONAL
	cam.size = 3.0
	cam.position = Vector3(0.4, 1.1, -6.0)
	w.add_child(cam)
	cam.current = true


func _start_move() -> void:
	var t: RigAnimationTuning = anim.tuning
	match move:
		"jab":
			anim.play_move(side, false, t.jab_startup, t.jab_active, t.jab_recovery, StringName(OS.get_environment("AIM")) if OS.get_environment("AIM") != "" else &"chest")
			phases = {"startup": t.jab_startup, "active": t.jab_active, "recovery": t.jab_recovery}
		"heavy":
			anim.play_move(side, true, t.heavy_startup, t.heavy_active, t.heavy_recovery, StringName(OS.get_environment("AIM")) if OS.get_environment("AIM") != "" else &"chest")
			phases = {"startup": t.heavy_startup, "active": t.heavy_active, "recovery": t.heavy_recovery}
		"dash_jab":
			anim.dash(10)
			anim.play_move_kind(side, &"dash_jab", 9, 3, 20)
			phases = {"startup": 9, "active": 3, "recovery": 20}
		"knee":
			anim.play_move_kind(side, &"knee", 14, 4, 26)
			phases = {"startup": 14, "active": 4, "recovery": 26}
		"front_kick", "low_kick":
			# The game's frame data for the kick (data/combat/).
			var km: MoveData = load("res://data/combat/%s.tres" % move) as MoveData
			if OS.get_environment("KICK") != "":
				preload("res://tools/clip_moves/kick_options.gd").apply(anim, OS.get_environment("KICK"))
			anim.play_move_kind(side, StringName(move), km.startup, km.active, km.recovery)
			phases = {"startup": km.startup, "active": km.active, "recovery": km.recovery}
		"deflect":
			anim.perfect_block()
			anim.freeze(0.08)
			phases = {"startup": 0, "active": 5, "recovery": t.deflect_frames}
		"stagger":
			anim.stagger(40)
			anim.freeze(0.08)
			phases = {"startup": 0, "active": t.stagger_hold_frames, "recovery": 40}
		"hit", "heavy_hit", "body_hit", "legs_hit":
			var zone: StringName = &"gut" if move == "body_hit" else (&"legs" if move == "legs_hit" else &"head")
			anim.hit_by(true, move != "hit" and move != "legs_hit", zone)
			anim.freeze(0.08 if move == "hit" else 0.12)
			var n: int = t.hit_frames if move == "hit" else t.hit_heavy_frames
			phases = {"startup": 0, "active": t.hit_hold_frames, "recovery": n}
		"barrage_finisher":
			# The game's frame data for the barrage's last punch (data/combat/).
			var bf: MoveData = (load("res://data/combat/combat_tuning.tres") as CombatTuning).barrage_finisher
			# FINISHER picks a punch option (tools/clip_moves/finisher_options.gd).
			if OS.get_environment("FINISHER") != "":
				preload("res://tools/clip_moves/finisher_options.gd").apply(anim, OS.get_environment("FINISHER"))
			anim.play_move_kind(side, &"finisher", bf.startup, bf.active, bf.recovery)
			phases = {"startup": bf.startup, "active": bf.active, "recovery": bf.recovery}
		"barrage_hit":
			# Taking a barrage: a hit every barrage hit_interval, alternating head and chest.
			phases = {"startup": 0, "active": 40, "recovery": tuning_hit_frames()}
		"barrage", "clash":
			anim.start_barrage()
			if move == "clash":
				anim.set_clash(true)
			phases = {"startup": 0, "active": 40, "recovery": 0}
	var total: int = 0
	for v: int in phases.values():
		total += v
	end_frame = PRE + total + POST


func tuning_hit_frames() -> int:
	return anim.tuning.hit_frames


func _process(_delta: float) -> bool:
	if frame == 1:
		cam.look_at(Vector3(0.4, 1.1, 0), Vector3.UP)
		anim.setup_from_model(model)
		anim.fight_stance = true
		if move != "hit" and move != "heavy_hit" and move != "stagger":
			anim.set_guard(move == "deflect")
	if frame == PRE:
		_start_move()
	if move == "barrage_hit" and frame >= PRE and frame < PRE + 40:
		var bm: MoveData = (load("res://data/combat/combat_tuning.tres") as CombatTuning).barrage
		if (frame - PRE) % bm.hit_interval == 0:
			anim.hit_by(true, false, bm.zone_for_hit((frame - PRE) / bm.hit_interval))
			anim.freeze(bm.hitstop)
	if (move == "barrage" or move == "clash") and frame == PRE + 40:
		anim.stop_barrage()
		anim.set_clash(false)
	if frame >= PRE - 4 and anim.rig.has("torso"):
		_log()
	frame += 1
	if frame >= end_frame:
		_write_log()
		return true
	return false


func _log() -> void:
	var pts: Dictionary = {}
	for key: String in POINTS:
		if anim.rig.has(key):
			var n: Node3D = anim.rig[key]
			# The far end of a hand or foot is a better read than its joint.
			var p: Vector3 = n.global_position
			if key.begins_with("hand_") or key.begins_with("foot_"):
				p = n.global_transform * Vector3(0, -0.08, 0) if key.begins_with("hand_") else n.global_transform * Vector3(0, -0.06, -0.08)
			elif key == "head":
				p = n.global_transform * Vector3(0, 0.12, 0)
			var s: Vector2 = cam.unproject_position(p)
			pts[key] = [s.x, s.y]
	var rots: Dictionary = {}
	for key: String in anim.rig:
		var cur: Vector3 = (anim.rig[key] as Node3D).rotation_degrees
		var tgt: Vector3 = anim.target_rotation(key)
		rots[key] = [cur.x, cur.y, cur.z, tgt.x, tgt.y, tgt.z]
	log_frames.append({"frame": frame, "movie_frame": frame, "pts": pts, "rot": rots})


func _write_log() -> void:
	var path: String = OS.get_environment("LOG") if OS.get_environment("LOG") != "" else "user://motion_study.json"
	var f := FileAccess.open(path, FileAccess.WRITE)
	if f == null:
		push_error("motion_study: can't write %s" % path)
		return
	f.store_string(JSON.stringify({
		"move": move, "side": side, "pre": PRE, "phases": phases,
		"bg": [BG.r8, BG.g8, BG.b8], "frames": log_frames,
	}))
	f.close()
