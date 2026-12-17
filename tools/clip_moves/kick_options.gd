extends RefCounted
## Front kick options, for review clips. Each one is a chamber, a strike and a recoil pose
## (right leg; degrees, same convention as data/animation/rig_animation_default.tres)
## played by RigAnimator's "front_kick" kind on the game's frame data, plus how far the
## hips drive in (kick_body_shift, metres) and the hold at full extension (frames).
## Film one with
##   tools/clip.sh move=front_kick kick=teep name=front_kick_teep
##   MOVE=front_kick KICK=teep ... tools/motion_study.gd
## The chosen one is copied into front_kick_*_pose / kick_body_shift / kick_follow_frames.

const OPTIONS: Dictionary = {
	# A: a Muay Thai teep. The knee comes up to the chest, then the heel drives straight
	# out into the stomach with the hips pushed through behind it and the shoulders back.
	# The leg re-chambers and sets down in front, so the kicker ends a step forward.
	"teep": {
		"title": "A  teep (push kick)",
		"shift": Vector2(0.14, 0.0),
		"follow": 5,
		"chamber": {
			"arm_l": Vector3(70, 0, -20), "forearm_l": Vector3(110, 0, 0),
			"arm_r": Vector3(55, 0, 20), "forearm_r": Vector3(110, 0, 0),
			"head": Vector3(-6, 0, 0), "hips": Vector3(6, -12, 0), "torso": Vector3(14, 8, 0),
			"leg_l": Vector3(4, 0, 0), "shin_l": Vector3(-30, 0, 0),
			"leg_r": Vector3(122, 0, 0), "shin_r": Vector3(-140, 0, 0), "foot_r": Vector3(25, 0, 0),
		},
		"strike": {
			"arm_l": Vector3(60, 0, -20), "forearm_l": Vector3(110, 0, 0),
			"arm_r": Vector3(-30, 0, 18), "forearm_r": Vector3(40, 0, 0),
			"head": Vector3(-22, 0, 0), "hips": Vector3(8, -4, 0), "torso": Vector3(28, 0, 0),
			"leg_l": Vector3(-2, 0, 0), "shin_l": Vector3(-14, 0, 0),
			"leg_r": Vector3(104, 0, 0), "shin_r": Vector3(-4, 0, 0), "foot_r": Vector3(35, 0, 0),
		},
		"recoil": {
			"leg_r": Vector3(110, 0, 0), "shin_r": Vector3(-130, 0, 0), "foot_r": Vector3(15, 0, 0),
			"torso": Vector3(10, 0, 0), "arm_r": Vector3(40, 0, 18), "forearm_r": Vector3(100, 0, 0),
		},
	},
	# B: a snap front kick (karate). Tight, fast chamber with the hands up, the shin whips
	# out from the knee onto the ball of the foot and snaps straight back to the chamber.
	# Upright and balanced; little hip push.
	"snap": {
		"title": "B  snap front kick",
		"shift": Vector2(0.05, 0.0),
		"follow": 2,
		"chamber": {
			"arm_l": Vector3(85, 0, -35), "forearm_l": Vector3(115, 0, 0),
			"arm_r": Vector3(85, 0, 35), "forearm_r": Vector3(115, 0, 0),
			"head": Vector3(-6, 0, 0), "hips": Vector3(4, -8, 0), "torso": Vector3(10, 4, 0),
			"leg_l": Vector3(6, 0, 0), "shin_l": Vector3(-28, 0, 0),
			"leg_r": Vector3(118, 0, 0), "shin_r": Vector3(-145, 0, 0), "foot_r": Vector3(-25, 0, 0),
		},
		"strike": {
			"arm_l": Vector3(85, 0, -35), "forearm_l": Vector3(115, 0, 0),
			"arm_r": Vector3(70, 0, 30), "forearm_r": Vector3(115, 0, 0),
			"head": Vector3(-14, 0, 0), "hips": Vector3(4, -4, 0), "torso": Vector3(18, 0, 0),
			"leg_l": Vector3(2, 0, 0), "shin_l": Vector3(-18, 0, 0),
			"leg_r": Vector3(104, 0, 0), "shin_r": Vector3(-6, 0, 0), "foot_r": Vector3(-30, 0, 0),
		},
		"recoil": {
			"leg_r": Vector3(112, 0, 0), "shin_r": Vector3(-140, 0, 0), "foot_r": Vector3(-20, 0, 0),
		},
	},
	# C: a big JoJo-style stomp into the gut. Leans way back to load, sole of the foot
	# flat into the stomach on a nearly straight leg, arms thrown out for balance, the
	# whole body behind it. Slow to pull back.
	"stomp": {
		"title": "C  heavy stomp kick",
		"shift": Vector2(0.18, -0.02),
		"follow": 6,
		"chamber": {
			"arm_l": Vector3(40, 0, -40), "forearm_l": Vector3(70, 0, 0),
			"arm_r": Vector3(40, 0, 40), "forearm_r": Vector3(70, 0, 0),
			"head": Vector3(-14, 0, 0), "hips": Vector3(8, -10, 0), "torso": Vector3(22, 6, 0),
			"leg_l": Vector3(8, 0, 0), "shin_l": Vector3(-38, 0, 0),
			"leg_r": Vector3(120, 0, 0), "shin_r": Vector3(-130, 0, 0), "foot_r": Vector3(30, 0, 0),
		},
		"strike": {
			"arm_l": Vector3(30, 0, -70), "forearm_l": Vector3(40, 0, 0),
			"arm_r": Vector3(20, 0, 65), "forearm_r": Vector3(40, 0, 0),
			"head": Vector3(-30, 0, 0), "hips": Vector3(12, -2, 0), "torso": Vector3(36, 0, 0),
			"leg_l": Vector3(-4, 0, 0), "shin_l": Vector3(-24, 0, 0),
			"leg_r": Vector3(104, 0, 0), "shin_r": Vector3(-2, 0, 0), "foot_r": Vector3(50, 0, 0),
		},
		"recoil": {
			"leg_r": Vector3(100, 0, 0), "shin_r": Vector3(-115, 0, 0), "foot_r": Vector3(20, 0, 0),
			"torso": Vector3(18, 0, 0),
		},
	},
	# D: a mix of the three. The teep's knee-to-chest chamber and hips driving through,
	# the stomp's deep lean back with the arms opening for balance, and the snap kick's
	# quick pull back to the chamber before the foot comes down.
	"mix": {
		"title": "D  mix (teep + stomp lean + snap recoil)",
		"shift": Vector2(0.15, 0.0),
		"follow": 3,
		"chamber": {
			"arm_l": Vector3(70, 0, -28), "forearm_l": Vector3(105, 0, 0),
			"arm_r": Vector3(55, 0, 28), "forearm_r": Vector3(105, 0, 0),
			"head": Vector3(-10, 0, 0), "hips": Vector3(6, -12, 0), "torso": Vector3(16, 8, 0),
			"leg_l": Vector3(5, 0, 0), "shin_l": Vector3(-32, 0, 0),
			"leg_r": Vector3(122, 0, 0), "shin_r": Vector3(-142, 0, 0), "foot_r": Vector3(25, 0, 0),
		},
		"strike": {
			"arm_l": Vector3(45, 0, -50), "forearm_l": Vector3(75, 0, 0),
			"arm_r": Vector3(0, 0, 45), "forearm_r": Vector3(50, 0, 0),
			"head": Vector3(-26, 0, 0), "hips": Vector3(10, -4, 0), "torso": Vector3(32, 0, 0),
			"leg_l": Vector3(-3, 0, 0), "shin_l": Vector3(-18, 0, 0),
			"leg_r": Vector3(104, 0, 0), "shin_r": Vector3(-3, 0, 0), "foot_r": Vector3(40, 0, 0),
		},
		"recoil": {
			"leg_r": Vector3(112, 0, 0), "shin_r": Vector3(-138, 0, 0), "foot_r": Vector3(15, 0, 0),
			"torso": Vector3(12, 0, 0), "arm_r": Vector3(45, 0, 25), "forearm_r": Vector3(100, 0, 0),
		},
	},
}


## Puts option `name` on `anim` (a copy of its tuning, so nothing else changes). Returns
## the option, or {} if there is none by that name.
static func apply(anim: RigAnimator, name: String) -> Dictionary:
	var o: Dictionary = OPTIONS.get(name, {})
	if o.is_empty():
		return {}
	var t: RigAnimationTuning = anim.tuning.duplicate()
	t.front_kick_chamber_pose = o["chamber"]
	t.front_kick_pose = o["strike"]
	t.front_kick_recoil_pose = o["recoil"]
	t.kick_body_shift = o["shift"]
	t.kick_follow_frames = int(o["follow"])
	anim.tuning = t
	return o
