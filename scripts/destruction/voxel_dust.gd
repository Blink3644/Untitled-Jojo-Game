class_name VoxelDust
extends GPUParticles3D
## A billowing dust cloud where something breaks or lands (cosmetic, every peer makes
## its own). Soft round puffs that burst outward, rise a little, spread and fade; one
## GPU particle system per cloud, freed when it has settled.

static var _shared_mesh: QuadMesh


## at: centre; size: rough radius of what broke (m); puffs: particle count.
static func spawn(parent: Node, at: Vector3, size: float, puffs: int, t: VoxelDestructionTuning) -> VoxelDust:
	var d := VoxelDust.new()
	parent.add_child(d)
	d.global_position = at
	d._setup(size, puffs, t)
	return d


func _setup(size: float, puffs: int, t: VoxelDestructionTuning) -> void:
	amount = maxi(puffs, 1)
	one_shot = true
	explosiveness = 0.85
	randomness = 0.6
	lifetime = t.dust_life
	fixed_fps = 30
	local_coords = false
	cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	visibility_aabb = AABB(Vector3.ONE * -(size + 4.0), Vector3.ONE * (size + 4.0) * 2.0)
	var pm := ParticleProcessMaterial.new()
	pm.emission_shape = ParticleProcessMaterial.EMISSION_SHAPE_SPHERE
	pm.emission_sphere_radius = maxf(size * 0.6, 0.15)
	pm.direction = Vector3.UP
	pm.spread = 80.0
	pm.initial_velocity_min = 0.4
	pm.initial_velocity_max = 1.6 + size * 0.6
	pm.gravity = Vector3(0, -0.25, 0)
	pm.damping_min = 0.8
	pm.damping_max = 1.6
	pm.angle_min = 0.0
	pm.angle_max = 360.0
	pm.angular_velocity_min = -25.0
	pm.angular_velocity_max = 25.0
	pm.scale_min = 0.5 + size * 0.15
	pm.scale_max = 1.0 + size * 0.3
	var sc := Curve.new()
	sc.add_point(Vector2(0.0, 0.35))
	sc.add_point(Vector2(0.3, 0.8))
	sc.add_point(Vector2(1.0, 1.6))
	var sct := CurveTexture.new()
	sct.curve = sc
	pm.scale_curve = sct
	var ramp := Gradient.new()
	var c: Color = t.dust_color
	ramp.set_color(0, Color(c.r, c.g, c.b, 0.0))
	ramp.set_color(1, Color(c.r, c.g, c.b, 0.0))
	ramp.add_point(0.08, c)
	ramp.add_point(0.45, Color(c.r, c.g, c.b, c.a * 0.6))
	var rt := GradientTexture1D.new()
	rt.gradient = ramp
	pm.color_ramp = rt
	process_material = pm
	if _shared_mesh == null:
		_shared_mesh = QuadMesh.new()
		_shared_mesh.size = Vector2(0.9, 0.9)
		var mat := StandardMaterial3D.new()
		mat.billboard_mode = BaseMaterial3D.BILLBOARD_PARTICLES
		mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		mat.vertex_color_use_as_albedo = true
		mat.shading_mode = BaseMaterial3D.SHADING_MODE_PER_VERTEX
		mat.proximity_fade_enabled = true
		mat.proximity_fade_distance = 0.4
		mat.roughness = 1.0
		# A touch of self light so dust still reads in the dark hall.
		mat.emission_enabled = true
		mat.emission = Color(c.r, c.g, c.b) * 0.12
		var g := Gradient.new()
		g.set_color(0, Color(1, 1, 1, 1))
		g.set_color(1, Color(1, 1, 1, 0))
		g.add_point(0.5, Color(1, 1, 1, 0.55))
		var tex := GradientTexture2D.new()
		tex.gradient = g
		tex.fill = GradientTexture2D.FILL_RADIAL
		tex.fill_from = Vector2(0.5, 0.5)
		tex.fill_to = Vector2(1.0, 0.5)
		tex.width = 64
		tex.height = 64
		mat.albedo_texture = tex
		_shared_mesh.material = mat
	draw_pass_1 = _shared_mesh
	emitting = true
	finished.connect(queue_free)
