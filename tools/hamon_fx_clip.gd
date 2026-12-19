extends SceneTree
## Records the Hamon VFX mockup clip. Needs the josuke and dio models from a character pack.
## godot --resolution 1280x720 --fixed-fps 30 --write-movie out/clip.avi \
##   --script res://tools/hamon_fx_clip.gd [-- --style=smooth|voxel|mix]
## (Cloud: xvfb-run with --rendering-method gl_compatibility.)
var frame: int = 0
var hero_pivot: Node3D
var hero: CharacterModel
var target: CharacterModel
var ha: RigAnimator
var ta: RigAnimator
var fx: HamonFx
var cam: Camera3D
var charge: float = 0.0
var impact_frame: ImpactFrame

func _initialize() -> void:
	if not CharacterModel.require_rigged(self, ["josuke", "dio"]):
		return
	var w := Node3D.new()
	root.add_child(w)
	var env := WorldEnvironment.new()
	var e := Environment.new()
	var sky := Sky.new()
	var sm := ProceduralSkyMaterial.new()
	sm.sky_top_color = Color(0.32, 0.18, 0.45)
	sm.sky_horizon_color = Color(0.95, 0.5, 0.3)
	sm.ground_horizon_color = Color(0.35, 0.22, 0.3)
	sm.ground_bottom_color = Color(0.1, 0.08, 0.12)
	sky.sky_material = sm
	e.background_mode = Environment.BG_SKY
	e.sky = sky
	e.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	e.ambient_light_color = Color(0.55, 0.5, 0.62)
	e.ambient_light_energy = 0.8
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
	sun.rotation_degrees = Vector3(-40, 35, 0)
	sun.light_color = Color(1.0, 0.9, 0.8)
	sun.shadow_enabled = true
	w.add_child(sun)
	var rim := DirectionalLight3D.new()
	rim.rotation_degrees = Vector3(-20, 200, 0)
	rim.light_color = Color(1.0, 0.45, 0.35)
	rim.light_energy = 0.8
	w.add_child(rim)
	var floor := MeshInstance3D.new()
	var pm := PlaneMesh.new()
	pm.size = Vector2(30, 30)
	floor.mesh = pm
	var fm := StandardMaterial3D.new()
	fm.albedo_color = Color(0.16, 0.13, 0.16)
	floor.material_override = fm
	w.add_child(floor)

	hero_pivot = Node3D.new()
	hero_pivot.rotation_degrees.y = 180  # faces +Z... toward the target
	w.add_child(hero_pivot)
	hero = CharacterModel.new()
	hero.model_id = "josuke"
	hero_pivot.add_child(hero)
	ha = RigAnimator.new()
	hero.add_child(ha)
	fx = HamonFx.new()
	# --style=smooth|voxel|mix (after --) picks the look; default is the tuning's.
	for style: String in ["smooth", "voxel", "mix"]:
		if OS.get_cmdline_user_args().has("--style=" + style):
			fx.tuning = fx.tuning.duplicate()
			fx.tuning.style = ["smooth", "voxel", "mix"].find(style)
	hero_pivot.add_child(fx)

	var tp := Node3D.new()
	tp.position = Vector3(0, 0, 1.75)
	tp.rotation_degrees.y = 0
	w.add_child(tp)
	target = CharacterModel.new()
	target.model_id = "dio"
	tp.add_child(target)
	ta = RigAnimator.new()
	target.add_child(ta)

	impact_frame = ImpactFrame.new()
	root.add_child(impact_frame)
	cam = Camera3D.new()
	cam.fov = 42
	w.add_child(cam)
	cam.current = true


func _cam_at(t: float) -> void:
	# Close on the hero while charging, then pull back to the side to frame the hit.
	var k: float = smoothstep(0.55, 0.75, t)
	var ang: float = lerpf(deg_to_rad(55), deg_to_rad(90), k)
	var dist: float = lerpf(2.3, 3.6, k)
	var center := Vector3(0, lerpf(1.25, 1.15, k), lerpf(0.0, 1.2, k))
	cam.position = center + Vector3(sin(ang), 0.12, cos(ang)) * dist
	cam.look_at(center, Vector3.UP)


func _process(delta: float) -> bool:
	frame += 1
	if frame == 3:
		ha.setup_from_model(hero)
		ha.set_guard(true)
		fx.setup(ha.rig)
		ta.setup_from_model(target)
		ta.set_guard(true)
	var breathing: bool = frame >= 12 and frame < 96
	if breathing:
		charge = minf(1.0, charge + delta / 2.6)
	if frame == 126:
		ha.set_guard(false)
		ha.play_move("r", true, 16, 4, 30)
		fx.play_strike("r", 0.34)
	if frame >= 126 and frame < 134:
		hero_pivot.position.z += 0.9 / 8.0
	if frame == 134:
		var hit: Vector3 = target.global_position + Vector3(0, 1.3, 0)
		fx.impact(hit, true)
		impact_frame.flash(0.1)
		ta.hit(true)
		ta.freeze(0.16)
		ha.freeze(0.16)
		charge = maxf(0.0, charge - 0.7)
	fx.set_state(breathing, charge, charge >= 0.35, charge >= 0.7)
	_cam_at(clampf(frame / 150.0, 0.0, 1.0))
	return frame >= 180
