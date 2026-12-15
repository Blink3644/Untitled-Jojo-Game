class_name FrameRecorder
extends Node
## Dev tool: saves what this window shows as numbered JPGs while the game runs in
## real time, so a networked fight (host + client, each at its own pace) can be turned
## into a video. Movie Maker can't do this: it runs the game off real time, which
## breaks the timing with the other instance.
##
## Command line (after "--"): --record=DIR [--record-delay=S] [--record-seconds=S]
## Encode afterwards, e.g.: ffmpeg -framerate 30 -i DIR/f%05d.jpg -pix_fmt yuv420p out.mp4

const FPS: float = 30.0

var out_dir: String = ""
var delay: float = 3.0
var seconds: float = 30.0

var _elapsed: float = 0.0
var _next_shot: float = 0.0
var _count: int = 0
var _tasks: Array[int] = []


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	DirAccess.make_dir_recursive_absolute(out_dir)
	print("[record] saving frames to %s from %.1f s for %.1f s" % [out_dir, delay, seconds])


func _process(delta: float) -> void:
	_elapsed += delta
	if _elapsed < delay:
		return
	var t: float = _elapsed - delay
	if t > seconds:
		_finish()
		return
	# Sample at a steady 30 a second whatever the render rate; a slow frame repeats
	# the last image so the video keeps real-time pacing.
	if _next_shot > t:
		return
	var img: Image = get_viewport().get_texture().get_image()
	if img == null or img.is_empty():
		return
	while _next_shot <= t:
		_next_shot += 1.0 / FPS
		var path: String = out_dir.path_join("f%05d.jpg" % _count)
		_count += 1
		# A lambda holds a real reference to the image; a bound method would not, and
		# the image could be freed before the worker saves it.
		_tasks.append(WorkerThreadPool.add_task(func() -> void: img.save_jpg(path, 0.92)))


func _finish() -> void:
	set_process(false)
	for id: int in _tasks:
		WorkerThreadPool.wait_for_task_completion(id)
	print("[record] saved %d frames" % _count)
	get_tree().quit()
