class_name HamonFx
extends Node3D
## Hamon shown on the body instead of a meter (Elijah, 2026-12-15). Layered, in the art
## direction's Hamon colours (gold #fff6b8 / #ffd34a / orange #ff9a1a, nothing else glows gold):
##
## - Breathing: gold rings pulse out from the chest with each breath, motes of light are
##   drawn in toward it, and the chest glows.
## - Charge stage 1 (enough for the Hamon strike): each fist burns with a white-hot core,
##   gold ripple rings, diamond sparks and crackling arcs.
## - Charge stage 2 (enough for the special): arcs crawl up both arms, embers rise off
##   the body, a slow ripple spreads at the feet and the whole figure gets a warm aura.
## - Strikes: a ribbon trail behind the striking fist, then an impact burst (flash,
##   shockwave ring, spark spray) where it lands.
##
## Every number is in `tuning` (data/fx/hamon_fx_default.tres). Purely visual: it reads
## the fight state, never changes it.
##
## Use: add as a child of the character's Visual, call setup(rig) with the RigAnimator's
## part dictionary, then each frame set_state(breathing, charge, stage1, stage2).

const GOLD_PALE := Color(1.0, 0.965, 0.72)   # #fff6b8
const GOLD := Color(1.0, 0.827, 0.29)        # #ffd34a
const ORANGE := Color(1.0, 0.604, 0.102)     # #ff9a1a

@export var tuning: HamonFxTuning

var _rig: Dictionary = {}
var _breathing: bool = false
var _charge: float = 0.0
## 0..1 blends for the two stages, eased so they swell in rather than pop.
var _stage1: float = 0.0
var _stage2: float = 0.0
var _was_stage1: bool = false
var _was_stage2: bool = false
var _time: float = 0.0
var _breath_clock: float = 0.0
var _ring_clock: Dictionary = {"l": 0.0, "r": 0.0}
var _arc_clock: float = 0.0
var _rng := RandomNumberGenerator.new()

# Shared resources.
var _soft_tex: GradientTexture2D
var _diamond_tex: ImageTexture
var _ring_mesh: TorusMesh

# Per-fist layers.
var _fists: Dictionary = {}  # side -> {core, halo, sparks}
# Body layers.
var _chest_glow: MeshInstance3D
var _aura: MeshInstance3D
var _motes: CPUParticles3D
var _embers: CPUParticles3D
var _arcs: MeshInstance3D
var _arc_mesh: ImmediateMesh
var _arc_mat: StandardMaterial3D
var _rings: Array[Dictionary] = []  # live expanding rings {node, age, life, from, to, alpha}
var _trail: MeshInstance3D
var _trail_mesh: ImmediateMesh
var _trail_points: Array[Dictionary] = []  # {pos, age}
var _trail_side: String = ""
var _trail_left: float = 0.0
## Hits whose Hamon still crawls over the target: {at, left, size}.
var _shocks: Array[Dictionary] = []


func _init() -> void:
	if tuning == null:
		tuning = load("res://data/fx/hamon_fx_default.tres") as HamonFxTuning
	_rng.seed = 1607


func _ready() -> void:
	_make_shared()
	_make_layers()


## The RigAnimator's part dictionary (part key -> Node3D).
func setup(rig: Dictionary) -> void:
	_rig = rig


## breathing: holding breathe right now. charge: Hamon 0..1. stage1/stage2: whether
## the strike / special can be thrown.
func set_state(breathing: bool, charge: float, stage1: bool, stage2: bool) -> void:
	_breathing = breathing
	_charge = clampf(charge, 0.0, 1.0)
	if stage1 and not _was_stage1:
		_ignite_pop(1)
	if stage2 and not _was_stage2:
		_ignite_pop(2)
	_was_stage1 = stage1
	_was_stage2 = stage2


## Starts the swing trail behind one fist ("l" or "r") for `seconds`.
func play_strike(side: String, seconds: float) -> void:
	_trail_side = side
	_trail_left = seconds
	_trail_points.clear()


## The burst where a Hamon hit lands (global position). `big` for the special.
func impact(at: Vector3, big: bool) -> void:
	var k: float = tuning.impact_scale_special if big else 1.0
	_spawn_flash(at, tuning.impact_flash_size * k, tuning.impact_flash_time)
	# Ripples spread over the body that was hit, like a stone dropped in water: a train
	# of rings on the plane facing the attacker, each a little later and wider.
	var from_dir: Vector3 = (global_position + Vector3(0, 1.2, 0) - at)
	from_dir.y = 0.0
	from_dir = from_dir.normalized() if from_dir.length_squared() > 0.0001 else _camera_dir(at)
	# The rings face the camera so they read from any angle; the spot sits on the
	# target's surface toward the attacker, not inside its body.
	var surface: Vector3 = at + from_dir * tuning.impact_surface_offset
	var view := Basis.looking_at(_camera_dir(surface), Vector3.UP)
	var plane := view.rotated(view.x, PI * 0.5)
	for i: int in tuning.impact_ripples:
		var delay: float = i * tuning.impact_ripple_gap
		var radius: float = tuning.impact_ring_radius * k * (0.6 + 0.25 * i)
		get_tree().create_timer(delay).timeout.connect(_spawn_ring.bind(surface, plane, 0.04, radius, tuning.impact_ring_time, 1.0 - 0.15 * i, 0.012 * k))
	_shocks.append({"at": surface, "left": tuning.impact_shock_time * k, "size": 0.4 * k})
	var burst := _make_sparks(int(tuning.impact_sparks * k), 1.0, tuning.impact_spark_speed * k, 0.45)
	burst.one_shot = true
	burst.explosiveness = 0.95
	add_child(burst)
	burst.global_position = at
	burst.emitting = true
	get_tree().create_timer(1.2).timeout.connect(burst.queue_free)


func _process(delta: float) -> void:
	if delta <= 0.0:
		return
	_time += delta
	var t: HamonFxTuning = tuning
	var want1: float = 1.0 if _was_stage1 else clampf(_charge / maxf(t.stage1_at, 0.01), 0.0, 1.0) * t.pre_glow
	var want2: float = 1.0 if _was_stage2 else 0.0
	_stage1 = move_toward(_stage1, want1, delta / t.swell_time)
	_stage2 = move_toward(_stage2, want2, delta / t.swell_time)
	_update_breath(delta)
	_update_fists(delta)
	_update_body(delta)
	_update_arcs(delta)
	_update_rings(delta)
	_update_trail(delta)


# --- Breathing --------------------------------------------------------------------

func _update_breath(delta: float) -> void:
	var t: HamonFxTuning = tuning
	var chest: Vector3 = _part_pos("torso", Vector3(0, 0.18, -0.08))
	_motes.global_position = chest
	_motes.emitting = _breathing
	var pulse: float = 0.0
	if _breathing:
		_breath_clock += delta
		if _breath_clock >= t.breath_period:
			_breath_clock -= t.breath_period
			# Each breath sends ripples out over the ground from the feet, as if standing
			# in still water.
			var feet: Vector3 = global_position + Vector3(0, 0.02, 0)
			for i: int in 3:
				get_tree().create_timer(i * 0.09).timeout.connect(_spawn_ring.bind(feet, Basis(), t.breath_ring_start, t.breath_ring_radius * (0.75 + 0.2 * i), t.breath_ring_time, 0.75 - 0.18 * i, 0.012))
		pulse = 0.5 + 0.5 * sin(TAU * _breath_clock / t.breath_period)
	else:
		_breath_clock = t.breath_period * 0.8  # the first ring comes out quickly
	var glow_a: float = (0.35 + 0.45 * pulse) if _breathing else 0.0
	_fade(_chest_glow, glow_a, delta, 6.0)
	_chest_glow.global_position = chest
	_chest_glow.scale = Vector3.ONE * (0.8 + 0.4 * pulse)


# --- Fists ------------------------------------------------------------------------

func _update_fists(delta: float) -> void:
	var t: HamonFxTuning = tuning
	for side: String in ["l", "r"]:
		var f: Dictionary = _fists[side]
		var at: Vector3 = _fist_pos(side)
		var flicker: float = 0.85 + 0.15 * sin(_time * 37.0 + (0.0 if side == "l" else 2.0)) + _rng.randf_range(-0.06, 0.06)
		var core: MeshInstance3D = f["core"]
		var halo: MeshInstance3D = f["halo"]
		core.global_position = at
		halo.global_position = at
		core.scale = Vector3.ONE * (0.5 + 0.35 * _stage1 + 0.15 * _stage2) * flicker
		halo.scale = Vector3.ONE * (0.4 + 0.6 * _stage1 + 0.6 * _stage2) * (0.9 + 0.1 * flicker)
		_set_alpha(core, _stage1 * flicker)
		_set_alpha(halo, _stage1 * 0.45 + _stage2 * 0.15)
		var sparks: CPUParticles3D = f["sparks"]
		sparks.global_position = at
		sparks.emitting = _stage1 > 0.6
		sparks.amount = t.fist_sparks
		# Occasional ripple rings off the fist, faster when fully charged.
		if _stage1 > 0.9 and t.fist_ring_period > 0.0:
			_ring_clock[side] = (_ring_clock[side] as float) + delta
			var every: float = t.fist_ring_period * (0.6 if _stage2 > 0.5 else 1.0)
			if (_ring_clock[side] as float) >= every:
				_ring_clock[side] = 0.0
				var axis: Vector3 = _forearm_dir(side)
				var b := Basis.looking_at(axis, Vector3.UP if absf(axis.y) < 0.95 else Vector3.RIGHT)
				_spawn_ring(at, b.rotated(b.x, PI * 0.5), 0.06, t.fist_ring_radius, t.fist_ring_time, 1.0, 0.012)


# --- Body -------------------------------------------------------------------------

func _update_body(delta: float) -> void:
	var chest: Vector3 = _part_pos("torso", Vector3(0, 0.05, 0))
	_aura.global_position = chest + _camera_dir(chest) * -0.25
	var breath: float = 0.9 + 0.1 * sin(_time * 3.0)
	_aura.scale = Vector3(1.0, 1.6, 1.0) * breath
	_fade(_aura, _stage2 * 0.5, delta, 4.0)
	_embers.global_position = _part_pos("hips", Vector3(0, 0.1, 0))
	_embers.emitting = _stage2 > 0.6
	if _stage2 > 0.9:
		if fmod(_time, tuning.ground_ring_period) < delta:
			var feet: Vector3 = global_position + Vector3(0, 0.03, 0)
			_spawn_ring(feet, Basis(), 0.3, tuning.ground_ring_radius, tuning.ground_ring_time, 0.6, 0.02)


# --- Crackle arcs -----------------------------------------------------------------

## Jagged lightning, redrawn every few frames: around each fist from stage 1, and up
## both arms from stage 2. Each arc is a camera-facing ribbon: a thin white-hot core
## over a wider orange one.
func _update_arcs(delta: float) -> void:
	_arc_clock -= delta
	if _arc_clock > 0.0:
		return
	_arc_clock = tuning.arc_redraw_time
	_arc_mesh.clear_surfaces()
	var paths: Array[PackedVector3Array] = []
	# Breathing: short bolts flicker over the body's surface, more as the charge grows.
	if _breathing or _stage2 > 0.6:
		var n: int = int(round(lerpf(tuning.body_arcs_min, tuning.body_arcs_max, _charge)))
		for i: int in n:
			# Crawls over the skin: from one surface point to a nearby one on the same
			# part, so it reads as current running over the body, not sparks flying off.
			var key: String = BODY_PARTS[_rng.randi() % BODY_PARTS.size()]
			var ang: float = _rng.randf_range(0.0, TAU)
			var y: float = _part_height(key)
			var a: Vector3 = _part_pos(key, _surface_point(key, ang, y))
			var b: Vector3 = _part_pos(key, _surface_point(key, ang + _rng.randf_range(-0.9, 0.9), y + _rng.randf_range(-0.2, 0.2)))
			_bolt(paths, a, b, 5, 0.03)
	if _stage1 >= 0.6:
		for side: String in ["l", "r"]:
			var fist: Vector3 = _fist_pos(side)
			for i: int in tuning.fist_arcs:
				var dir: Vector3 = _rand_dir()
				_bolt(paths, fist + dir * 0.04, fist + dir * _rng.randf_range(0.14, 0.26) * (1.0 + 0.5 * _stage2), 6, 0.04)
			if _stage2 > 0.6:
				var elbow: Vector3 = _part_pos("forearm_" + side, Vector3.ZERO)
				var shoulder: Vector3 = _part_pos("arm_" + side, Vector3.ZERO)
				_bolt(paths, fist, elbow, 7, 0.05)
				if _rng.randf() < 0.7:
					_bolt(paths, elbow, shoulder, 6, 0.05)
	# Where a hit landed: bolts keep crawling out from the spot for a moment.
	for i: int in range(_shocks.size() - 1, -1, -1):
		var sh: Dictionary = _shocks[i]
		sh["left"] = (sh["left"] as float) - tuning.arc_redraw_time
		if (sh["left"] as float) <= 0.0:
			_shocks.remove_at(i)
			continue
		for j: int in 4:
			var c: Vector3 = sh["at"]
			_bolt(paths, c + _rand_dir() * 0.05, c + _rand_dir() * _rng.randf_range(0.15, sh["size"] as float), 6, 0.05)
	if paths.is_empty():
		return
	var cam: Vector3 = _camera_pos()
	var verts := PackedVector3Array()
	var cols := PackedColorArray()
	for p: PackedVector3Array in paths:
		_ribbon(verts, cols, p, cam, tuning.arc_width * 3.5, Color(ORANGE, 0.7))
		_ribbon(verts, cols, p, cam, tuning.arc_width, Color(GOLD_PALE, 1.0))
	_emit(_arc_mesh, verts, cols)


const BODY_PARTS: PackedStringArray = ["torso", "torso", "hips", "arm_l", "arm_r", "forearm_l", "forearm_r", "leg_l", "leg_r", "shin_l", "shin_r"]


## A bolt from a to b, sometimes with a short fork off its middle.
func _bolt(paths: Array[PackedVector3Array], a: Vector3, b: Vector3, steps: int, jitter: float) -> void:
	var main: PackedVector3Array = _jagged(a, b, steps, jitter)
	paths.append(main)
	if _rng.randf() < tuning.arc_fork_chance and main.size() > 3:
		var from: Vector3 = main[main.size() / 2]
		var len: float = a.distance_to(b) * 0.5
		paths.append(_jagged(from, from + ((b - a).normalized() + _rand_dir()).normalized() * len, 3, jitter * 0.8))


## A point on the outside of a body part at angle ang and height y, in that part's
## space (parts hang along -Y from their joint).
func _surface_point(key: String, ang: float, y: float) -> Vector3:
	var r: float = 0.2 if key == "torso" or key == "hips" else 0.09
	return Vector3(cos(ang) * r, y, sin(ang) * r)


## A random height along a body part.
func _part_height(key: String) -> float:
	return _rng.randf_range(-0.05, 0.4) if key == "torso" else -_rng.randf_range(0.0, 0.25)


func _rand_dir() -> Vector3:
	return Vector3(_rng.randf_range(-1, 1), _rng.randf_range(-1, 1), _rng.randf_range(-1, 1)).normalized()


func _jagged(a: Vector3, b: Vector3, steps: int, jitter: float) -> PackedVector3Array:
	var out := PackedVector3Array()
	for i: int in steps + 1:
		var k: float = float(i) / steps
		var p: Vector3 = a.lerp(b, k)
		if i > 0 and i < steps:
			p += Vector3(_rng.randf_range(-1, 1), _rng.randf_range(-1, 1), _rng.randf_range(-1, 1)) * jitter
		out.append(p)
	return out


## A camera-facing strip along pts. Neighbouring segments share their edge points
## (no gaps at the bends), the strip narrows toward the tip, and its colour fades to
## nothing at both edges so the glow is soft instead of a flat band.
static func _ribbon(verts: PackedVector3Array, cols: PackedColorArray, pts: PackedVector3Array, cam: Vector3, width: float, color: Color) -> void:
	var n: int = pts.size()
	if n < 2:
		return
	var sides := PackedVector3Array()
	for i: int in n:
		var along: Vector3 = pts[mini(i + 1, n - 1)] - pts[maxi(i - 1, 0)]
		var taper: float = lerpf(1.0, 0.35, float(i) / (n - 1))
		sides.append(along.cross(cam - pts[i]).normalized() * width * 0.5 * taper)
	var edge := Color(color, 0.0)
	for i: int in n - 1:
		var a: Vector3 = pts[i]
		var b: Vector3 = pts[i + 1]
		var sa: Vector3 = sides[i]
		var sb: Vector3 = sides[i + 1]
		# Two quads: left edge to centre line, centre line to right edge.
		for half: int in 2:
			var sgn: float = -1.0 if half == 0 else 1.0
			var quad: Array[Vector3] = [a + sa * sgn, a, b, a + sa * sgn, b, b + sb * sgn]
			var qc: Array[Color] = [edge, color, color, edge, color, edge]
			for k: int in 6:
				verts.append(quad[k])
				cols.append(qc[k])


## Draws the triangles into the mesh as one surface (nothing when empty).
func _emit(m: ImmediateMesh, verts: PackedVector3Array, cols: PackedColorArray) -> void:
	if verts.is_empty():
		return
	m.surface_begin(Mesh.PRIMITIVE_TRIANGLES, _arc_mat)
	for i: int in verts.size():
		m.surface_set_color(cols[i])
		m.surface_add_vertex(verts[i])
	m.surface_end()


# --- Rings ------------------------------------------------------------------------

func _spawn_ring(at: Vector3, basis: Basis, from: float, to: float, life: float, alpha: float, thickness: float) -> void:
	var ring := MeshInstance3D.new()
	var mesh := TorusMesh.new()
	mesh.inner_radius = 1.0 - thickness / maxf(to, 0.01) * 4.0
	mesh.outer_radius = 1.0
	mesh.rings = 48
	mesh.ring_segments = 6
	ring.mesh = mesh
	var mat := _add_material(GOLD, null, false)
	ring.material_override = mat
	ring.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(ring)
	ring.global_transform = Transform3D(basis.orthonormalized().scaled(Vector3.ONE * from), at)
	_rings.append({"node": ring, "age": 0.0, "life": life, "from": from, "to": to, "alpha": alpha, "basis": basis.orthonormalized(), "at": at})


func _update_rings(delta: float) -> void:
	for i: int in range(_rings.size() - 1, -1, -1):
		var r: Dictionary = _rings[i]
		r["age"] = (r["age"] as float) + delta
		var k: float = (r["age"] as float) / (r["life"] as float)
		var node: MeshInstance3D = r["node"]
		if k >= 1.0:
			node.queue_free()
			_rings.remove_at(i)
			continue
		var ease_out: float = 1.0 - pow(1.0 - k, 3.0)
		var radius: float = lerpf(r["from"] as float, r["to"] as float, ease_out)
		node.global_transform = Transform3D((r["basis"] as Basis).scaled(Vector3.ONE * radius), r["at"] as Vector3)
		var a: float = (r["alpha"] as float) * (1.0 - k) * (1.0 - k)
		var mat: StandardMaterial3D = node.material_override
		mat.albedo_color = Color(GOLD.lerp(ORANGE, k), a)


# --- Trail ------------------------------------------------------------------------

func _update_trail(delta: float) -> void:
	_trail_mesh.clear_surfaces()
	if _trail_left > 0.0:
		_trail_left -= delta
		_trail_points.push_front({"pos": _fist_pos(_trail_side), "age": 0.0})
	for p: Dictionary in _trail_points:
		p["age"] = (p["age"] as float) + delta
	while not _trail_points.is_empty() and (_trail_points.back()["age"] as float) > tuning.trail_time:
		_trail_points.pop_back()
	if _trail_points.size() < 2:
		return
	var cam: Vector3 = _camera_pos()
	var verts := PackedVector3Array()
	var cols := PackedColorArray()
	for i: int in _trail_points.size() - 1:
		var a: Vector3 = _trail_points[i]["pos"]
		var b: Vector3 = _trail_points[i + 1]["pos"]
		var ka: float = 1.0 - (_trail_points[i]["age"] as float) / tuning.trail_time
		var kb: float = 1.0 - (_trail_points[i + 1]["age"] as float) / tuning.trail_time
		var dir: Vector3 = b - a
		if dir.length_squared() < 0.000001:
			continue
		var side_a: Vector3 = dir.cross(cam - a).normalized() * tuning.trail_width * ka * ka
		var side_b: Vector3 = dir.cross(cam - b).normalized() * tuning.trail_width * kb * kb
		var ca := Color(GOLD_PALE.lerp(ORANGE, 1.0 - ka), ka * ka)
		var cb := Color(GOLD_PALE.lerp(ORANGE, 1.0 - kb), kb * kb)
		for v: Array in [[a - side_a, ca], [a + side_a, ca], [b + side_b, cb], [a - side_a, ca], [b + side_b, cb], [b - side_b, cb]]:
			verts.append(v[0] as Vector3)
			cols.append(v[1] as Color)
	_emit(_trail_mesh, verts, cols)


# --- Pops and flashes -------------------------------------------------------------

## A short flare when a stage is reached, so the moment reads.
func _ignite_pop(stage: int) -> void:
	for side: String in ["l", "r"]:
		var at: Vector3 = _fist_pos(side)
		_spawn_flash(at, 0.35 * stage, 0.18)
		_spawn_ring(at, Basis.looking_at(_camera_dir(at), Vector3.UP).rotated(Vector3.RIGHT, PI * 0.5), 0.05, 0.25 * stage, 0.35, 1.0, 0.015)
	if stage == 2:
		_spawn_ring(global_position + Vector3(0, 0.03, 0), Basis(), 0.2, 1.6, 0.6, 0.9, 0.03)


func _spawn_flash(at: Vector3, size: float, life: float) -> void:
	var q := _billboard(size, Color(GOLD_PALE, 1.0))
	add_child(q)
	q.global_position = at
	var mat: StandardMaterial3D = q.material_override
	var tw := create_tween()
	tw.tween_property(q, "scale", Vector3.ONE * 1.6, life).from(Vector3.ONE * 0.4).set_ease(Tween.EASE_OUT)
	tw.parallel().tween_property(mat, "albedo_color:a", 0.0, life)
	tw.tween_callback(q.queue_free)


# --- Construction -----------------------------------------------------------------

func _make_shared() -> void:
	var g := Gradient.new()
	g.offsets = PackedFloat32Array([0.0, 0.25, 0.6, 1.0])
	g.colors = PackedColorArray([Color(1, 1, 1, 1), Color(1, 1, 1, 0.75), Color(1, 1, 1, 0.18), Color(1, 1, 1, 0)])
	_soft_tex = GradientTexture2D.new()
	_soft_tex.gradient = g
	_soft_tex.fill = GradientTexture2D.FILL_RADIAL
	_soft_tex.fill_from = Vector2(0.5, 0.5)
	_soft_tex.fill_to = Vector2(1.0, 0.5)
	_soft_tex.width = 64
	_soft_tex.height = 64
	# A four-point diamond spark with a soft rim.
	var img := Image.create(32, 32, false, Image.FORMAT_RGBA8)
	for y: int in 32:
		for x: int in 32:
			var d: float = absf(x - 15.5) / 15.5 + absf(y - 15.5) / 15.5
			var a: float = clampf(1.0 - d, 0.0, 1.0)
			a = pow(a, 0.7)
			img.set_pixel(x, y, Color(1, 1, 1, a))
	_diamond_tex = ImageTexture.create_from_image(img)


func _make_layers() -> void:
	for side: String in ["l", "r"]:
		var core := _billboard(tuning.fist_core_size, Color(GOLD_PALE, 0.0))
		var halo := _billboard(tuning.fist_halo_size, Color(ORANGE, 0.0))
		var sparks := _make_sparks(tuning.fist_sparks, 0.45, tuning.fist_spark_speed, 0.08)
		for n: Node3D in [halo, core, sparks]:
			add_child(n)
		_fists[side] = {"core": core, "halo": halo, "sparks": sparks}
	_chest_glow = _billboard(0.7, Color(GOLD, 0.0))
	add_child(_chest_glow)
	_aura = _billboard(1.4, Color(ORANGE, 0.0))
	add_child(_aura)
	# Motes drawn in toward the chest while breathing.
	_motes = CPUParticles3D.new()
	_motes.amount = tuning.breath_motes
	_motes.lifetime = 0.7
	_motes.emission_shape = CPUParticles3D.EMISSION_SHAPE_SPHERE_SURFACE
	_motes.emission_sphere_radius = 0.9
	_motes.direction = Vector3.ZERO
	_motes.spread = 180.0
	_motes.gravity = Vector3.ZERO
	_motes.radial_accel_min = -6.0
	_motes.radial_accel_max = -4.0
	_motes.initial_velocity_min = 0.0
	_motes.initial_velocity_max = 0.2
	_motes.scale_amount_min = 0.5
	_motes.scale_amount_max = 1.0
	_motes.color_ramp = _ramp([Color(GOLD_PALE, 0.0), Color(GOLD, 0.9), Color(ORANGE, 0.0)], [0.0, 0.5, 1.0])
	_motes.mesh = _particle_quad(0.035, _soft_tex)
	_motes.emitting = false
	add_child(_motes)
	# Embers rising off the body at full charge.
	_embers = CPUParticles3D.new()
	_embers.amount = tuning.embers
	_embers.lifetime = 1.1
	_embers.emission_shape = CPUParticles3D.EMISSION_SHAPE_BOX
	_embers.emission_box_extents = Vector3(0.28, 0.5, 0.18)
	_embers.direction = Vector3.UP
	_embers.spread = 25.0
	_embers.gravity = Vector3(0, 1.2, 0)
	_embers.initial_velocity_min = 0.3
	_embers.initial_velocity_max = 0.9
	_embers.scale_amount_min = 0.4
	_embers.scale_amount_max = 1.0
	_embers.color_ramp = _ramp([Color(GOLD_PALE, 1.0), Color(GOLD, 0.8), Color(ORANGE, 0.0)], [0.0, 0.4, 1.0])
	_embers.mesh = _particle_quad(0.05, _diamond_tex)
	_embers.emitting = false
	add_child(_embers)
	_arc_mat = _add_material(Color.WHITE, null, true)
	_arc_mesh = ImmediateMesh.new()
	_arcs = MeshInstance3D.new()
	_arcs.mesh = _arc_mesh
	_arcs.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_arcs.top_level = true
	add_child(_arcs)
	_trail_mesh = ImmediateMesh.new()
	_trail = MeshInstance3D.new()
	_trail.mesh = _trail_mesh
	_trail.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_trail.top_level = true
	add_child(_trail)


func _make_sparks(amount: int, lifetime: float, speed: float, radius: float) -> CPUParticles3D:
	var p := CPUParticles3D.new()
	p.amount = maxi(amount, 1)
	p.lifetime = lifetime
	p.emission_shape = CPUParticles3D.EMISSION_SHAPE_SPHERE
	p.emission_sphere_radius = radius
	p.direction = Vector3.UP
	p.spread = 180.0
	p.gravity = Vector3(0, -1.5, 0)
	p.initial_velocity_min = speed * 0.4
	p.initial_velocity_max = speed
	p.damping_min = 2.0
	p.damping_max = 4.0
	p.scale_amount_min = 0.5
	p.scale_amount_max = 1.2
	var curve := Curve.new()
	curve.add_point(Vector2(0, 1))
	curve.add_point(Vector2(1, 0))
	p.scale_amount_curve = curve
	p.color_ramp = _ramp([Color(GOLD_PALE, 1.0), Color(GOLD, 1.0), Color(ORANGE, 0.0)], [0.0, 0.35, 1.0])
	p.mesh = _particle_quad(tuning.spark_size, _diamond_tex)
	p.emitting = false
	return p


func _particle_quad(size: float, tex: Texture2D) -> QuadMesh:
	var q := QuadMesh.new()
	q.size = Vector2(size, size)
	var mat := _add_material(Color.WHITE, tex, true)
	mat.billboard_mode = BaseMaterial3D.BILLBOARD_PARTICLES
	q.material = mat
	return q


func _billboard(size: float, color: Color) -> MeshInstance3D:
	var m := MeshInstance3D.new()
	var q := QuadMesh.new()
	q.size = Vector2(size, size)
	m.mesh = q
	var mat := _add_material(color, _soft_tex, false)
	mat.billboard_mode = BaseMaterial3D.BILLBOARD_ENABLED
	m.material_override = mat
	m.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	m.top_level = true
	return m


## Unshaded, additive, glowing (bright enough to bloom), never fogged or dotted.
static func _add_material(color: Color, tex: Texture2D, vertex_color: bool) -> StandardMaterial3D:
	var mat := StandardMaterial3D.new()
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	mat.blend_mode = BaseMaterial3D.BLEND_MODE_ADD
	mat.no_depth_test = false
	mat.depth_draw_mode = BaseMaterial3D.DEPTH_DRAW_DISABLED
	mat.cull_mode = BaseMaterial3D.CULL_DISABLED
	mat.albedo_color = color
	mat.vertex_color_use_as_albedo = vertex_color
	if tex != null:
		mat.albedo_texture = tex
	return mat


static func _ramp(colors: Array[Color], offsets: Array[float]) -> Gradient:
	var g := Gradient.new()
	g.offsets = PackedFloat32Array(offsets)
	g.colors = PackedColorArray(colors)
	return g


# --- Helpers ----------------------------------------------------------------------

func _set_alpha(m: MeshInstance3D, a: float) -> void:
	var mat: StandardMaterial3D = m.material_override
	mat.albedo_color.a = clampf(a, 0.0, 1.0)
	m.visible = a > 0.005


func _fade(m: MeshInstance3D, target: float, delta: float, rate: float) -> void:
	var mat: StandardMaterial3D = m.material_override
	_set_alpha(m, move_toward(mat.albedo_color.a, target, rate * delta))


func _part_pos(key: String, offset: Vector3) -> Vector3:
	var n: Node3D = _rig.get(key, null)
	if n == null or not is_instance_valid(n) or not n.is_inside_tree():
		return global_position + Vector3(0, 1.2, 0)
	return n.global_transform * offset


## The middle of a closed fist: a little past the wrist pivot along the hand.
func _fist_pos(side: String) -> Vector3:
	return _part_pos("hand_" + side, tuning.fist_offset)


func _forearm_dir(side: String) -> Vector3:
	var d: Vector3 = _fist_pos(side) - _part_pos("forearm_" + side, Vector3.ZERO)
	return d.normalized() if d.length_squared() > 0.0001 else Vector3.FORWARD


func _camera_pos() -> Vector3:
	var cam: Camera3D = get_viewport().get_camera_3d() if is_inside_tree() else null
	return cam.global_position if cam != null else global_position + Vector3(0, 1.5, 3)


func _camera_dir(from: Vector3) -> Vector3:
	var d: Vector3 = _camera_pos() - from
	return d.normalized() if d.length_squared() > 0.0001 else Vector3.BACK
