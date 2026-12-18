extends SceneTree
## Side by side: the mocap skeleton a KeyTrack was made from, next to the voxel character
## playing that track, on the same clock. tools/mocap/view.sh runs it and turns the frames
## into the review set (half-speed video and a storyboard, via tools/clip.py).
##   godot --fixed-fps 60 --write-movie out/f.png --script res://tools/mocap/view.gd -- \
##     track=res://data/animation/mocap/front_kick_135_04.tres view=build/mocap/front_kick_135_04.view.json \
##     model=josuke move=front_kick cam=side out=out
## track=  the KeyTrack (.tres) made by tools/mocap/retarget.py
## view=   its .view.json (mocap joints per mocap frame, written next to the track run)
## move=   play it on this move's frame data (data/combat/<move>.tres), as the game would;
##         leave out for the mocap's own timing
## cam=    side (default) | front | three_quarter
## overlay=1 (default) draws the mocap bones thin over the character too, to check the fit.
## Prints a [fit] line: the worst angle between a rig bone and its mocap bone over the clip.
## The character is posed straight from the track (stance, then the keys; no springs or
## foot planting), which is what RigAnimator does for a kick (_kick_exact).

const PRE: int = 12
const POST: int = 18
const BG := Color(0.93, 0.93, 0.95)
const BONE_COLOR := Color(0.95, 0.45, 0.1)
const OVERLAY_COLOR := Color(0.1, 0.35, 0.9)

var args: Dictionary = {}
var track: KeyTrack
var view: Dictionary = {}
var tuning: RigAnimationTuning
var model: CharacterModel
var pivot: Node3D
var skel_root: Node3D
var overlay_root: Node3D
var bones_main: Array = []
var bones_overlay: Array = []
var label: Label
var frame: int = 0
var phases: Vector3i = Vector3i.ZERO  # startup, hold (active + follow), rest of recovery
var total: int = 0
var log_keys: Array = []
var log_phases: Array = []
var rest_hips: Vector3 = Vector3.ZERO
var worst_fit: Dictionary = {}
var times: PackedFloat32Array = []


func _initialize() -> void:
	for a: String in OS.get_cmdline_user_args():
		var kv: PackedStringArray = a.split("=", true, 1)
		if kv.size() == 2:
			args[kv[0]] = kv[1]
	tuning = load(RigAnimator.DEFAULT_TUNING) as RigAnimationTuning
	track = load(args.get("track", "")) as KeyTrack
	if track == null:
		push_error("view.gd: no track= KeyTrack")
		quit(1)
		return
	var f := FileAccess.open(args.get("view", ""), FileAccess.READ)
	if f == null:
		push_error("view.gd: no view= json")
		quit(1)
		return
	view = JSON.parse_string(f.get_as_text())
	for k: Dictionary in track.keys:
		times.append(float(k.get("u", 0.0)))
	_timing()
	_scene()


## Frames per phase, the way RigAnimator._kick_u splits them.
func _timing() -> void:
	var st: int = track.native_frames.x
	var ac: int = track.native_frames.y
	var rc: int = track.native_frames.z
	var follow: int = 0
	if args.has("move"):
		var m: MoveData = load("res://data/combat/%s.tres" % args["move"]) as MoveData
		if m != null:
			st = m.startup
			ac = m.active
			rc = m.recovery
			follow = tuning.kick_follow_frames
	phases = Vector3i(maxi(st, 1), maxi(ac + follow, 1), maxi(rc - follow, 1))
	total = phases.x + phases.y + phases.z


func _u(g: int) -> float:
	var f: float = float(g)
	if f < phases.x:
		return f / phases.x
	if f < phases.x + phases.y:
		return 1.0 + (f - phases.x) / phases.y
	return minf(2.0 + (f - phases.x - phases.y) / phases.z, 3.0)


func _scene() -> void:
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
	var floor_mesh := MeshInstance3D.new()
	var pm := PlaneMesh.new()
	pm.size = Vector2(12, 4)
	floor_mesh.mesh = pm
	var fm := StandardMaterial3D.new()
	fm.albedo_color = Color(0.82, 0.82, 0.86)
	floor_mesh.material_override = fm
	w.add_child(floor_mesh)
	pivot = Node3D.new()
	w.add_child(pivot)
	model = CharacterModel.new()
	model.model_id = args.get("model", "josuke")
	pivot.add_child(model)
	# The mocap figure stands beside the character: behind it along the rig's Z, which a
	# side view shows as screen distance.
	skel_root = Node3D.new()
	pivot.add_child(skel_root)
	overlay_root = Node3D.new()
	pivot.add_child(overlay_root)
	var cam := Camera3D.new()
	cam.projection = Camera3D.PROJECTION_ORTHOGONAL
	w.add_child(cam)
	var mode: String = args.get("cam", "side")
	# The character faces +X in the world, the camera looks along +Z: it faces screen-left
	# in a Godot side view, so turn it to face screen-right like the motion study does.
	pivot.rotation.y = -PI * 0.5
	if mode == "front":
		pivot.rotation.y = PI
		skel_root.position = Vector3(1.4, 0, 0)
		cam.size = 2.9
		cam.position = Vector3(0.7, 1.0, -6.0)
	elif mode == "three_quarter":
		pivot.rotation.y = -PI * 0.75
		skel_root.position = Vector3(0, 0, 1.7)
		cam.size = 3.2
		cam.position = Vector3(0.6, 1.1, -6.0)
	else:
		skel_root.position = Vector3(0, 0, 1.9)
		cam.size = 3.4
		cam.position = Vector3(-0.9, 1.05, -6.0)
	cam.look_at_from_position(cam.position, cam.position + Vector3(0, 0, 1), Vector3.UP)
	cam.current = true
	var mat := StandardMaterial3D.new()
	mat.albedo_color = BONE_COLOR
	var omat := StandardMaterial3D.new()
	omat.albedo_color = OVERLAY_COLOR
	omat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	omat.no_depth_test = true
	omat.render_priority = 10
	for b: Array in view["bones"]:
		bones_main.append(_bone_mesh(skel_root, mat, 0.028))
		if args.get("overlay", "1") == "1":
			bones_overlay.append(_bone_mesh(overlay_root, omat, 0.008))
	var layer := CanvasLayer.new()
	root.add_child(layer)
	label = Label.new()
	label.position = Vector2(24, 16)
	label.add_theme_font_size_override("font_size", 26)
	label.add_theme_color_override("font_color", Color(0.15, 0.12, 0.2))
	layer.add_child(label)
	var cap := Label.new()
	cap.position = Vector2(24, 660)
	cap.add_theme_font_size_override("font_size", 18)
	cap.add_theme_color_override("font_color", Color(0.3, 0.28, 0.35))
	cap.text = "orange: CMU mocap %s   |   voxel rig playing the key track%s   |   %s" % [
		track.source, " (blue: mocap bones over it)" if args.get("overlay", "1") == "1" else "",
		("on %s frame data" % args["move"]) if args.has("move") else "mocap's own timing"]
	layer.add_child(cap)


func _bone_mesh(parent: Node3D, mat: Material, r: float) -> MeshInstance3D:
	var m := MeshInstance3D.new()
	var c := CylinderMesh.new()
	c.top_radius = r
	c.bottom_radius = r
	c.height = 1.0
	c.radial_segments = 8
	c.rings = 1
	m.mesh = c
	m.material_override = mat
	parent.add_child(m)
	return m


func _process(_delta: float) -> bool:
	if frame == 0:
		if model.parts.is_empty():
			push_error("view.gd: model '%s' has no parts (needs the character pack)" % model.model_id)
			quit(1)
			return true
		rest_hips = (model.parts["Hips"] as Node3D).position
	var g: int = clampi(frame - PRE, 0, total)
	var u: float = _u(g)
	_pose(u)
	_skeleton(u)
	# Fit is checked only where the keys are mocap (the first and last keys may be the
	# game stance, which the mocap is not).
	if times.size() > 2 and u >= times[1] and u <= times[times.size() - 2]:
		_fit(u)
	var phase: String = "stance"
	if frame >= PRE and frame < PRE + total:
		phase = "startup" if g < phases.x else ("active" if g < phases.x + phases.y else "recovery")
	elif frame >= PRE + total:
		phase = "recovered"
	log_phases.append(phase)
	label.text = "%s   frame %d   u %.2f   %s" % [track.resource_path.get_file().get_basename(), g, u, phase]
	var marks: Dictionary = {PRE: "start", PRE + phases.x / 2: "wind-up", PRE + phases.x: "contact",
		PRE + phases.x + phases.y: "end of active", PRE + phases.x + phases.y + phases.z / 2: "recovery",
		PRE + total: "back to stance"}
	if marks.has(frame):
		log_keys.append({"frame": frame, "label": marks[frame]})
	frame += 1
	if frame >= PRE + total + POST:
		_finish()
		return true
	return false


## Stance, then the track (RigAnimator._apply_kick_keys without the springs).
func _pose(u: float) -> void:
	var pose: Dictionary = tuning.stance_pose.duplicate()
	var parts: Dictionary = {}
	for k: Dictionary in track.keys:
		for key: String in k.get("pose", {}):
			parts[key] = true
	var base: Dictionary = pose.duplicate()
	for key: String in parts:
		var vals: Array = []
		for k: Dictionary in track.keys:
			vals.append((k.get("pose", {}) as Dictionary).get(key, base.get(key, Vector3.ZERO)))
		pose[key] = RigAnimator._track_curve(times, vals, u)
	var hv: Array = []
	for k: Dictionary in track.keys:
		hv.append(k.get("hips", Vector3.ZERO))
	var hips_off: Vector3 = RigAnimator._track_curve(times, hv, u) + Vector3(0, -tuning.stance_drop, 0)
	for key: String in CharacterModel.PART_NODES:
		var n: Node3D = model.parts.get(CharacterModel.PART_NODES[key], null)
		if n != null and pose.has(key):
			n.rotation_degrees = pose[key]
	var hips: Node3D = model.parts.get("Hips", null)
	if hips != null:
		hips.position = rest_hips + hips_off


func _sample(name: String, u: float) -> Vector3:
	var us: Array = view["u"]
	var pts: Array = view["points"][name]
	var i: int = 0
	while i < us.size() - 2 and float(us[i + 1]) <= u:
		i += 1
	var span: float = maxf(float(us[i + 1]) - float(us[i]), 0.0001)
	var t: float = clampf((u - float(us[i])) / span, 0.0, 1.0)
	var a: Array = pts[i]
	var b: Array = pts[i + 1]
	return Vector3(a[0], a[1], a[2]).lerp(Vector3(b[0], b[1], b[2]), t)


func _skeleton(u: float) -> void:
	var bones: Array = view["bones"]
	for i: int in bones.size():
		var a: Vector3 = _sample(bones[i][0], u)
		var b: Vector3 = _sample(bones[i][1], u)
		_place(bones_main[i], a, b)
		if not bones_overlay.is_empty():
			_place(bones_overlay[i], a, b)
	# The overlay hangs from the rig's hips, which travel less than the mocap's (the
	# track keeps only part of the hip travel, retarget.py --travel).
	var hips: Node3D = model.parts.get("Hips", null)
	if hips != null:
		overlay_root.position = hips.position - _sample("Hips", u)


func _place(m: MeshInstance3D, a: Vector3, b: Vector3) -> void:
	var d: Vector3 = b - a
	var l: float = d.length()
	if l < 0.0001:
		m.visible = false
		return
	m.visible = true
	var y: Vector3 = d / l
	var x: Vector3 = y.cross(Vector3.FORWARD if absf(y.z) < 0.9 else Vector3.RIGHT).normalized()
	var z: Vector3 = x.cross(y)
	m.transform = Transform3D(Basis(x, y * l, z), (a + b) * 0.5)


## Worst angle per part between the rig bone (pivot to child pivot, as posed) and the
## mocap bone it was aimed at.
func _fit(u: float) -> void:
	var fit: Dictionary = view.get("fit", {})
	for part: String in fit:
		var child: String = {"leg": "shin", "shin": "foot", "arm": "forearm", "forearm": "hand"}.get(part.left(-2), "")
		var a_node: Node3D = model.parts.get(CharacterModel.PART_NODES.get(part, ""), null)
		var b_node: Node3D = null
		if part == "torso":
			b_node = model.parts.get("Head", null)
		elif child != "":
			b_node = model.parts.get(CharacterModel.PART_NODES.get(child + part.right(2), ""), null)
		if a_node == null or b_node == null:
			continue
		var rig_dir: Vector3 = (pivot.global_transform.affine_inverse() * b_node.global_position - pivot.global_transform.affine_inverse() * a_node.global_position).normalized()
		var j: Array = fit[part]
		var moc_dir: Vector3 = (_sample(j[1], u) - _sample(j[0], u)).normalized()
		var ang: float = rad_to_deg(rig_dir.angle_to(moc_dir))
		if ang > float(worst_fit.get(part, [0.0])[0]):
			worst_fit[part] = [ang, u]


func _finish() -> void:
	var tracked: PackedStringArray = track.parts
	var parts: Array = []
	for part: String in worst_fit:
		if part in tracked:
			parts.append("%s %.1f" % [part, worst_fit[part][0]])
	print("[fit] worst bone angle vs mocap (degrees, between keys too): ", ", ".join(parts))
	var out: String = args.get("out", "")
	if out != "":
		var data: Dictionary = {"title": "%s  (mocap %s vs voxel rig)" % [track.resource_path.get_file().get_basename(), track.source],
			"frames": frame, "keys": log_keys, "phases": log_phases}
		var f := FileAccess.open(out.path_join("clip.json"), FileAccess.WRITE)
		f.store_string(JSON.stringify(data))
