extends RefCounted
## Base for a mockup move in tools/clip.gd: a move the game can't play yet, drawn as
## keyframed poses laid over RigAnimator's stance. Extend it, then film it with
##   tools/clip.sh move=res://tools/clip_moves/<name>.gd a=josuke b=dio
## The recorder sets `clip` (tools/clip.gd) before begin(): use clip.a_anim / clip.b_anim,
## clip.a_pivot / clip.b_pivot (feet; attacker on the left facing +X), clip.caption(),
## clip.key() (adds a storyboard panel), clip.hitstop(), clip.impact() and
## clip.pose_layer(attacker) (a PoseLayer below).
## Once a move is in the game (RigAnimator plays it), add it to clip.gd's move list instead.

var clip: Object


## Short name for the title and storyboard.
func title() -> String:
	return "MOCKUP"


## Fight frames from start until the next move may start (or the clip winds down).
func length() -> int:
	return 60


## Distance between the fighters' feet when the clip starts, in metres.
func start_gap() -> float:
	return 1.15


## Once, before the first frame (make pose layers here).
func begin() -> void:
	pass


## When the move starts.
func start() -> void:
	pass


## Every fight frame of the move (not during hitstop). `f` counts from 0.
func tick(_f: int) -> void:
	pass


## The caption under the title while nothing else is shown.
func phase(f: int) -> String:
	return "frame %d" % f


## The pose of a keyframe track at frame `f`. A track is an Array of keys:
## [frame, pose, open_hands, forward_m, up_m, pin, ease] (the last four optional; ease
## "in" on a key makes the move into it speed up all the way, for strikes that land fast). A pose is a
## Dictionary part -> Vector3 degrees (same convention as data/animation/); {} = the
## stance. Between keys every part eases (smoothstep), and a part missing on one side
## fades in or out. Returns {pose, weight, open, forward, up, pin}.
static func sample(track: Array, f: int) -> Dictionary:
	var prev: Array = track[0]
	var next: Array = track[-1]
	for i: int in track.size() - 1:
		if f >= int(track[i][0]) and f < int(track[i + 1][0]):
			prev = track[i]
			next = track[i + 1]
			break
	if f >= int(track[-1][0]):
		prev = track[-1]
		next = track[-1]
	var span: float = maxf(float(next[0]) - float(prev[0]), 1.0)
	var u: float = clampf((f - float(prev[0])) / span, 0.0, 1.0)
	if next.size() > 6 and str(next[6]) == "in":
		u = u * u
	else:
		u = u * u * (3.0 - 2.0 * u)
	var pa: Dictionary = prev[1]
	var pb: Dictionary = next[1]
	var pose: Dictionary = {}
	var weight: Dictionary = {}
	var keys: Dictionary = {}
	for k: String in pa:
		keys[k] = true
	for k: String in pb:
		keys[k] = true
	for k: String in keys:
		var va: Vector3 = pa.get(k, pb.get(k, Vector3.ZERO))
		var vb: Vector3 = pb.get(k, pa.get(k, Vector3.ZERO))
		pose[k] = va.lerp(vb, u)
		weight[k] = lerpf(1.0 if pa.has(k) else 0.0, 1.0 if pb.has(k) else 0.0, u)
	return {
		"pose": pose, "weight": weight, "open": bool(prev[2]) if u < 0.5 else bool(next[2]),
		"forward": lerpf(_at(prev, 3), _at(next, 3), u), "up": lerpf(_at(prev, 4), _at(next, 4), u),
		"pin": lerpf(_at(prev, 5), _at(next, 5), u),
	}


static func _at(k: Array, i: int) -> float:
	return float(k[i]) if k.size() > i else 0.0


## Lays a pose over what RigAnimator drew this frame (it runs after the animator). Can
## also pin this fighter's collar onto the other fighter's hand (`pin` 0..1), by moving
## `pivot`, so a grab always lands wherever the two stand.
class PoseLayer:
	extends Node
	var anim: RigAnimator
	var pivot: Node3D
	var pose: Dictionary = {}
	var weight: Dictionary = {}
	var open: bool = false
	var pin: float = 0.0
	var pin_hand: Node3D
	var pin_forearm: Node3D

	## Takes a sample() result.
	func apply(s: Dictionary) -> void:
		pose = s.pose
		weight = s.weight
		open = s.open
		pin = s.pin

	func _process(_delta: float) -> void:
		if anim == null:
			return
		for key: String in pose:
			if anim.rig.has(key):
				var n: Node3D = anim.rig[key]
				n.rotation_degrees = n.rotation_degrees.lerp(pose[key], float(weight.get(key, 1.0)))
		if open:
			for key: String in ["hand_l", "hand_r"]:
				if anim.rig.has(key):
					var hand: Node3D = anim.rig[key]
					var fist: Node3D = hand.get_node_or_null("Fist") as Node3D
					var mesh: Node3D = hand.get_node_or_null("Mesh") as Node3D
					if fist != null and mesh != null:
						fist.visible = false
						mesh.visible = true
		if pin > 0.0 and pin_hand != null and pivot != null and anim.rig.has("head"):
			var hand_pos: Vector3 = pin_hand.global_position
			var along: Vector3 = (hand_pos - pin_forearm.global_position).normalized() if pin_forearm != null else Vector3.ZERO
			var head: Node3D = anim.rig["head"]
			var fwd: Vector3 = -pivot.global_transform.basis.z
			var collar: Vector3 = head.global_position + fwd * 0.2 - Vector3.UP * 0.1
			pivot.global_position += (hand_pos + along * 0.06 - collar) * pin
