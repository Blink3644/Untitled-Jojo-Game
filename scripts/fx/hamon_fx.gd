class_name HamonFx
extends Node3D
## Hamon shown on the body instead of a meter (Elijah, 2026-12-15). Our own effect, built
## on the general traits of how Hamon reads: crackling current over the skin, ripples
## spreading through what it touches, sun-gold light. Colours from the art direction
## (gold #fff6b8 / #ffd34a / orange #ff9a1a, nothing else glows gold).
##
## - Breathing: ripples spread over the ground from the feet with each breath, motes are
##   drawn in to the chest, and current crawls over the skin, more as the charge grows.
## - Stage 1 (strike ready): each fist burns, throws sparks and crackles, and lights the
##   body around it.
## - Stage 2 (special ready): current runs up both arms, embers rise, slow ripples at the
##   feet, and a warm aura.
## - Strikes: a trail behind the fist; on the hit a flash, a light burst, a heat-haze
##   shockwave, a train of ripples across the target and current that keeps crawling.
##
## Three looks (tuning.style): SMOOTH (soft ribbons and glows), VOXEL (bolts, sparks,
## ripples and debris built from small glowing cubes) and MIX (smooth bolts and
## ripples, cube sparks and debris; Elijah's pick, the default). All are bright enough
## to bloom, so the scene's WorldEnvironment needs glow on.
##
## Every number is in `tuning` (data/fx/hamon_fx_default.tres). Purely visual: it reads
## the fight state, never changes it.
##
## Use: add as a child of the character's Visual, call setup(rig) with the RigAnimator's
## part dictionary, then each frame set_state(breathing, charge, stage1, stage2).

const GOLD_PALE := Color(1.0, 0.965, 0.72)   # #fff6b8
const GOLD := Color(1.0, 0.827, 0.29)        # #ffd34a
const ORANGE := Color(1.0, 0.604, 0.102)     # #ff9a1a

## Screen-space heat haze: a ring that bends what is behind it as it spreads.
const SHOCKWAVE_SHADER: String = """
shader_type spatial;
render_mode unshaded, cull_disabled, depth_draw_never, shadows_disabled, fog_disabled;
uniform sampler2D screen_tex : hint_screen_texture, filter_linear_mipmap;
uniform float progress = 0.0;
uniform float strength = 0.035;
uniform float radius = 1.0;
void vertex() {
	MODELVIEW_MATRIX = VIEW_MATRIX * mat4(INV_VIEW_MATRIX[0], INV_VIEW_MATRIX[1], INV_VIEW_MATRIX[2], MODEL_MATRIX[3]);
	VERTEX *= radius;
}
void fragment() {
	vec2 d = UV - 0.5;
	float r = length(d) * 2.0;
	if (r > 1.0) {
		discard;
	}
	float band = smoothstep(progress - 0.22, progress, r) * (1.0 - smoothstep(progress, progress + 0.06, r));
	if (band < 0.01) {
		discard;  // leave the rest of the screen untouched
	}
	vec2 dir = d / max(length(d), 0.0001);
	vec2 off = dir * band * strength * (1.0 - progress);
	ALBEDO = texture(screen_tex, SCREEN_UV - off).rgb + vec3(1.0, 0.8, 0.4) * band * 0.15 * (1.0 - progress);
}
"""

enum Style { SMOOTH, VOXEL, MIX }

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
var _ground_clock: float = 0.0
var _arc_clock: float = 0.0
var _rng := RandomNumberGenerator.new()

# Shared resources.
var _soft_tex: GradientTexture2D
var _ring_tex: GradientTexture2D
var _diamond_tex: ImageTexture
var _shock_shader: Shader

# Per-fist layers: side -> {core, halo, sparks, light}.
var _fists: Dictionary = {}
# Body layers.
var _chest_glow: MeshInstance3D
var _chest_light: OmniLight3D
var _aura: MeshInstance3D
var _motes: CPUParticles3D
var _embers: CPUParticles3D
# Smooth look: bolts and trail as camera-facing ribbons.
var _arcs: MeshInstance3D
var _arc_mesh: ImmediateMesh
var _arc_mat: StandardMaterial3D
var _trail: MeshInstance3D
var _trail_mesh: ImmediateMesh
# Voxel look: bolts in one cube set (redrawn with the bolts), rings and trail in another
# (redrawn every frame).
var _vox_arcs: MultiMeshInstance3D
var _vox_live: MultiMeshInstance3D
var _vox_cells: Array[Dictionary] = []  # this frame's live cubes {pos, color, scale}

var _rings: Array[Dictionary] = []  # live expanding rings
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


## Bolts, ripples and trail as cubes (VOXEL only).
func _voxel() -> bool:
	return tuning.style == Style.VOXEL


## Sparks, embers, motes and hit debris as cubes (VOXEL and MIX).
func _cube_bits() -> bool:
	return tuning.style != Style.SMOOTH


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
	var t: HamonFxTuning = tuning
	var k: float = t.impact_scale_special if big else 1.0
	var from_dir: Vector3 = (global_position + Vector3(0, 1.2, 0) - at)
	from_dir.y = 0.0
	from_dir = from_dir.normalized() if from_dir.length_squared() > 0.0001 else _camera_dir(at)
	# The burst sits on the target's surface toward the attacker, not inside its body.
	var surface: Vector3 = at + from_dir * t.impact_surface_offset
	_spawn_flash(surface, t.impact_flash_size * k, t.impact_flash_time)
	_spawn_light(surface, t.impact_light_energy * k, t.impact_light_range * k, t.impact_light_time)
	_spawn_shockwave(surface, t.shockwave_radius * k, t.shockwave_time)
	# Ripples spread over the body that was hit like a stone dropped in water: a train of
	# rings, each a little later and wider. They face the camera so they read from any angle.
	var view := Basis.looking_at(_camera_dir(surface), Vector3.UP)
	var plane := view.rotated(view.x, PI * 0.5)
	for i: int in t.impact_ripples:
		var radius: float = t.impact_ring_radius * k * (0.6 + 0.25 * i)
		get_tree().create_timer(i * t.impact_ripple_gap).timeout.connect(_spawn_ring.bind(surface, plane, 0.04, radius, t.impact_ring_time, 1.0 - 0.15 * i))
	_shocks.append({"at": surface, "left": t.impact_shock_time * k, "size": 0.4 * k})
	var burst := _make_sparks(int(t.impact_sparks * k), 0.9, t.impact_spark_speed * k, 0.1)
	burst.one_shot = true
	burst.explosiveness = 0.95
	add_child(burst)
	burst.global_position = surface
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
	_vox_cells.clear()
	_update_breath(delta)
	_update_fists(delta)
	_update_body(delta)
	_update_arcs(delta)
	_update_rings(delta)
	_update_trail(delta)
	if _voxel():
		_draw_cubes(_vox_live, _vox_cells)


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
				get_tree().create_timer(i * 0.09).timeout.connect(_spawn_ring.bind(feet, Basis(), t.breath_ring_start, t.breath_ring_radius * (0.75 + 0.2 * i), t.breath_ring_time, 0.55 - 0.15 * i))
		pulse = 0.5 + 0.5 * sin(TAU * _breath_clock / t.breath_period)
	else:
		_breath_clock = t.breath_period * 0.8  # the first ripple comes out quickly
	var glow_a: float = (0.3 + 0.4 * pulse) * (0.4 + 0.6 * _charge) if _breathing else 0.0
	_fade(_chest_glow, glow_a, delta, 6.0)
	_chest_glow.global_position = chest
	_chest_glow.scale = Vector3.ONE * (0.8 + 0.4 * pulse)
	_chest_light.global_position = chest + _camera_dir(chest) * 0.3
	_chest_light.light_energy = move_toward(_chest_light.light_energy, t.chest_light_energy * glow_a, delta * 8.0)


# --- Fists ------------------------------------------------------------------------

func _update_fists(_delta: float) -> void:
	var t: HamonFxTuning = tuning
	for side: String in ["l", "r"]:
		var f: Dictionary = _fists[side]
		var at: Vector3 = _fist_pos(side)
		# Two sines plus noise: an unsteady, living flicker rather than a pulse.
		var flicker: float = 0.82 + 0.1 * sin(_time * 37.0 + (0.0 if side == "l" else 2.0)) + 0.08 * sin(_time * 61.0) + _rng.randf_range(-0.07, 0.07)
		var core: MeshInstance3D = f["core"]
		var halo: MeshInstance3D = f["halo"]
		core.global_position = at
		halo.global_position = at
		core.scale = Vector3.ONE * (0.5 + 0.35 * _stage1 + 0.15 * _stage2) * flicker
		halo.scale = Vector3.ONE * (0.4 + 0.6 * _stage1 + 0.5 * _stage2) * (0.9 + 0.1 * flicker)
		_set_alpha(core, _stage1 * flicker * (0.55 if _voxel() else 1.0))
		_set_alpha(halo, _stage1 * 0.25 + _stage2 * 0.1)
		var sparks: CPUParticles3D = f["sparks"]
		sparks.global_position = at
		sparks.emitting = _stage1 > 0.6
		var light: OmniLight3D = f["light"]
		light.global_position = at + _camera_dir(at) * 0.12
		light.light_energy = t.fist_light_energy * (_stage1 * 0.7 + _stage2 * 0.5) * flicker
		light.visible = light.light_energy > 0.01
		if _voxel() and _stage1 > 0.3:
			# A small cluster of hot cubes in the fist, jittering like a flame.
			for i: int in t.voxel_fist_cubes:
				var p: Vector3 = at + _rand_dir() * _rng.randf_range(0.0, 0.07 + 0.04 * _stage2)
				_vox_cells.append({"pos": p, "color": GOLD_PALE if i % 3 != 0 else GOLD, "scale": _stage1 * _rng.randf_range(0.6, 1.0)})


# --- Body -------------------------------------------------------------------------

func _update_body(delta: float) -> void:
	var t: HamonFxTuning = tuning
	var chest: Vector3 = _part_pos("torso", Vector3(0, 0.05, 0))
	_aura.global_position = chest + _camera_dir(chest) * -0.25
	var breath: float = 0.9 + 0.1 * sin(_time * 3.0)
	_aura.scale = Vector3(1.0, 1.6, 1.0) * breath
	_fade(_aura, _stage2 * 0.4, delta, 4.0)
	_embers.global_position = _part_pos("hips", Vector3(0, 0.1, 0))
	_embers.emitting = _stage2 > 0.6
	if _stage2 > 0.9:
		_ground_clock += delta
		if _ground_clock >= t.ground_ring_period:
			_ground_clock = 0.0
			_spawn_ring(global_position + Vector3(0, 0.03, 0), Basis(), 0.3, t.ground_ring_radius, t.ground_ring_time, 0.6)
	else:
		_ground_clock = t.ground_ring_period * 0.7


# --- Crackle arcs -----------------------------------------------------------------

## Jagged current, redrawn every few frames: over the skin while breathing, around each
## fist from stage 1, up both arms from stage 2, and from where a hit landed.
func _update_arcs(delta: float) -> void:
	var t: HamonFxTuning = tuning
	_arc_clock -= delta
	if _arc_clock > 0.0:
		return
	_arc_clock = t.arc_redraw_time
	var paths: Array[Dictionary] = []  # {pts, bright}
	if _breathing or _stage2 > 0.6:
		var n: int = int(round(lerpf(t.body_arcs_min, t.body_arcs_max, _charge)))
		for i: int in n:
			# Crawls over the skin: from one surface point to a nearby one on the same
			# part, so it reads as current running over the body, not sparks flying off.
			var key: String = BODY_PARTS[_rng.randi() % BODY_PARTS.size()]
			var ang: float = _rng.randf_range(0.0, TAU)
			var y: float = _part_height(key)
			var a: Vector3 = _part_pos(key, _surface_point(key, ang, y))
			var b: Vector3 = _part_pos(key, _surface_point(key, ang + _rng.randf_range(-0.9, 0.9), y + _rng.randf_range(-0.2, 0.2)))
			_bolt(paths, a, b, 0.18)
	if _stage1 >= 0.6:
		for side: String in ["l", "r"]:
			var fist: Vector3 = _fist_pos(side)
			for i: int in t.fist_arcs:
				var dir: Vector3 = _rand_dir()
				_bolt(paths, fist + dir * 0.04, fist + dir * _rng.randf_range(0.14, 0.26) * (1.0 + 0.5 * _stage2), 0.22)
			if _stage2 > 0.6:
				var elbow: Vector3 = _part_pos("forearm_" + side, Vector3.ZERO)
				var shoulder: Vector3 = _part_pos("arm_" + side, Vector3.ZERO)
				_bolt(paths, fist, elbow, 0.12)
				if _rng.randf() < 0.7:
					_bolt(paths, elbow, shoulder, 0.12)
	for i: int in range(_shocks.size() - 1, -1, -1):
		var sh: Dictionary = _shocks[i]
		sh["left"] = (sh["left"] as float) - t.arc_redraw_time
		if (sh["left"] as float) <= 0.0:
			_shocks.remove_at(i)
			continue
		var c: Vector3 = sh["at"]
		for j: int in 5:
			_bolt(paths, c + _rand_dir() * 0.05, c + _rand_dir() * _rng.randf_range(0.15, sh["size"] as float), 0.22)
	if _voxel():
		var cells: Array[Dictionary] = []
		for p: Dictionary in paths:
			_voxelize_path(cells, p["pts"] as PackedVector3Array, p["bright"] as float)
		_draw_cubes(_vox_arcs, cells)
		return
	_arc_mesh.clear_surfaces()
	if paths.is_empty():
		return
	var cam: Vector3 = _camera_pos()
	var verts := PackedVector3Array()
	var cols := PackedColorArray()
	for p: Dictionary in paths:
		var pts: PackedVector3Array = p["pts"]
		var b: float = p["bright"]
		# Three layers: a wide faint orange glow, a gold body and a thin white-hot core.
		_ribbon(verts, cols, pts, cam, t.arc_width * 5.0, Color(ORANGE, 0.08 * b))
		_ribbon(verts, cols, pts, cam, t.arc_width * 2.2, Color(GOLD, 0.45 * b))
		_ribbon(verts, cols, pts, cam, t.arc_width, Color(GOLD_PALE, b))
	_emit(_arc_mesh, verts, cols)


const BODY_PARTS: PackedStringArray = ["torso", "torso", "hips", "arm_l", "arm_r", "forearm_l", "forearm_r", "leg_l", "leg_r", "shin_l", "shin_r"]


## A bolt from a to b (with a random brightness, so they flicker), sometimes with a fork
## off its middle. `rough` is how far it strays, as a share of its length.
func _bolt(paths: Array[Dictionary], a: Vector3, b: Vector3, rough: float) -> void:
	var bright: float = _rng.randf_range(0.55, 1.0)
	var main: PackedVector3Array = _fractal(a, b, tuning.arc_detail, rough)
	paths.append({"pts": main, "bright": bright})
	if _rng.randf() < tuning.arc_fork_chance and main.size() > 3:
		var from: Vector3 = main[main.size() / 2]
		var len: float = a.distance_to(b) * 0.5
		var to: Vector3 = from + ((b - a).normalized() + _rand_dir()).normalized() * len
		paths.append({"pts": _fractal(from, to, maxi(tuning.arc_detail - 1, 1), rough), "bright": bright * 0.7})


## Lightning by midpoint displacement: each pass splits every segment and pushes the
## new point sideways by a share of the segment's length, so the line is jagged at
## every scale (big kinks and fine crackle), unlike evenly jittered points.
func _fractal(a: Vector3, b: Vector3, depth: int, rough: float) -> PackedVector3Array:
	var pts := PackedVector3Array([a, b])
	for d: int in depth:
		var next := PackedVector3Array()
		for i: int in pts.size() - 1:
			var p: Vector3 = pts[i]
			var q: Vector3 = pts[i + 1]
			var seg: Vector3 = q - p
			var side: Vector3 = seg.cross(_rand_dir())
			side = side.normalized() if side.length_squared() > 0.000001 else Vector3.UP
			next.append(p)
			next.append((p + q) * 0.5 + side * seg.length() * rough * _rng.randf_range(-1.0, 1.0))
		next.append(pts[pts.size() - 1])
		pts = next
	return pts


## A point on the outside of a body part at angle ang and height y, in that part's
## space (parts hang along -Y from their joint).
func _surface_point(key: String, ang: float, y: float) -> Vector3:
	var r: float = 0.2 if key == "torso" or key == "hips" else 0.09
	return Vector3(cos(ang) * r, y, sin(ang) * r)


## A random height along a body part.
func _part_height(key: String) -> float:
	return _rng.randf_range(-0.05, 0.4) if key == "torso" else -_rng.randf_range(0.0, 0.25)


func _rand_dir() -> Vector3:
	var v := Vector3(_rng.randf_range(-1, 1), _rng.randf_range(-1, 1), _rng.randf_range(-1, 1))
	return v.normalized() if v.length_squared() > 0.0001 else Vector3.UP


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


# --- Voxel look -------------------------------------------------------------------

## The grid cell centre a point falls in. Snapping to one world grid is what makes the
## cubes line up like the voxel models instead of floating at arbitrary spots.
func _snap(p: Vector3, cell: float = 0.0) -> Vector3:
	var s: float = cell if cell > 0.0 else tuning.voxel_size
	return ((p / s).floor() + Vector3(0.5, 0.5, 0.5)) * s


## Steps along a polyline one cell at a time and adds each new cell once: a jagged
## bolt becomes a staircase of cubes, brightest at its start.
func _voxelize_path(cells: Array[Dictionary], pts: PackedVector3Array, bright: float) -> void:
	var last := Vector3(INF, INF, INF)
	var total: int = 0
	for i: int in pts.size() - 1:
		var a: Vector3 = pts[i]
		var b: Vector3 = pts[i + 1]
		var steps: int = maxi(1, int(ceil(a.distance_to(b) / (tuning.voxel_size * 0.5))))
		for s: int in steps + 1:
			var c: Vector3 = _snap(a.lerp(b, float(s) / steps))
			if c.is_equal_approx(last):
				continue
			last = c
			total += 1
			var hot: bool = _rng.randf() < 0.65
			cells.append({"pos": c, "color": (GOLD_PALE if hot else GOLD) * bright, "scale": 1.0 if total < 6 else 0.85})


## Fills a cube set from a list of {pos, color, scale}.
func _draw_cubes(mmi: MultiMeshInstance3D, cells: Array[Dictionary]) -> void:
	var mm: MultiMesh = mmi.multimesh
	var n: int = mini(cells.size(), mm.instance_count)
	for i: int in n:
		var c: Dictionary = cells[i]
		var sc: float = clampf(c["scale"] as float, 0.0, 2.0)
		mm.set_instance_transform(i, Transform3D(Basis().scaled(Vector3.ONE * sc), c["pos"] as Vector3))
		mm.set_instance_color(i, c["color"] as Color)
	mm.visible_instance_count = n


# --- Rings ------------------------------------------------------------------------

## A ripple: lies in the plane whose normal is `basis.y` (Basis() = flat on the ground).
func _spawn_ring(at: Vector3, basis: Basis, from: float, to: float, life: float, alpha: float) -> void:
	var r := {"age": 0.0, "life": life, "from": from, "to": to, "alpha": alpha, "basis": basis.orthonormalized(), "at": at, "node": null}
	if not _voxel():
		var ring := MeshInstance3D.new()
		var q := QuadMesh.new()
		q.size = Vector2(2, 2)  # radius 1, scaled up as it spreads
		ring.mesh = q
		ring.material_override = _add_material(GOLD, _ring_tex, false, tuning.glow_energy)
		ring.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		ring.top_level = true
		# Hidden until _update_rings first places it; otherwise a ring spawned from a
		# timer shows for a frame at the world origin.
		ring.visible = false
		add_child(ring)
		r["node"] = ring
	_rings.append(r)


func _update_rings(delta: float) -> void:
	for i: int in range(_rings.size() - 1, -1, -1):
		var r: Dictionary = _rings[i]
		r["age"] = (r["age"] as float) + delta
		var k: float = (r["age"] as float) / (r["life"] as float)
		var node: MeshInstance3D = r["node"]
		if k >= 1.0:
			if node != null:
				node.queue_free()
			_rings.remove_at(i)
			continue
		var ease_out: float = 1.0 - pow(1.0 - k, 3.0)
		var radius: float = lerpf(r["from"] as float, r["to"] as float, ease_out)
		var a: float = (r["alpha"] as float) * (1.0 - k) * (1.0 - k)
		var b: Basis = r["basis"]
		var at: Vector3 = r["at"]
		var col: Color = GOLD.lerp(ORANGE, k)
		if node != null:
			# The quad lies in its XY plane; turn it so its normal is the ring's axis.
			var flat: Basis = b * Basis(Vector3.RIGHT, -PI * 0.5)
			node.global_transform = Transform3D(flat.scaled(Vector3.ONE * radius), at)
			node.visible = true
			var mat: StandardMaterial3D = node.material_override
			mat.albedo_color = _hdr(Color(col, a), tuning.glow_energy)
		else:
			# A ring of cubes on the grid, with a sparser trailing ring inside it.
			# Ripples use cells twice the bolt size so they read as solid blocks, not dots.
			var cell: float = tuning.voxel_size * 2.0
			var count: int = maxi(8, int(TAU * radius / cell))
			for j: int in count:
				var ang: float = TAU * j / count
				var p: Vector3 = at + (b.x * cos(ang) + b.z * sin(ang)) * radius
				_vox_cells.append({"pos": _snap(p, cell), "color": col, "scale": 2.0 * sqrt(a)})
				if j % 3 == 0:
					var w: Vector3 = at + (b.x * cos(ang) + b.z * sin(ang)) * radius * 0.86
					_vox_cells.append({"pos": _snap(w, cell), "color": ORANGE, "scale": 1.2 * sqrt(a)})


# --- Trail ------------------------------------------------------------------------

func _update_trail(delta: float) -> void:
	var t: HamonFxTuning = tuning
	_trail_mesh.clear_surfaces()
	if _trail_left > 0.0:
		_trail_left -= delta
		_trail_points.push_front({"pos": _fist_pos(_trail_side), "age": 0.0})
	for p: Dictionary in _trail_points:
		p["age"] = (p["age"] as float) + delta
	while not _trail_points.is_empty() and (_trail_points.back()["age"] as float) > t.trail_time:
		_trail_points.pop_back()
	if _trail_points.size() < 2:
		return
	if _voxel():
		# A tapering stream of cubes, big and white at the fist, small and orange behind.
		for i: int in _trail_points.size() - 1:
			var a: Vector3 = _trail_points[i]["pos"]
			var b: Vector3 = _trail_points[i + 1]["pos"]
			var ka: float = 1.0 - (_trail_points[i]["age"] as float) / t.trail_time
			var steps: int = maxi(1, int(ceil(a.distance_to(b) / t.voxel_size)))
			for s: int in steps:
				var p: Vector3 = a.lerp(b, float(s) / steps)
				for off: int in 2:
					var jitter: Vector3 = _rand_dir() * t.voxel_size * 1.2 * off
					_vox_cells.append({"pos": _snap(p + jitter), "color": GOLD_PALE.lerp(ORANGE, 1.0 - ka), "scale": ka * (1.6 if off == 0 else 1.0)})
		return
	var cam: Vector3 = _camera_pos()
	var verts := PackedVector3Array()
	var cols := PackedColorArray()
	for i: int in _trail_points.size() - 1:
		var a: Vector3 = _trail_points[i]["pos"]
		var b: Vector3 = _trail_points[i + 1]["pos"]
		var ka: float = 1.0 - (_trail_points[i]["age"] as float) / t.trail_time
		var kb: float = 1.0 - (_trail_points[i + 1]["age"] as float) / t.trail_time
		var dir: Vector3 = b - a
		if dir.length_squared() < 0.000001:
			continue
		var side_a: Vector3 = dir.cross(cam - a).normalized() * t.trail_width * ka * ka
		var side_b: Vector3 = dir.cross(cam - b).normalized() * t.trail_width * kb * kb
		var ca := Color(GOLD_PALE.lerp(ORANGE, 1.0 - ka), ka * ka)
		var cb := Color(GOLD_PALE.lerp(ORANGE, 1.0 - kb), kb * kb)
		var ea := Color(ca, 0.0)
		var eb := Color(cb, 0.0)
		# Soft edges: centre line full, outer edges clear.
		for v: Array in [[a - side_a, ea], [a, ca], [b, cb], [a - side_a, ea], [b, cb], [b - side_b, eb],
				[a, ca], [a + side_a, ea], [b + side_b, eb], [a, ca], [b + side_b, eb], [b, cb]]:
			verts.append(v[0] as Vector3)
			cols.append(v[1] as Color)
	_emit(_trail_mesh, verts, cols)


# --- Pops, flashes, lights, shockwaves ----------------------------------------------

## A short flare when a stage is reached, so the moment reads.
func _ignite_pop(stage: int) -> void:
	for side: String in ["l", "r"]:
		var at: Vector3 = _fist_pos(side)
		_spawn_flash(at, 0.3 * stage, 0.16)
		_spawn_ring(at, Basis.looking_at(_camera_dir(at), Vector3.UP).rotated(Vector3.RIGHT, PI * 0.5), 0.05, 0.22 * stage, 0.3, 0.9)
	_spawn_light(_part_pos("torso", Vector3.ZERO), 2.0 * stage, 2.5, 0.25)
	if stage == 2:
		_spawn_ring(global_position + Vector3(0, 0.03, 0), Basis(), 0.2, 1.6, 0.6, 0.9)


func _spawn_flash(at: Vector3, size: float, life: float) -> void:
	var q := _billboard(size, Color(GOLD_PALE, 1.0))
	add_child(q)
	q.global_position = at
	var mat: StandardMaterial3D = q.material_override
	var tw := create_tween()
	tw.tween_property(q, "scale", Vector3.ONE * 1.6, life).from(Vector3.ONE * 0.4).set_ease(Tween.EASE_OUT)
	tw.parallel().tween_property(mat, "albedo_color:a", 0.0, life)
	tw.tween_callback(q.queue_free)


## A brief gold light that lights the bodies and ground around a flash, then dies away.
func _spawn_light(at: Vector3, energy: float, range_m: float, life: float) -> void:
	var l := _make_light(range_m)
	add_child(l)
	l.global_position = at
	l.light_energy = energy
	var tw := create_tween()
	tw.tween_property(l, "light_energy", 0.0, life).set_ease(Tween.EASE_OUT).set_trans(Tween.TRANS_QUAD)
	tw.tween_callback(l.queue_free)


func _spawn_shockwave(at: Vector3, radius: float, life: float) -> void:
	var m := MeshInstance3D.new()
	var q := QuadMesh.new()
	q.size = Vector2(2, 2)
	m.mesh = q
	var mat := ShaderMaterial.new()
	mat.shader = _shock_shader
	mat.set_shader_parameter("radius", radius)
	mat.set_shader_parameter("strength", tuning.shockwave_strength)
	# Drawn before the other see-through effects, which would otherwise be hidden by
	# its copy of the screen.
	mat.render_priority = -10
	m.material_override = mat
	m.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	m.top_level = true
	m.extra_cull_margin = radius * 2.0
	add_child(m)
	m.global_position = at
	var tw := create_tween()
	tw.tween_method(func(v: float) -> void: mat.set_shader_parameter("progress", v), 0.0, 1.0, life).set_ease(Tween.EASE_OUT).set_trans(Tween.TRANS_CUBIC)
	tw.tween_callback(m.queue_free)


# --- Construction -----------------------------------------------------------------

func _make_shared() -> void:
	_soft_tex = _radial([0.0, 0.25, 0.6, 1.0], [Color(1, 1, 1, 1), Color(1, 1, 1, 0.75), Color(1, 1, 1, 0.18), Color(1, 1, 1, 0)], 64)
	# A ripple: clear in the middle, a faint wake rising to a bright soft crest, then gone.
	_ring_tex = _radial([0.0, 0.7, 0.9, 0.955, 0.98, 1.0], [Color(1, 1, 1, 0), Color(1, 1, 1, 0), Color(1, 1, 1, 0.12), Color(1, 1, 1, 1), Color(1, 1, 1, 0.25), Color(1, 1, 1, 0)], 256)
	# A four-point diamond spark with a soft rim.
	var img := Image.create(32, 32, false, Image.FORMAT_RGBA8)
	for y: int in 32:
		for x: int in 32:
			var d: float = absf(x - 15.5) / 15.5 + absf(y - 15.5) / 15.5
			var a: float = pow(clampf(1.0 - d, 0.0, 1.0), 0.7)
			img.set_pixel(x, y, Color(1, 1, 1, a))
	_diamond_tex = ImageTexture.create_from_image(img)
	_shock_shader = Shader.new()
	_shock_shader.code = SHOCKWAVE_SHADER


func _make_layers() -> void:
	var t: HamonFxTuning = tuning
	for side: String in ["l", "r"]:
		var core := _billboard(t.fist_core_size, Color(GOLD_PALE, 0.0))
		var halo := _billboard(t.fist_halo_size, Color(ORANGE, 0.0), 1.0)
		var sparks := _make_sparks(t.fist_sparks, 0.45, t.fist_spark_speed, 0.08)
		var light := _make_light(t.fist_light_range)
		for n: Node3D in [halo, core, sparks, light]:
			add_child(n)
		_fists[side] = {"core": core, "halo": halo, "sparks": sparks, "light": light}
	_chest_glow = _billboard(0.7, Color(GOLD, 0.0), 1.2)
	add_child(_chest_glow)
	_chest_light = _make_light(1.6)
	add_child(_chest_light)
	_aura = _billboard(1.4, Color(ORANGE, 0.0), 1.0)
	add_child(_aura)
	# Motes drawn in toward the chest while breathing.
	_motes = CPUParticles3D.new()
	_motes.amount = t.breath_motes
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
	_motes.mesh = _particle_mesh(0.035, _soft_tex, false)
	_motes.emitting = false
	add_child(_motes)
	# Embers rising off the body at full charge.
	_embers = CPUParticles3D.new()
	_embers.amount = t.embers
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
	_embers.mesh = _particle_mesh(0.05, _diamond_tex, false)
	_embers.emitting = false
	add_child(_embers)
	_arc_mat = _add_material(Color.WHITE, null, true, t.glow_energy)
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
	_vox_arcs = _make_cube_set(t.voxel_max_cubes)
	_vox_live = _make_cube_set(t.voxel_max_cubes)


func _make_cube_set(capacity: int) -> MultiMeshInstance3D:
	var mm := MultiMesh.new()
	mm.transform_format = MultiMesh.TRANSFORM_3D
	mm.use_colors = true
	var box := BoxMesh.new()
	box.size = Vector3.ONE * tuning.voxel_size
	box.material = _cube_material()
	mm.mesh = box
	mm.instance_count = capacity
	mm.visible_instance_count = 0
	var mmi := MultiMeshInstance3D.new()
	mmi.multimesh = mm
	mmi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	mmi.top_level = true
	# Cubes go anywhere around the fighter; never cull them by the empty start bounds.
	mmi.custom_aabb = AABB(Vector3(-50, -50, -50), Vector3(100, 100, 100))
	add_child(mmi)
	return mmi


func _make_sparks(amount: int, lifetime: float, speed: float, radius: float) -> CPUParticles3D:
	var p := CPUParticles3D.new()
	p.amount = maxi(amount, 1)
	p.lifetime = lifetime
	p.emission_shape = CPUParticles3D.EMISSION_SHAPE_SPHERE
	p.emission_sphere_radius = radius
	p.direction = Vector3.UP
	p.spread = 180.0
	p.initial_velocity_min = speed * 0.4
	p.initial_velocity_max = speed
	p.scale_amount_min = 0.5
	p.scale_amount_max = 1.2
	var curve := Curve.new()
	curve.add_point(Vector2(0, 1))
	curve.add_point(Vector2(1, 0))
	p.scale_amount_curve = curve
	p.color_ramp = _ramp([Color(GOLD_PALE, 1.0), Color(GOLD, 1.0), Color(ORANGE, 0.0)], [0.0, 0.35, 1.0])
	if _cube_bits():
		# Debris: cubes that keep the grid's orientation and fall.
		p.gravity = Vector3(0, -6.0, 0)
		p.damping_min = 1.0
		p.damping_max = 2.0
		p.mesh = _particle_mesh(tuning.spark_size * 0.45, null, true)
	else:
		# Streaks stretched along their flight, so fast sparks read as motion.
		p.gravity = Vector3(0, -1.5, 0)
		p.damping_min = 2.0
		p.damping_max = 4.0
		p.particle_flag_align_y = true
		p.mesh = _streak_mesh(tuning.spark_size * 0.35, tuning.spark_size * 1.6)
	p.emitting = false
	return p


## A soft quad for particles, or a cube in the voxel look (cube = true).
func _particle_mesh(size: float, tex: Texture2D, cube: bool) -> Mesh:
	if cube or _cube_bits():
		var b := BoxMesh.new()
		b.size = Vector3.ONE * size * 0.6
		b.material = _cube_material()
		return b
	var q := QuadMesh.new()
	q.size = Vector2(size, size)
	var mat := _add_material(Color.WHITE, tex, true, tuning.glow_energy)
	mat.billboard_mode = BaseMaterial3D.BILLBOARD_PARTICLES
	q.material = mat
	return q


## Two crossed quads, long along Y: a streak that reads from any angle once the
## particle's Y is turned along its velocity.
func _streak_mesh(width: float, length: float) -> ArrayMesh:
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
	m.surface_set_material(0, _add_material(Color.WHITE, _soft_tex, true, tuning.glow_energy))
	return m


func _billboard(size: float, color: Color, energy: float = -1.0) -> MeshInstance3D:
	var m := MeshInstance3D.new()
	var q := QuadMesh.new()
	q.size = Vector2(size, size)
	m.mesh = q
	var mat := _add_material(color, _soft_tex, false, tuning.glow_energy if energy < 0.0 else energy)
	mat.billboard_mode = BaseMaterial3D.BILLBOARD_ENABLED
	m.material_override = mat
	m.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	m.top_level = true
	return m


func _make_light(range_m: float) -> OmniLight3D:
	var l := OmniLight3D.new()
	l.light_color = GOLD
	l.omni_range = range_m
	l.omni_attenuation = 1.6
	l.shadow_enabled = false
	l.light_energy = 0.0
	l.top_level = true
	return l


## Unshaded and additive, with the colour pushed past 1.0 by `energy` so it blooms
## through the environment's glow (HDR). Never fogged or shadowed.
static func _add_material(color: Color, tex: Texture2D, vertex_color: bool, energy: float) -> StandardMaterial3D:
	var mat := StandardMaterial3D.new()
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	mat.blend_mode = BaseMaterial3D.BLEND_MODE_ADD
	mat.depth_draw_mode = BaseMaterial3D.DEPTH_DRAW_DISABLED
	mat.cull_mode = BaseMaterial3D.CULL_DISABLED
	mat.disable_fog = true
	mat.albedo_color = _hdr(color, energy)
	mat.vertex_color_use_as_albedo = vertex_color
	if tex != null:
		mat.albedo_texture = tex
	return mat


## Solid glowing cubes for the voxel look: opaque like the voxel models, but unlit and
## bright enough to bloom. They fade by shrinking, the way voxel debris does.
func _cube_material() -> StandardMaterial3D:
	var mat := StandardMaterial3D.new()
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mat.vertex_color_use_as_albedo = true
	mat.disable_fog = true
	mat.albedo_color = _hdr(Color.WHITE, tuning.voxel_energy)
	return mat


static func _hdr(c: Color, energy: float) -> Color:
	return Color(c.r * energy, c.g * energy, c.b * energy, c.a)


static func _radial(offsets: Array[float], colors: Array[Color], size: int) -> GradientTexture2D:
	var tex := GradientTexture2D.new()
	tex.gradient = _ramp(colors, offsets)
	tex.fill = GradientTexture2D.FILL_RADIAL
	tex.fill_from = Vector2(0.5, 0.5)
	tex.fill_to = Vector2(1.0, 0.5)
	tex.width = size
	tex.height = size
	return tex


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


func _camera_pos() -> Vector3:
	var cam: Camera3D = get_viewport().get_camera_3d() if is_inside_tree() else null
	return cam.global_position if cam != null else global_position + Vector3(0, 1.5, 3)


func _camera_dir(from: Vector3) -> Vector3:
	return (_camera_pos() - from).normalized()
