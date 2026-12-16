extends "res://tools/clip_move.gd"
## Mockup of the grab (collar grab, knee, headbutt) against a blocking defender, ported
## from the grab thread's one-off recorder. Fight frames are 60 per second.
##   tools/clip.sh move=res://tools/clip_moves/grab.gd react=block name=grab
## On branch claude/grab these poses live in data/animation/ and RigAnimator.play_track
## plays them; once that lands, film the game move instead.

# Poses (degrees, same convention as data/animation/rig_animation_default.tres). The lead
# (left) hand grabs, the rear (right) knee drives in, then a headbutt.
const REACH: Dictionary = {
	"hips": Vector3(0, -12, 0), "torso": Vector3(-8, 4, 0), "head": Vector3(-6, 6, 0),
	"arm_l": Vector3(100, 0, 14), "forearm_l": Vector3(8, 0, 0), "hand_l": Vector3(-10, 0, 0),
	"arm_r": Vector3(45, 0, 12), "forearm_r": Vector3(105, 0, 0),
	"leg_l": Vector3(28, 12, -4), "shin_l": Vector3(-26, 0, 0), "leg_r": Vector3(-22, 12, 4), "shin_r": Vector3(-12, 0, 0),
}
const HOLD: Dictionary = {
	"hips": Vector3(0, -10, 0), "torso": Vector3(2, 4, 0), "head": Vector3(-10, 4, 0),
	"arm_l": Vector3(102, 0, 10), "forearm_l": Vector3(14, 0, 0), "hand_l": Vector3(-20, 0, 0),
	"arm_r": Vector3(40, 0, 14), "forearm_r": Vector3(110, 0, 0),
	"leg_l": Vector3(20, 12, -4), "shin_l": Vector3(-22, 0, 0), "leg_r": Vector3(-18, 12, 4), "shin_r": Vector3(-16, 0, 0),
}
const KNEE_UP: Dictionary = {
	"hips": Vector3(0, -6, 0), "torso": Vector3(-4, 2, 0), "head": Vector3(-12, 0, 0),
	"arm_l": Vector3(96, 0, 10), "forearm_l": Vector3(22, 0, 0), "hand_l": Vector3(-20, 0, 0),
	"arm_r": Vector3(20, 0, 22), "forearm_r": Vector3(100, 0, 0),
	"leg_l": Vector3(-4, 8, 0), "shin_l": Vector3(-14, 0, 0), "leg_r": Vector3(40, 6, 0), "shin_r": Vector3(-110, 0, 0),
	"foot_r": Vector3(-20, 0, 0),
}
const KNEE_HIT: Dictionary = {
	"hips": Vector3(-8, -4, 0), "torso": Vector3(6, 2, 0), "head": Vector3(-14, 0, 0),
	"arm_l": Vector3(84, 0, 8), "forearm_l": Vector3(38, 0, 0), "hand_l": Vector3(-25, 0, 0),
	"arm_r": Vector3(-10, 0, 26), "forearm_r": Vector3(95, 0, 0),
	"leg_l": Vector3(-10, 6, 0), "shin_l": Vector3(-8, 0, 0), "leg_r": Vector3(100, 4, 0), "shin_r": Vector3(-120, 0, 0),
	"foot_r": Vector3(-35, 0, 0),
}
# Headbutt finisher: the grip yanks them in as the head cocks back, then snaps into theirs.
const HB_WIND: Dictionary = {
	"hips": Vector3(0, -8, 0), "torso": Vector3(14, 2, 0), "head": Vector3(20, 0, 0),
	"arm_l": Vector3(104, 0, 10), "forearm_l": Vector3(34, 0, 0), "hand_l": Vector3(-20, 0, 0),
	"arm_r": Vector3(10, 0, 24), "forearm_r": Vector3(90, 0, 0),
	"leg_l": Vector3(24, 10, -4), "shin_l": Vector3(-26, 0, 0), "leg_r": Vector3(-20, 10, 4), "shin_r": Vector3(-18, 0, 0),
}
const HB_HIT: Dictionary = {
	"hips": Vector3(-6, -4, 0), "torso": Vector3(-22, 0, 0), "head": Vector3(-30, 0, 0),
	"arm_l": Vector3(84, 0, 10), "forearm_l": Vector3(62, 0, 0), "hand_l": Vector3(-25, 0, 0),
	"arm_r": Vector3(-14, 0, 26), "forearm_r": Vector3(80, 0, 0),
	"leg_l": Vector3(38, 6, -4), "shin_l": Vector3(-36, 0, 0), "leg_r": Vector3(-30, 6, 4), "shin_r": Vector3(-6, 0, 0),
}
const HEADBUTTED: Dictionary = {
	"hips": Vector3(0, 0, 0), "torso": Vector3(18, 0, 0), "head": Vector3(42, 0, 0),
	"arm_l": Vector3(60, 0, 20), "forearm_l": Vector3(50, 0, 0),
	"arm_r": Vector3(30, 0, -50), "forearm_r": Vector3(30, 0, 0),
	"leg_l": Vector3(10, 0, 0), "shin_l": Vector3(-20, 0, 0), "foot_l": Vector3(30, 0, 0),
	"leg_r": Vector3(-6, 0, 0), "shin_r": Vector3(-26, 0, 0), "foot_r": Vector3(34, 0, 0),
}
# Victim poses.
const CAUGHT: Dictionary = {
	"hips": Vector3(0, 0, 0), "torso": Vector3(-6, 0, 0), "head": Vector3(22, 0, 0),
	"arm_l": Vector3(70, 0, 10), "forearm_l": Vector3(70, 0, 0), "hand_l": Vector3(-20, 0, 0),
	"arm_r": Vector3(14, 0, -40), "forearm_r": Vector3(30, 0, 0), "hand_r": Vector3(-10, 0, 0),
	"leg_l": Vector3(8, 0, 0), "shin_l": Vector3(-14, 0, 0), "foot_l": Vector3(30, 0, 0),
	"leg_r": Vector3(-4, 0, 0), "shin_r": Vector3(-22, 0, 0), "foot_r": Vector3(34, 0, 0),
}
const FOLDED: Dictionary = {
	"hips": Vector3(0, 0, 0), "torso": Vector3(-34, 0, 0), "head": Vector3(-18, 0, 0),
	"arm_l": Vector3(70, 0, 10), "forearm_l": Vector3(90, 0, 0),
	"arm_r": Vector3(60, 0, -10), "forearm_r": Vector3(100, 0, 0),
	"leg_l": Vector3(34, 0, 0), "shin_l": Vector3(-50, 0, 0), "foot_l": Vector3(20, 0, 0),
	"leg_r": Vector3(24, 0, 0), "shin_r": Vector3(-60, 0, 0), "foot_r": Vector3(24, 0, 0),
}
const FLUNG: Dictionary = {
	"hips": Vector3(0, 0, 0), "torso": Vector3(24, 0, 0), "head": Vector3(22, 0, 0),
	"arm_l": Vector3(40, 0, -70), "forearm_l": Vector3(30, 0, 0),
	"arm_r": Vector3(40, 0, 70), "forearm_r": Vector3(30, 0, 0),
	"leg_l": Vector3(46, 0, 0), "shin_l": Vector3(-40, 0, 0),
	"leg_r": Vector3(26, 0, 0), "shin_r": Vector3(-60, 0, 0),
}
const LANDED: Dictionary = {
	"hips": Vector3(0, 0, 0), "torso": Vector3(-20, 0, 0), "head": Vector3(-6, 0, 0),
	"arm_l": Vector3(30, 0, -30), "forearm_l": Vector3(40, 0, 0),
	"arm_r": Vector3(40, 0, 30), "forearm_r": Vector3(40, 0, 0),
	"leg_l": Vector3(50, 0, -10), "shin_l": Vector3(-90, 0, 0),
	"leg_r": Vector3(10, 0, 10), "shin_r": Vector3(-60, 0, 0),
}
const BLOCK: Dictionary = {
	"arm_l": Vector3(95, 0, 45), "arm_r": Vector3(95, 0, -45), "forearm_l": Vector3(90, 0, 20), "forearm_r": Vector3(90, 0, -20),
	"hand_l": Vector3(-10, 0, 0), "hand_r": Vector3(-10, 0, 0), "head": Vector3(-8, 0, 0), "torso": Vector3(-7, 8, 0),
}

# [frame, pose, open hands, forward m, up m, pin]. The defender's collar is pinned to the
# thrower's grabbing hand while pin is 1, so the grip lands wherever the two stand.
const A_TRACK: Array = [[0, {}, false, 0.0, 0.0], [8, REACH, true, 0.22, 0.0], [11, REACH, false, 0.22, 0.0],
	[26, HOLD, false, 0.18, 0.0], [34, KNEE_UP, false, 0.18, 0.0], [40, KNEE_HIT, false, 0.2, 0.0], [50, KNEE_HIT, false, 0.2, 0.0],
	[57, HB_WIND, false, 0.18, 0.0], [61, HB_HIT, false, 0.24, 0.0], [68, HB_HIT, false, 0.24, 0.0], [100, {}, false, 0.24, 0.0]]
const B_TRACK: Array = [[0, BLOCK, false, 0.0, 0.0, 0.0], [6, BLOCK, false, 0.0, 0.0, 0.0], [9, CAUGHT, true, 0.0, 0.0, 1.0],
	[34, CAUGHT, true, 0.0, 0.0, 1.0], [40, FOLDED, false, 0.0, 0.0, 1.0], [50, FOLDED, false, 0.0, 0.0, 1.0],
	[57, CAUGHT, false, 0.0, 0.0, 1.0], [61, HEADBUTTED, false, 0.0, 0.0, 1.0], [68, HEADBUTTED, false, 0.0, 0.0, 1.0],
	[72, FLUNG, false, -0.3, 0.3, 0.0], [80, FLUNG, false, -1.0, 0.5, 0.0], [90, FLUNG, false, -1.8, 0.2, 0.0],
	[96, LANDED, false, -2.1, 0.0, 0.0], [112, LANDED, false, -2.3, 0.0, 0.0], [138, {}, false, -2.3, 0.0, 0.0]]

var a_layer: Node
var b_layer: Node
var a_home: Vector3
var b_home: Vector3
var playing: bool = false


func title() -> String:
	return "GRAB"


func length() -> int:
	return 138


func start_gap() -> float:
	return 1.15


func begin() -> void:
	a_layer = clip.pose_layer(true)
	b_layer = clip.pose_layer(false)
	a_home = clip.a_pivot.position
	b_home = clip.b_pivot.position
	b_layer.apply(sample(B_TRACK, 0))


func start() -> void:
	playing = true
	b_layer.pin_hand = clip.a_anim.rig.get("hand_l") as Node3D
	b_layer.pin_forearm = clip.a_anim.rig.get("forearm_l") as Node3D


func tick(f: int) -> void:
	var a: Dictionary = sample(A_TRACK, f)
	var b: Dictionary = sample(B_TRACK, f)
	a_layer.apply(a)
	b_layer.apply(b)
	clip.a_pivot.position = a_home + Vector3(a.forward, a.up, 0)
	# The defender's x is set by the pin while pinned; the track takes over after.
	if b.pin <= 0.0:
		clip.b_pivot.position = b_home + Vector3(-b.forward, b.up, 0)
	match f:
		8:
			clip.hitstop(0.08)
			clip.caption("Caught: lifted by the collar (break window 0.2 s)", 40)
			clip.key("catch")
		36:
			clip.key("knee wind-up")
		40:
			clip.impact(_between_hips(), false)
			clip.caption("Knee to the gut", 30)
			clip.key("knee")
		58:
			clip.key("head cocked back")
		61:
			clip.impact(_between_heads(), true)
			clip.hitstop(0.12)
			clip.caption("Headbutt: launched", 40)
			clip.key("headbutt")
		96:
			clip.key("landed")


func phase(f: int) -> String:
	if not playing:
		return "defender holds block"
	if f < 8:
		return "startup %d/8: lead hand shoots out" % (f + 1)
	if f < 61:
		return "hold"
	return "thrower recovers first"


func _between_heads() -> Vector3:
	var ah: Node3D = clip.a_anim.rig["head"]
	var bh: Node3D = clip.b_anim.rig["head"]
	return (ah.global_position + bh.global_position) * 0.5 + Vector3(0, 0.1, 0)


func _between_hips() -> Vector3:
	return (clip.a_pivot.position + clip.b_pivot.position) * 0.5 + Vector3(0, 1.0, 0)
