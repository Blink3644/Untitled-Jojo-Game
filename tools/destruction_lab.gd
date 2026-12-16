extends SceneTree
## Destruction lab: loads a map, has a stand-in fighter barrage and then heavy-hit its
## breakable column on a fixed schedule (the same calls the host makes in a fight),
## and reports performance. With --record it also writes frames for a clip.
##
## Clip (cloud or Linux), one command:  tools/destruction_lab.sh [out_dir]
## Perf on a real GPU (Windows):         Godot.exe --path . --script res://tools/destruction_lab.gd -- --out=lab
##
## Args: --map=res://... (default the mansion), --out=dir, --record (write frames),
##       --seconds=9, --shot=lab (camera from the map's shots(); default below),
##       --fighter=dio (model from user://characters, skipped if missing).
## Writes <out>/perf.json: frame times (avg / p95 / max ms), the slowest break call,
## peak debris cubes, draw calls, chunk counts.

const DEFAULT_SHOT: Dictionary = {"pos": Vector3(3.6, 2.3, 7.4), "look": Vector3(8.6, 1.7, 2.2), "fov": 60.0}

var _args: Dictionary = {}
var _map: Node3D
var _breakable: Breakable
var _cam: Camera3D
var _anim: RigAnimator
var _out: String = "user://destruction_lab"
var _record: bool = false
var _seconds: float = 9.0
var _t: float = 0.0
var _frame: int = 0
var _schedule: Array = []     # [time, centre, radius, amount, push]
var _frame_ms: PackedFloat32Array = []
var _break_ms: float = 0.0
var _peak_debris: int = 0
var _peak_draws: int = 0
var _breaks: int = 0
var _label: Label


func _initialize() -> void:
	for a: String in OS.get_cmdline_user_args():
		if a.begins_with("--"):
			var kv := a.substr(2).split("=", true, 1)
			_args[kv[0]] = kv[1] if kv.size() > 1 else "1"
	_out = _args.get("out", _out)
	_record = _args.has("record")
	_seconds = float(_args.get("seconds", "9"))
	DirAccess.make_dir_recursive_absolute(_out.path_join("frames"))
	var map_path: String = _args.get("map", "res://scripts/map/mansion_hall.gd")
	var res: Resource = load(map_path)
	_map = (res as PackedScene).instantiate() if res is PackedScene else (res as GDScript).new()
	root.add_child(_map)
	_setup.call_deferred()


func _setup() -> void:
	var list: Array = _map.call("breakables")
	_breakable = list[0]
	_cam = Camera3D.new()
	root.add_child(_cam)
	_cam.current = true
	var shot: Dictionary = DEFAULT_SHOT
	if _args.has("shot"):
		shot = (_map.call("shots") as Dictionary).get(_args["shot"], DEFAULT_SHOT)
	_cam.fov = shot.get("fov", 60.0)
	_cam.look_at_from_position(shot["pos"], shot["look"], Vector3.UP)
	_add_fighter(String(_args.get("fighter", "dio")))
	_build_schedule()
	var layer := CanvasLayer.new()
	root.add_child(layer)
	_label = Label.new()
	_label.position = Vector2(20, 16)
	_label.add_theme_font_size_override("font_size", 22)
	_label.add_theme_color_override("font_outline_color", Color.BLACK)
	_label.add_theme_constant_override("outline_size", 6)
	layer.add_child(_label)


## A barrage into the column's lower half, then two heavies: the column gives way,
## its top topples, and the gallery bay it held folds down.
func _build_schedule() -> void:
	var col := _breakable.global_transform * Vector3(9.4, 0, 2.5)
	var push := Vector3(-1, 0, 0.3).normalized()   # fighter stands under the gallery, hits toward the hall
	var t: float = 1.0
	for i: int in 8:
		var y: float = 1.0 + (i % 3) * 0.25
		_schedule.append([t, col + Vector3(0.45, y, (i % 2) * 0.2 - 0.1), 0.55, 9.0 * 1.5, push])
		t += 0.1
	_schedule.append([3.0, col + Vector3(0.45, 1.15, 0), 0.75, 30.0 * 1.5, push])
	_schedule.append([3.7, col + Vector3(0.45, 1.15, 0), 0.75, 30.0 * 1.5, push])


func _add_fighter(model_id: String) -> void:
	if not FileAccess.file_exists("user://characters/%s.vox" % model_id):
		return
	var pivot := Node3D.new()
	root.add_child(pivot)
	pivot.global_position = _breakable.global_transform * Vector3(10.6, 0, 2.2)
	pivot.rotation.y = PI * 0.5   # faces -X, toward the column and the hall
	var model := CharacterModel.new()
	model.model_id = model_id
	pivot.add_child(model)
	_anim = RigAnimator.new()
	model.add_child(_anim)


func _process(delta: float) -> bool:
	if _label == null:
		return false
	_t += delta
	_frame += 1
	if _frame > 2:
		_frame_ms.append(delta * 1000.0)
	if _anim:
		if _t >= 0.9 and _t - delta < 0.9:
			_anim.start_barrage()
		if _t >= 2.5 and _t - delta < 2.5:
			_anim.stop_barrage()
		for heavy_t: float in [2.8, 3.5]:
			if _t >= heavy_t and _t - delta < heavy_t:
				_anim.play_punch("r", true)
	while not _schedule.is_empty() and float(_schedule[0][0]) <= _t:
		var h: Array = _schedule.pop_front()
		var t0: int = Time.get_ticks_usec()
		var ids := _breakable.damage_sphere(h[1], h[2], h[3])
		if not ids.is_empty():
			_breakable.apply_breaks(ids, h[4])
			_breaks += ids.size()
		_break_ms = maxf(_break_ms, (Time.get_ticks_usec() - t0) / 1000.0)
	var debris: int = 0
	for c: Node in _breakable.get_children():
		if c is MultiMeshInstance3D:
			debris += (c as MultiMeshInstance3D).multimesh.instance_count
	_peak_debris = maxi(_peak_debris, debris)
	_peak_draws = maxi(_peak_draws, int(RenderingServer.get_rendering_info(RenderingServer.RENDERING_INFO_TOTAL_DRAW_CALLS_IN_FRAME)))
	_label.text = "t %.2f s   frame %.1f ms   chunks broken %d   debris cubes %d" % [_t, delta * 1000.0, _breaks, debris]
	if _record:
		_save_frame.call_deferred()
	if _t >= _seconds:
		_finish()
		return true
	return false


func _save_frame() -> void:
	await RenderingServer.frame_post_draw
	var img := root.get_viewport().get_texture().get_image()
	img.save_jpg(_out.path_join("frames/f%05d.jpg" % _frame), 0.9)


func _finish() -> void:
	var sorted := _frame_ms.duplicate()
	sorted.sort()
	var n: int = sorted.size()
	var sum: float = 0.0
	for v: float in sorted:
		sum += v
	var report := {
		"frames": n,
		"frame_ms_avg": snappedf(sum / maxf(n, 1), 0.01),
		"frame_ms_p95": snappedf(sorted[int(n * 0.95)] if n > 0 else 0.0, 0.01),
		"frame_ms_max": snappedf(sorted[n - 1] if n > 0 else 0.0, 0.01),
		"slowest_break_call_ms": snappedf(_break_ms, 0.01),
		"chunks_total": _breakable.chunk_count(),
		"chunks_broken": _breaks,
		"peak_debris_cubes": _peak_debris,
		"peak_draw_calls": _peak_draws,
		"recording": _record,
		"renderer": RenderingServer.get_video_adapter_name(),
	}
	var f := FileAccess.open(_out.path_join("perf.json"), FileAccess.WRITE)
	f.store_string(JSON.stringify(report, "  "))
	print("[lab] ", JSON.stringify(report))
	quit()
