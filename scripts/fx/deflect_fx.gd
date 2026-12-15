class_name DeflectFx
extends RefCounted
## Perfect block: the "guard spark". Reads in one frame as different from a normal block
## (small pale-blue puff): a jagged ink-rimmed gold star pops at the contact, a white-hot
## core flashes, a cyan brush-stroke arc sweeps off to the side where the blow was turned,
## the deflected sparks and cube chips fly sideways (not through the defender), a thin
## ring races out, and a bright bell "ting" plays. ~0.35 s at game speed.

const GOLD: Color = Color(1.0, 0.84, 0.3)
const GOLD_PALE: Color = Color(1.0, 0.96, 0.75)
const CYAN: Color = Color(0.45, 0.95, 1.0)

static var _ting: AudioStreamWAV = null


## `at` is the contact point; `blow` the way the attack travelled (attacker to defender).
## `side` (+1/-1) is which way the defender's arm turned the blow, as seen by the attacker.
static func play(parent: Node3D, at: Vector3, blow: Vector3, side: float = 1.0) -> void:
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

	# 1. Ink-rimmed gold star: ink star behind, gold star, white-hot center star.
	var star_root := Node3D.new()
	star_root.top_level = true
	parent.add_child(star_root)
	var qb: Basis = quad_basis(parent, at)
	star_root.global_transform = Transform3D(qb, at)
	var seed_value: int = randi()
	var layers: Array = [
		[FxKit.flat_material(FxKit.INK, 1.0), 0.62, 0.2, 0.0],
		[FxKit.flat_material(GOLD, 1.8), 0.52, 0.15, 0.01],
		[FxKit.flat_material(GOLD_PALE, 2.4), 0.26, 0.07, 0.02],
	]
	for l: Array in layers:
		var m := MeshInstance3D.new()
		m.mesh = FxKit.star_mesh(7, float(l[1]), float(l[2]), seed_value, l[0])
		m.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		m.position = Vector3(0, 0, float(l[3]))
		star_root.add_child(m)
	star_root.scale = Vector3.ONE * 0.2
	star_root.rotate_object_local(Vector3.BACK, randf() * TAU)
	var tw := star_root.create_tween()
	tw.tween_property(star_root, "scale", Vector3.ONE * 1.15, 0.05).set_ease(Tween.EASE_OUT).set_trans(Tween.TRANS_BACK)
	tw.tween_interval(0.06)
	tw.tween_property(star_root, "scale", Vector3(0.05, 0.05, 0.05), 0.16).set_ease(Tween.EASE_IN).set_trans(Tween.TRANS_QUAD)
	tw.tween_callback(star_root.queue_free)

	# 2. White-hot core and a light that hits both bodies.
	FxKit.spawn_flash(parent, at, 0.45, GOLD_PALE, 2.5, 0.1)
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
	FxKit.cube_burst(parent, at, deflect, 35.0, 14, 5.5, 0.045, cube_cols, 0.7)

	FxKit.play(parent, at, ting())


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
