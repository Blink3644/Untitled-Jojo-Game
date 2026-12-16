class_name FxKit
extends RefCounted
## Small building blocks shared by the combat effects (deflect, slow time, clash):
## glowing additive materials, ink-outlined flat shapes, rings, sparks, lights and a
## screen-warp shockwave. All of it is the Inked Voxel look: flat hot colour with a dark
## ink rim, cube debris, and HDR so bright parts bloom through the environment glow.

const INK: Color = Color(0.102, 0.071, 0.125)

const SHOCKWAVE_SHADER: String = """
shader_type spatial;
render_mode unshaded, cull_disabled, depth_draw_never, shadows_disabled, fog_disabled;
uniform sampler2D screen_tex : hint_screen_texture, filter_linear_mipmap;
uniform float progress = 0.0;
uniform float strength = 0.04;
uniform float radius = 1.0;
uniform vec3 tint = vec3(1.0, 0.9, 0.6);
uniform bool flat_on_ground = false;
void vertex() {
	if (!flat_on_ground) {
		MODELVIEW_MATRIX = VIEW_MATRIX * mat4(INV_VIEW_MATRIX[0], INV_VIEW_MATRIX[1], INV_VIEW_MATRIX[2], MODEL_MATRIX[3]);
	}
	VERTEX *= radius;
}
void fragment() {
	vec2 d = UV - 0.5;
	float r = length(d) * 2.0;
	if (r > 1.0) {
		discard;
	}
	float band = smoothstep(progress - 0.2, progress, r) * (1.0 - smoothstep(progress, progress + 0.05, r));
	if (band < 0.01) {
		discard;
	}
	vec2 dir = d / max(length(d), 0.0001);
	vec2 off = dir * band * strength * (1.0 - progress);
	ALBEDO = texture(screen_tex, SCREEN_UV - off).rgb + tint * band * 0.25 * (1.0 - progress);
	// Only the crest shows: the screen copy holds the solid world alone, so a wide
	// opaque band would paint over overlays (slow time) and other effects.
	ALPHA = clamp(band * 1.4, 0.0, 1.0) * smoothstep(0.0, 0.15, progress);
}
"""

static var _soft: GradientTexture2D = null
static var _ring: GradientTexture2D = null
static var _shock: Shader = null


static func hdr(c: Color, energy: float) -> Color:
	return Color(c.r * energy, c.g * energy, c.b * energy, c.a)


## Unshaded, additive, never fogged: bright enough (energy > 1) to bloom.
static func glow_material(color: Color, energy: float, tex: Texture2D = null, vertex_color: bool = false) -> StandardMaterial3D:
	var mat := StandardMaterial3D.new()
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	mat.blend_mode = BaseMaterial3D.BLEND_MODE_ADD
	mat.depth_draw_mode = BaseMaterial3D.DEPTH_DRAW_DISABLED
	mat.cull_mode = BaseMaterial3D.CULL_DISABLED
	mat.disable_fog = true
	mat.albedo_color = hdr(color, energy)
	mat.vertex_color_use_as_albedo = vertex_color
	if tex != null:
		mat.albedo_texture = tex
	return mat


## Flat opaque-looking colour (alpha blended, not additive): for ink rims and the
## solid hot fills of comic shapes.
static func flat_material(color: Color, energy: float = 1.0, no_depth: bool = false) -> StandardMaterial3D:
	var mat := StandardMaterial3D.new()
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	mat.cull_mode = BaseMaterial3D.CULL_DISABLED
	mat.disable_fog = true
	mat.no_depth_test = no_depth
	mat.albedo_color = hdr(color, energy)
	return mat


static func soft_tex() -> GradientTexture2D:
	if _soft == null:
		_soft = radial([0.0, 0.25, 0.6, 1.0], [Color(1, 1, 1, 1), Color(1, 1, 1, 0.75), Color(1, 1, 1, 0.18), Color(1, 1, 1, 0)], 64)
	return _soft


## A thin bright ring with a soft inner wake.
static func ring_tex() -> GradientTexture2D:
	if _ring == null:
		_ring = radial([0.0, 0.72, 0.9, 0.95, 0.975, 1.0], [Color(1, 1, 1, 0), Color(1, 1, 1, 0), Color(1, 1, 1, 0.15), Color(1, 1, 1, 1), Color(1, 1, 1, 0.3), Color(1, 1, 1, 0)], 256)
	return _ring


static func radial(offsets: Array[float], colors: Array[Color], size: int) -> GradientTexture2D:
	var tex := GradientTexture2D.new()
	var g := Gradient.new()
	g.offsets = PackedFloat32Array(offsets)
	g.colors = PackedColorArray(colors)
	tex.gradient = g
	tex.fill = GradientTexture2D.FILL_RADIAL
	tex.fill_from = Vector2(0.5, 0.5)
	tex.fill_to = Vector2(1.0, 0.5)
	tex.width = size
	tex.height = size
	return tex


static func ramp(colors: Array[Color], offsets: Array[float]) -> Gradient:
	var g := Gradient.new()
	g.offsets = PackedFloat32Array(offsets)
	g.colors = PackedColorArray(colors)
	return g


## A camera-facing soft glow.
static func billboard(size: float, color: Color, energy: float) -> MeshInstance3D:
	var m := MeshInstance3D.new()
	var q := QuadMesh.new()
	q.size = Vector2(size, size)
	m.mesh = q
	var mat := glow_material(color, energy, soft_tex())
	mat.billboard_mode = BaseMaterial3D.BILLBOARD_ENABLED
	m.material_override = mat
	m.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	m.top_level = true
	return m


## A jagged star in the XY plane: `points` spikes, alternating long and short, with a
## seeded wobble so it looks hand-inked rather than geometric.
static func star_mesh(points: int, outer: float, inner: float, seed_value: int, mat: Material) -> ArrayMesh:
	var rng := RandomNumberGenerator.new()
	rng.seed = seed_value
	var verts := PackedVector3Array()
	var n: int = points * 2
	var ring_pts: Array[Vector3] = []
	for i: int in n:
		var a: float = TAU * float(i) / n + rng.randf_range(-0.08, 0.08)
		var r: float = (outer * rng.randf_range(0.7, 1.15) if i % 4 == 0 else outer * rng.randf_range(0.5, 0.8)) if i % 2 == 0 else inner * rng.randf_range(0.85, 1.1)
		ring_pts.append(Vector3(cos(a) * r, sin(a) * r, 0.0))
	for i: int in n:
		verts.append(Vector3.ZERO)
		verts.append(ring_pts[i])
		verts.append(ring_pts[(i + 1) % n])
	var arr: Array = []
	arr.resize(Mesh.ARRAY_MAX)
	arr[Mesh.ARRAY_VERTEX] = verts
	var m := ArrayMesh.new()
	m.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arr)
	m.surface_set_material(0, mat)
	return m


## An arc ribbon in the XY plane from angle a0 to a1 (radians), thick in the middle and
## tapered at both ends, like a brush stroke.
static func arc_mesh(radius: float, width: float, a0: float, a1: float, mat: Material, segments: int = 24) -> ArrayMesh:
	var verts := PackedVector3Array()
	var cols := PackedColorArray()
	for i: int in segments:
		for k: int in 2:
			var t0: float = float(i + k) / segments
			var a: float = lerpf(a0, a1, t0)
			var w: float = width * sin(t0 * PI)
			var dir := Vector3(cos(a), sin(a), 0.0)
			verts.append(dir * (radius - w * 0.5))
			verts.append(dir * (radius + w * 0.5))
			cols.append(Color(1, 1, 1, sin(t0 * PI)))
			cols.append(Color(1, 1, 1, sin(t0 * PI)))
	var tris := PackedVector3Array()
	var tcols := PackedColorArray()
	for i: int in segments:
		var b: int = i * 4
		for idx: int in [b, b + 1, b + 3, b, b + 3, b + 2]:
			tris.append(verts[idx])
			tcols.append(cols[idx])
	var arr: Array = []
	arr.resize(Mesh.ARRAY_MAX)
	arr[Mesh.ARRAY_VERTEX] = tris
	arr[Mesh.ARRAY_COLOR] = tcols
	var m := ArrayMesh.new()
	m.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arr)
	m.surface_set_material(0, mat)
	return m


## A ring that grows from `from` to `to` metres and fades over `life`. `basis` sets its
## plane (identity = flat on the ground).
static func spawn_ring(parent: Node, at: Vector3, basis: Basis, from: float, to: float, life: float, color: Color, energy: float) -> void:
	var m := MeshInstance3D.new()
	var q := QuadMesh.new()
	q.size = Vector2(2, 2)
	q.orientation = PlaneMesh.FACE_Y
	m.mesh = q
	var mat := glow_material(color, energy, ring_tex())
	m.material_override = mat
	m.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	m.top_level = true
	parent.add_child(m)
	m.global_transform = Transform3D(basis.scaled(Vector3.ONE * from), at)
	var tw := m.create_tween()
	tw.set_parallel()
	tw.tween_property(m, "scale", Vector3.ONE * to, life).set_ease(Tween.EASE_OUT).set_trans(Tween.TRANS_CUBIC)
	tw.tween_property(mat, "albedo_color:a", 0.0, life).set_ease(Tween.EASE_IN)
	tw.chain().tween_callback(m.queue_free)


## A basis whose Y axis points at the camera (for rings that face the viewer).
static func facing_camera(node: Node, at: Vector3) -> Basis:
	var cam: Camera3D = node.get_viewport().get_camera_3d()
	var to: Vector3 = (cam.global_position - at).normalized() if cam != null else Vector3.BACK
	var side: Vector3 = to.cross(Vector3.UP)
	if side.length_squared() < 0.001:
		side = Vector3.RIGHT
	side = side.normalized()
	return Basis(side, to, side.cross(to).normalized() * -1.0).orthonormalized()


static func spawn_flash(parent: Node, at: Vector3, size: float, color: Color, energy: float, life: float) -> void:
	var q := billboard(size, color, energy)
	parent.add_child(q)
	q.global_position = at
	var mat: StandardMaterial3D = q.material_override
	var tw := q.create_tween()
	tw.tween_property(q, "scale", Vector3.ONE * 1.5, life).from(Vector3.ONE * 0.5).set_ease(Tween.EASE_OUT)
	tw.parallel().tween_property(mat, "albedo_color:a", 0.0, life)
	tw.tween_callback(q.queue_free)


static func spawn_light(parent: Node, at: Vector3, color: Color, energy: float, range_m: float, life: float) -> void:
	var l := OmniLight3D.new()
	l.light_color = color
	l.omni_range = range_m
	l.omni_attenuation = 1.6
	l.light_energy = energy
	l.top_level = true
	parent.add_child(l)
	l.global_position = at
	var tw := l.create_tween()
	tw.tween_property(l, "light_energy", 0.0, life).set_ease(Tween.EASE_OUT).set_trans(Tween.TRANS_QUAD)
	tw.tween_callback(l.queue_free)


## A ring of warped screen that races out from `at`. Camera facing, or flat on the
## ground with `flat`.
static func spawn_shockwave(parent: Node, at: Vector3, radius: float, life: float, strength: float, tint: Color, flat: bool = false) -> void:
	if _shock == null:
		_shock = Shader.new()
		_shock.code = SHOCKWAVE_SHADER
	var m := MeshInstance3D.new()
	var q := QuadMesh.new()
	q.size = Vector2(2, 2)
	if flat:
		q.orientation = PlaneMesh.FACE_Y
	m.mesh = q
	var mat := ShaderMaterial.new()
	mat.shader = _shock
	mat.set_shader_parameter("radius", radius)
	mat.set_shader_parameter("strength", strength)
	mat.set_shader_parameter("tint", Vector3(tint.r, tint.g, tint.b))
	mat.set_shader_parameter("flat_on_ground", flat)
	mat.render_priority = -10
	m.material_override = mat
	m.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	m.top_level = true
	m.extra_cull_margin = radius * 2.0
	parent.add_child(m)
	m.global_position = at
	var tw := m.create_tween()
	tw.tween_method(func(v: float) -> void: mat.set_shader_parameter("progress", v), 0.0, 1.0, life).set_ease(Tween.EASE_OUT).set_trans(Tween.TRANS_CUBIC)
	tw.tween_callback(m.queue_free)


## Cube debris: glowing voxels thrown out, falling and shrinking away.
static func cube_burst(parent: Node, at: Vector3, dir: Vector3, spread: float, amount: int, speed: float, size: float, colors: Gradient, life: float = 0.6) -> CPUParticles3D:
	var p := CPUParticles3D.new()
	p.one_shot = true
	p.explosiveness = 0.95
	p.amount = amount
	p.lifetime = life
	p.direction = dir
	p.spread = spread
	p.initial_velocity_min = speed * 0.35
	p.initial_velocity_max = speed
	p.gravity = Vector3(0, -7.0, 0)
	p.damping_min = 1.5
	p.damping_max = 3.0
	p.angular_velocity_min = -540.0
	p.angular_velocity_max = 540.0
	p.scale_amount_min = 0.5
	p.scale_amount_max = 1.3
	var curve := Curve.new()
	curve.add_point(Vector2(0, 1))
	curve.add_point(Vector2(0.7, 0.8))
	curve.add_point(Vector2(1, 0))
	p.scale_amount_curve = curve
	p.color_ramp = colors
	var b := BoxMesh.new()
	b.size = Vector3.ONE * size
	var mat := StandardMaterial3D.new()
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mat.vertex_color_use_as_albedo = true
	mat.disable_fog = true
	mat.albedo_color = hdr(Color.WHITE, 1.4)
	b.material = mat
	p.mesh = b
	p.top_level = true
	parent.add_child(p)
	p.global_position = at
	p.emitting = true
	p.finished.connect(p.queue_free)
	return p


## Thin streak sparks, stretched along their flight.
static func streak_burst(parent: Node, at: Vector3, dir: Vector3, spread: float, amount: int, speed: float, length: float, colors: Gradient, life: float = 0.35) -> CPUParticles3D:
	var p := CPUParticles3D.new()
	p.one_shot = true
	p.explosiveness = 1.0
	p.amount = amount
	p.lifetime = life
	p.direction = dir
	p.spread = spread
	p.initial_velocity_min = speed * 0.5
	p.initial_velocity_max = speed
	p.gravity = Vector3(0, -2.0, 0)
	p.damping_min = 4.0
	p.damping_max = 8.0
	p.particle_flag_align_y = true
	p.color_ramp = colors
	p.mesh = streak_mesh(length * 0.08, length)
	p.top_level = true
	parent.add_child(p)
	p.global_position = at
	p.emitting = true
	p.finished.connect(p.queue_free)
	return p


## Two crossed quads, long along Y, so a streak reads from any angle.
static func streak_mesh(width: float, length: float) -> ArrayMesh:
	var verts := PackedVector3Array()
	var uvs := PackedVector2Array()
	var hw: float = width * 0.5
	var hl: float = length * 0.5
	for axis: Vector3 in [Vector3.RIGHT, Vector3.BACK]:
		var s: Vector3 = axis * hw
		var corners: Array[Vector3] = [-s + Vector3(0, -hl, 0), s + Vector3(0, -hl, 0), s + Vector3(0, hl, 0), -s + Vector3(0, hl, 0)]
		var cuv: Array[Vector2] = [Vector2(0, 1), Vector2(1, 1), Vector2(1, 0), Vector2(0, 0)]
		for i: int in [0, 1, 2, 0, 2, 3]:
			verts.append(corners[i])
			uvs.append(cuv[i])
	var arr: Array = []
	arr.resize(Mesh.ARRAY_MAX)
	arr[Mesh.ARRAY_VERTEX] = verts
	arr[Mesh.ARRAY_TEX_UV] = uvs
	var m := ArrayMesh.new()
	m.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arr)
	m.surface_set_material(0, glow_material(Color.WHITE, 3.0, soft_tex(), true))
	return m


## A one-shot sound made in code, played at `at`.
static func play(parent: Node3D, at: Vector3, stream: AudioStream, volume_db: float = 0.0) -> void:
	var p := AudioStreamPlayer3D.new()
	p.stream = stream
	p.unit_size = 10.0
	p.volume_db = volume_db
	p.top_level = true
	parent.add_child(p)
	p.global_position = at
	p.play()
	p.finished.connect(p.queue_free)


## Builds a 16-bit mono clip from a per-sample function f(t) -> -1..1.
static func synth(length: float, f: Callable, rate: int = 22050) -> AudioStreamWAV:
	var n: int = int(length * rate)
	var data := PackedByteArray()
	data.resize(n * 2)
	for i: int in n:
		var v: float = clampf(float(f.call(float(i) / rate)), -1.0, 1.0)
		data.encode_s16(i * 2, int(v * 30000.0))
	var wav := AudioStreamWAV.new()
	wav.format = AudioStreamWAV.FORMAT_16_BITS
	wav.mix_rate = rate
	wav.stereo = false
	wav.data = data
	return wav
