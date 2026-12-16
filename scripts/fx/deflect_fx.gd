class_name DeflectFx
extends RefCounted
## Perfect block: the "guard spark". Reads in one frame as different from a normal block
## (small pale-blue puff): a razor-thin gold needle glint and hairline crack flash at the contact, a white-hot
## core flashes, a cyan brush-stroke arc sweeps off to the side where the blow was turned,
## the deflected sparks and cube chips fly sideways (not through the defender), a thin
## ring races out, and a bright bell "ting" plays. ~0.35 s at game speed.

const GOLD: Color = Color(1.0, 0.84, 0.3)
const GOLD_PALE: Color = Color(1.0, 0.96, 0.75)
const CYAN: Color = Color(0.45, 0.95, 1.0)
const STAR_PURPLE: Color = Color(0.62, 0.3, 1.0)
const STAR_CORE: Color = Color(0.92, 0.85, 1.0)

static var _ting: AudioStreamWAV = null


## `at` is the contact point; `blow` the way the attack travelled (attacker to defender).
## `side` (+1/-1) is which way the defender's arm turned the blow, as seen by the attacker.
## `style`: &"glint" (default) or &"star" (the hero bloodline's mark: a sharp five-point
## star built from needles; per character via "parry_style" in its <id>.json).
static func play(parent: Node3D, at: Vector3, blow: Vector3, side: float = 1.0, style: StringName = &"glint") -> void:
	if parent == null or not parent.is_inside_tree():
		return
	var fwd := Vector3(blow.x, 0.0, blow.z)
	fwd = fwd.normalized() if fwd.length_squared() > 0.0001 else Vector3.FORWARD
	var lateral: Vector3 = fwd.cross(Vector3.UP).normalized() * side
	# Turned aside: the spray leaves sideways and back toward the attacker.
	var deflect: Vector3 = (lateral * 1.0 - fwd * 0.55 + Vector3.UP * 0.35).normalized()
	var face: Basis = FxKit.facing_camera(parent, at)
	var cam: Camera3D = parent.get_viewport().get_camera_3d()
	var cam_right: Vector3 = cam.global_basis.x if cam != null else Vector3.RIGHT

	# 1. Needle glint: a few long, razor-thin spikes of light from the contact (one
	# dominant diagonal pair, shorter ones off it), gold-edged over a thin ink backing,
	# plus a jagged hairline crack running the way the blow was turned. Fast in (2
	# frames), then the needles thin out and retract.
	var glint := Node3D.new()
	glint.top_level = true
	parent.add_child(glint)
	var qb: Basis = quad_basis(parent, at)
	glint.global_transform = Transform3D(qb, at)
	var rng := RandomNumberGenerator.new()
	rng.randomize()
	var tilt: float = deg_to_rad(rng.randf_range(20.0, 35.0))
	# [angle, length, width] of each needle, in the glint's plane.
	var star: bool = style == &"star"
	var needles: Array = []
	if star:
		# Five long points, upright, with short thin rays between them: a star drawn in
		# light, not a filled shape.
		for i: int in 5:
			var a: float = PI * 0.5 + TAU * i / 5.0
			# Broad at the middle, sharp at the tips.
			needles.append([a, 0.6, 0.15])
			needles.append([a + TAU / 10.0, 0.16, 0.018])
	else:
		needles = [
			[tilt, 0.95, 0.045], [tilt + PI, 0.8, 0.04],
			[tilt + PI * 0.5 + rng.randf_range(-0.2, 0.2), 0.38, 0.028],
			[tilt - PI * 0.5 + rng.randf_range(-0.2, 0.2), 0.3, 0.025],
		]
		for i: int in 3:
			needles.append([rng.randf() * TAU, rng.randf_range(0.14, 0.24), 0.016])
	var layers: Array = [
		[FxKit.flat_material(FxKit.INK, 1.0), 1.12, 2.2, -0.004],
		[FxKit.glow_material(GOLD, 1.5), 1.0, 1.4, 0.0],
		[FxKit.glow_material(GOLD_PALE, 2.2), 0.85, 0.5, 0.004],
	]
	if star:
		# Solid purple points over an ink rim, with a pale hot core in the middle.
		layers = [
			[FxKit.flat_material(FxKit.INK, 1.0), 1.1, 1.35, -0.004],
			[FxKit.flat_material(STAR_PURPLE, 1.5), 1.0, 1.0, 0.0],
			[FxKit.glow_material(STAR_CORE, 2.0), 0.42, 0.55, 0.004],
		]
	for l: Array in layers:
		var m := MeshInstance3D.new()
		m.mesh = needle_mesh(needles, float(l[1]), float(l[2]), l[0])
		m.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		m.position = Vector3(0, 0, float(l[3]))
		glint.add_child(m)
	if star:
		# A crisp thin circle round the star, and a slow turn while it holds.
		for k: int in 2:
			var ring := MeshInstance3D.new()
			var ink: bool = k == 0
			ring.mesh = FxKit.arc_mesh(0.42, 0.03 if ink else 0.014, 0.0, TAU, FxKit.flat_material(FxKit.INK, 1.0) if ink else FxKit.glow_material(STAR_PURPLE, 2.6, null, true), 48)
			ring.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
			ring.position = Vector3(0, 0, -0.003 if ink else 0.003)
			glint.add_child(ring)
		glint.create_tween().tween_property(glint, "rotation:z", glint.rotation.z - 0.35 * side, 0.26).set_ease(Tween.EASE_OUT)
	# The hairline crack: a jagged thin line from the contact toward the turned side.
	var screen_dir: float = 1.0 if (lateral.dot(cam_right)) >= 0.0 else -1.0
	var crack_pts: Array[Vector2] = [Vector2.ZERO]
	var p2 := Vector2.ZERO
	for k: int in 6:
		p2 += Vector2(screen_dir * rng.randf_range(0.07, 0.12), rng.randf_range(-0.07, 0.05))
		crack_pts.append(p2)
	for k: int in (0 if star else 2):
		var cm := MeshInstance3D.new()
		var ink: bool = k == 0
		cm.mesh = polyline_mesh(crack_pts, 0.022 if ink else 0.009, FxKit.flat_material(FxKit.INK, 1.0) if ink else FxKit.glow_material(CYAN, 3.5))
		cm.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		cm.position = Vector3(0, 0, 0.006 if not ink else 0.002)
		glint.add_child(cm)
	glint.scale = Vector3(0.3, 0.3, 1.0)
	var tw := glint.create_tween()
	tw.tween_property(glint, "scale", Vector3(1.0, 1.0, 1.0), 0.035).set_ease(Tween.EASE_OUT).set_trans(Tween.TRANS_EXPO)
	tw.tween_interval(0.07)
	if star:
		tw.tween_interval(0.05)
		tw.tween_property(glint, "scale", Vector3(0.05, 0.05, 1.0), 0.14).set_ease(Tween.EASE_IN).set_trans(Tween.TRANS_QUAD)
	else:
		tw.tween_property(glint, "scale", Vector3(1.25, 0.08, 1.0), 0.14).set_ease(Tween.EASE_IN).set_trans(Tween.TRANS_QUAD)
	tw.tween_callback(glint.queue_free)

	# 2. White-hot core and a light that hits both bodies.
	FxKit.spawn_flash(parent, at, 0.3, GOLD_PALE, 1.8, 0.08)
	FxKit.spawn_light(parent, at, GOLD, 1.4, 2.2, 0.25)

	# 3. The deflection arc: a cyan brush stroke sweeping round the contact toward `side`.
	var arc_root := Node3D.new()
	arc_root.top_level = true
	parent.add_child(arc_root)
	arc_root.global_transform = Transform3D(qb, at)
	# The stroke starts above the contact and curls down toward the deflected side.
	var screen_side: float = signf(lateral.dot(cam_right)) if absf(lateral.dot(cam_right)) > 0.05 else side
	var a0: float = PI * 0.6 if screen_side > 0.0 else PI * 0.4
	var sweep: float = -PI * 0.9 * screen_side
	for k: int in 2:
		var arc := MeshInstance3D.new()
		var ink: bool = k == 0
		var mat: StandardMaterial3D = FxKit.flat_material(FxKit.INK, 1.0) if ink else FxKit.glow_material(CYAN, 3.2, null, true)
		if not ink:
			mat.vertex_color_use_as_albedo = true
		arc.mesh = FxKit.arc_mesh(0.42, 0.16 if ink else 0.1, a0, a0 + sweep, mat)
		arc.position = Vector3(0, 0, -0.005 if ink else 0.0)
		arc.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		arc_root.add_child(arc)
	arc_root.scale = Vector3.ONE * 0.6
	var tw2 := arc_root.create_tween()
	tw2.set_parallel()
	tw2.tween_property(arc_root, "scale", Vector3.ONE * 1.5, 0.22).set_ease(Tween.EASE_OUT).set_trans(Tween.TRANS_CUBIC)
	tw2.tween_property(arc_root, "rotation:z", arc_root.rotation.z - 0.6 * screen_side, 0.22).set_ease(Tween.EASE_OUT)
	tw2.chain().tween_callback(arc_root.queue_free)
	for child: Node in arc_root.get_children():
		var mi: MeshInstance3D = child
		var mm: StandardMaterial3D = mi.mesh.surface_get_material(0)
		arc_root.create_tween().tween_property(mm, "albedo_color:a", 0.0, 0.22).set_delay(0.06)

	# 4. A thin ring racing out, and a screen warp.
	FxKit.spawn_ring(parent, at, face, 0.1, 0.75, 0.18, GOLD_PALE, 1.6)
	FxKit.spawn_shockwave(parent, at, 1.4, 0.28, 0.035, GOLD)

	# 5. Deflected sparks and cube chips, sideways.
	var spark_cols: Gradient = FxKit.ramp([Color(GOLD_PALE, 1.0), Color(GOLD, 1.0), Color(1.0, 0.5, 0.2, 0.0)], [0.0, 0.4, 1.0])
	FxKit.streak_burst(parent, at, deflect, 30.0, 22, 9.0, 0.35, spark_cols, 0.3)
	FxKit.streak_burst(parent, at, -deflect.reflect(Vector3.UP) * 0.2 + Vector3.UP, 70.0, 8, 4.0, 0.2, spark_cols, 0.25)
	var cube_cols: Gradient = FxKit.ramp([Color(1, 1, 1, 1), Color(CYAN, 1.0), Color(0.3, 0.5, 1.0, 1.0)], [0.0, 0.3, 1.0])
	FxKit.cube_burst(parent, at, deflect, 35.0, 14, 5.5, 0.045, cube_cols, 0.45)

	FxKit.play(parent, at, ting())


## Perfect dodge: a cyan glint ring and a spray of streaks left behind where the dodger
## was, so the slip reads (slow time does the rest).
static func evade(parent: Node3D, at: Vector3, dodge_dir: Vector3) -> void:
	if parent == null or not parent.is_inside_tree():
		return
	var cols: Gradient = FxKit.ramp([Color(1, 1, 1, 1), Color(CYAN, 1.0), Color(0.3, 0.5, 1.0, 0.0)], [0.0, 0.4, 1.0])
	var back: Vector3 = -Vector3(dodge_dir.x, 0.0, dodge_dir.z).normalized() if dodge_dir.length_squared() > 0.0001 else Vector3.UP
	FxKit.streak_burst(parent, at, (back + Vector3.UP * 0.2).normalized(), 25.0, 14, 6.0, 0.45, cols, 0.35)
	FxKit.spawn_ring(parent, at, FxKit.facing_camera(parent, at), 0.1, 0.7, 0.25, CYAN, 2.5)


## Thin tapered spikes in the XY plane from the origin: each [angle, length, width],
## scaled by `len_k` and `width_k` (for an ink backing that peeks out round them).
static func needle_mesh(needles: Array, len_k: float, width_k: float, mat: Material) -> ArrayMesh:
	var verts := PackedVector3Array()
	for n: Array in needles:
		var a: float = float(n[0])
		var l: float = float(n[1]) * len_k
		var w: float = float(n[2]) * width_k
		var d := Vector3(cos(a), sin(a), 0.0)
		var side := Vector3(-d.y, d.x, 0.0)
		var base: Vector3 = d * l * 0.06
		# A long thin diamond: widest just off the center, sharp at both ends.
		verts.append_array([-d * w, base + side * w, d * l, -d * w, d * l, base - side * w])
	var arr: Array = []
	arr.resize(Mesh.ARRAY_MAX)
	arr[Mesh.ARRAY_VERTEX] = verts
	var m := ArrayMesh.new()
	m.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arr)
	m.surface_set_material(0, mat)
	return m


## A thin flat strip through `pts` (XY plane), tapering to a point at the far end.
static func polyline_mesh(pts: Array[Vector2], width: float, mat: Material) -> ArrayMesh:
	var verts := PackedVector3Array()
	for i: int in pts.size() - 1:
		var a: Vector2 = pts[i]
		var b: Vector2 = pts[i + 1]
		var n: Vector2 = (b - a).normalized().orthogonal()
		var wa: float = width * (1.0 - float(i) / (pts.size() - 1))
		var wb: float = width * (1.0 - float(i + 1) / (pts.size() - 1))
		var q: Array[Vector3] = [Vector3(a.x + n.x * wa, a.y + n.y * wa, 0), Vector3(a.x - n.x * wa, a.y - n.y * wa, 0),
			Vector3(b.x - n.x * wb, b.y - n.y * wb, 0), Vector3(b.x + n.x * wb, b.y + n.y * wb, 0)]
		verts.append_array([q[0], q[1], q[2], q[0], q[2], q[3]])
	var arr: Array = []
	arr.resize(Mesh.ARRAY_MAX)
	arr[Mesh.ARRAY_VERTEX] = verts
	var m := ArrayMesh.new()
	m.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arr)
	m.surface_set_material(0, mat)
	return m


## Turns a shape drawn in the XY plane (facing +Z) to face the camera, upright.
static func quad_basis(node: Node, at: Vector3) -> Basis:
	var cam: Camera3D = node.get_viewport().get_camera_3d()
	var to_cam: Vector3 = (cam.global_position - at) if cam != null else Vector3.BACK
	return Basis.looking_at(-to_cam.normalized(), Vector3.UP)


## A bright guard ping: a struck-metal bell (inharmonic partials, fast attack, ringing
## tail) over a short click, clearly unlike the dull block thump.
static func ting() -> AudioStreamWAV:
	if _ting == null:
		var rng := RandomNumberGenerator.new()
		rng.seed = 41
		_ting = FxKit.synth(0.7, func(t: float) -> float:
			var bell: float = 0.0
			var partials: Array = [[1240.0, 1.0, 6.0], [2610.0, 0.55, 9.0], [3890.0, 0.35, 14.0], [5520.0, 0.2, 22.0], [620.0, 0.4, 10.0]]
			for p: Array in partials:
				bell += sin(TAU * float(p[0]) * t) * float(p[1]) * exp(-t * float(p[2]))
			var click: float = rng.randf_range(-1.0, 1.0) * exp(-t * 160.0)
			var thump: float = sin(TAU * 140.0 * t) * exp(-t * 35.0)
			return (bell * 0.42 + click * 0.5 + thump * 0.45) * minf(1.0, t * 800.0))
	return _ting
