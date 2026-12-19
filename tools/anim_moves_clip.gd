extends SceneTree
## Review clip for the combat-reaction poses: perfect block (deflect) into a parried
## stagger with slow-time, dash jab, flying knee and a barrage clash. Needs the josuke
## and dio models (user://characters/ or a character pack).
##   xvfb-run godot --rendering-method gl_compatibility --resolution 1280x720 --fixed-fps 30 \
##     --write-movie out/f.png --script res://tools/anim_moves_clip.gd

const END: int = 260
var frame: int = 0
var hero_pivot: Node3D
var foe_pivot: Node3D
var hero: CharacterModel
var foe: CharacterModel
var ha: RigAnimator
var fa: RigAnimator
var cam: Camera3D
var label: Label
var slow_left: float = 0.0
var lunges: Array = []  # [pivot, frames_left, metres_per_frame]
var beats: Array = [
	[0, 20, "locked on"],
	[20, 75, "perfect block -> parried stagger (slow-time)"],
	[75, 125, "dash jab"],
	[125, 180, "flying knee"],
	[180, END, "barrage clash"],
]


func _initialize() -> void:
	if not CharacterModel.require_rigged(self, ["josuke", "dio"]):
		return
	var w := Node3D.new()
	root.add_child(w)
	var env := WorldEnvironment.new()
	var e := Environment.new()
	e.background_mode = Environment.BG_COLOR
	e.background_color = Color(0.45, 0.4, 0.5)
	e.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	e.ambient_light_color = Color(0.6, 0.6, 0.65)
	env.environment = e
	w.add_child(env)
	var sun := DirectionalLight3D.new()
	sun.rotation_degrees = Vector3(-50, 210, 0)
	sun.shadow_enabled = true
	w.add_child(sun)
	var floor := MeshInstance3D.new()
	var pm := PlaneMesh.new()
	pm.size = Vector2(30, 30)
	floor.mesh = pm
	var fm := StandardMaterial3D.new()
	fm.albedo_color = Color(0.55, 0.5, 0.55)
	floor.material_override = fm
	w.add_child(floor)
	hero_pivot = Node3D.new()
	hero_pivot.position = Vector3(-0.75, 0, 0)
	hero_pivot.rotation.y = -PI * 0.5
	w.add_child(hero_pivot)
	hero = CharacterModel.new()
	hero.model_id = "josuke"
	hero_pivot.add_child(hero)
	ha = RigAnimator.new()
	hero.add_child(ha)
	foe_pivot = Node3D.new()
	foe_pivot.position = Vector3(0.75, 0, 0)
	foe_pivot.rotation.y = PI * 0.5
	w.add_child(foe_pivot)
	foe = CharacterModel.new()
	foe.model_id = "dio"
	foe_pivot.add_child(foe)
	fa = RigAnimator.new()
	foe.add_child(fa)
	cam = Camera3D.new()
	cam.fov = 40
	w.add_child(cam)
	cam.current = true
	var layer := CanvasLayer.new()
	root.add_child(layer)
	label = Label.new()
	label.position = Vector2(24, 18)
	label.add_theme_font_size_override("font_size", 28)
	label.add_theme_color_override("font_outline_color", Color(0, 0, 0))
	label.add_theme_constant_override("outline_size", 6)
	layer.add_child(label)


func _lunge(p: Node3D, metres: float, frames: int) -> void:
	lunges.append([p, frames, metres / frames])


func _process(delta: float) -> bool:
	if frame == 2:
		ha.setup_from_model(hero)
		fa.setup_from_model(foe)
		for a: RigAnimator in [ha, fa]:
			a.fight_stance = true
	for b: Array in beats:
		if frame >= int(b[0]) and frame < int(b[1]):
			label.text = b[2]
	# Perfect block: foe throws a heavy, the hero deflects it on contact.
	if frame == 22:
		ha.set_guard(true)
		fa.play_move_kind("r", &"heavy", 18, 4, 28)
		_lunge(foe_pivot, 0.45, 9)
	if frame == 32:
		ha.perfect_block()
		fa.stagger(40)
		ha.freeze(0.08)
		fa.freeze(0.08)
		slow_left = 0.35
	if frame == 55:
		ha.set_guard(false)
	# Dash jab: the hero closes a gap with a long straight.
	if frame == 70:
		_lunge(foe_pivot, -0.85, 8)
	if frame == 80:
		ha.dash(10)
		_lunge(hero_pivot, 0.75, 5)
	if frame == 85:
		ha.play_move_kind("l", &"dash_jab", 9, 3, 20)
		_lunge(hero_pivot, 0.12, 5)
	if frame == 90:
		ha.freeze(0.09)
		fa.freeze(0.09)
		fa.hit_by(true, true)
		_lunge(foe_pivot, -0.3, 6)
	# Flying knee.
	if frame == 132:
		ha.play_move_kind("r", &"knee", 14, 4, 26)
		_lunge(hero_pivot, 0.6, 7)
	if frame == 139:
		ha.freeze(0.12)
		fa.freeze(0.12)
		fa.hit_by(true, true, &"body")
		_lunge(foe_pivot, -0.35, 6)
	# Barrage clash.
	if frame == 172:
		# Step back into barrage range (lunges move along each fighter's facing).
		_lunge(hero_pivot, -0.75 - hero_pivot.position.x, 8)
		_lunge(foe_pivot, foe_pivot.position.x - 0.75, 8)
	if frame == 185:
		for a: RigAnimator in [ha, fa]:
			a.cancel_moves()
			a.start_barrage()
			a.set_clash(true)
	if frame == END - 12:
		for a: RigAnimator in [ha, fa]:
			a.set_clash(false)
			a.stop_barrage()
	for l: Array in lunges:
		if int(l[1]) > 0:
			var p: Node3D = l[0]
			p.position += -p.global_basis.z * float(l[2])
			l[1] = int(l[1]) - 1
	# Slow-time on both fighters after the perfect block.
	var scale: float = 1.0
	if slow_left > 0.0:
		slow_left -= delta
		scale = 0.4
	for a: RigAnimator in [ha, fa]:
		a.time_scale = scale
	if ha.rig.has("head") and fa.rig.has("head"):
		ha.look_at_point((fa.rig["head"] as Node3D).global_position)
		fa.look_at_point((ha.rig["head"] as Node3D).global_position)
	var mid: Vector3 = (hero_pivot.position + foe_pivot.position) * 0.5
	# From the fighters' lead (left) side for the hero, so the parry arm and the
	# attacker's punching arm face the camera.
	cam.position = mid + Vector3(-0.6, 1.5, -4.2)
	cam.look_at(mid + Vector3(0, 1.0, 0), Vector3.UP)
	frame += 1
	return frame >= END
