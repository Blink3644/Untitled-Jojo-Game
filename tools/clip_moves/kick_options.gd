extends RefCounted
## Front kick options, for review clips: each is a keyframe track for RigAnimator's kick
## track system (same format as front_kick_keys in data/animation/rig_animation_default.tres,
## right leg, degrees; u 0..1 startup, 1..2 active + follow, 2..3 recovery).
## Built from the CMU mocap front kick (subject 135, take 04), measured frame by frame.
## Film one with
##   tools/clip.sh move=front_kick kick=snap name=front_kick_snap
##   MOVE=front_kick KICK=snap ... tools/motion_study.gd
## The chosen one is copied into front_kick_keys.

const OPTIONS: Dictionary = {
	# A: the real kick, scaled to gut height. Knee rises above the hip, the shin snaps open onto the ball of the foot, then folds back before setting down. Body stays upright.
	"snap": {
		"title": "A  snap kick (mocap)",
		"keys": [
			{"u": 0.0, "pose": {}, "hips": Vector3(0, 0, 0), "heel": 0, "turn": 0},
			{"u": 0.25, "pose": {"arm_l": Vector3(70, 0, -25), "forearm_l": Vector3(108, 0, 0), "arm_r": Vector3(55, 0, 25), "forearm_r": Vector3(110, 0, 0), "leg_r": Vector3(24, 0, 0), "shin_r": Vector3(-85, 0, 0), "hips": Vector3(0, -12, 0), "torso": Vector3(-2, 6, 0), "shin_l": Vector3(-25, 0, 0)}, "hips": Vector3(0, 0.0, -0.03), "heel": 0, "turn": 5},
			{"u": 0.5, "pose": {"arm_l": Vector3(70, 0, -25), "forearm_l": Vector3(108, 0, 0), "arm_r": Vector3(55, 0, 25), "forearm_r": Vector3(110, 0, 0), "leg_r": Vector3(75, 0, 0), "shin_r": Vector3(-110, 0, 0), "foot_r": Vector3(10, 0, 0), "hips": Vector3(0, -4, 0), "torso": Vector3(2, 2, 0), "shin_l": Vector3(-14, 0, 0)}, "hips": Vector3(0, 0.02, -0.06), "heel": 0, "turn": 12},
			{"u": 0.8, "pose": {"arm_l": Vector3(70, 0, -25), "forearm_l": Vector3(108, 0, 0), "arm_r": Vector3(55, 0, 25), "forearm_r": Vector3(110, 0, 0), "leg_r": Vector3(135, 0, 0), "shin_r": Vector3(-135, 0, 0), "foot_r": Vector3(20, 0, 0), "hips": Vector3(0, 6, 0), "torso": Vector3(4, 0, 0), "head": Vector3(-2, 0, 0), "shin_l": Vector3(-6, 0, 0)}, "hips": Vector3(0, 0.04, -0.09), "heel": 0, "turn": 20},
			{"u": 1.0, "pose": {"arm_l": Vector3(70, 0, -25), "forearm_l": Vector3(108, 0, 0), "arm_r": Vector3(28, 0, 22), "forearm_r": Vector3(112, 0, 0), "leg_r": Vector3(100, 0, 0), "shin_r": Vector3(-6, 0, 0), "foot_r": Vector3(40, 0, 0), "hips": Vector3(0, 8, 0), "torso": Vector3(9, 0, 0), "head": Vector3(-6, 0, 0), "leg_l": Vector3(0, 0, 0), "shin_l": Vector3(-4, 0, 0)}, "hips": Vector3(0, 0.04, -0.13), "heel": 0, "turn": 25},
			{"u": 2.0, "pose": {"arm_l": Vector3(70, 0, -25), "forearm_l": Vector3(108, 0, 0), "arm_r": Vector3(28, 0, 22), "forearm_r": Vector3(112, 0, 0), "leg_r": Vector3(102, 0, 0), "shin_r": Vector3(-4, 0, 0), "foot_r": Vector3(42, 0, 0), "hips": Vector3(0, 8, 0), "torso": Vector3(10, 0, 0), "head": Vector3(-6, 0, 0), "shin_l": Vector3(-4, 0, 0)}, "hips": Vector3(0, 0.04, -0.14), "heel": 0, "turn": 25},
			{"u": 2.3, "pose": {"arm_l": Vector3(70, 0, -25), "forearm_l": Vector3(108, 0, 0), "arm_r": Vector3(55, 0, 25), "forearm_r": Vector3(110, 0, 0), "leg_r": Vector3(118, 0, 0), "shin_r": Vector3(-138, 0, 0), "foot_r": Vector3(15, 0, 0), "hips": Vector3(0, 8, 0), "torso": Vector3(5, 0, 0), "head": Vector3(-3, 0, 0), "shin_l": Vector3(-8, 0, 0)}, "hips": Vector3(0, 0.03, -0.11), "heel": 0, "turn": 22},
			{"u": 2.65, "pose": {"arm_l": Vector3(70, 0, -25), "forearm_l": Vector3(108, 0, 0), "arm_r": Vector3(55, 0, 25), "forearm_r": Vector3(110, 0, 0), "leg_r": Vector3(60, 0, 0), "shin_r": Vector3(-95, 0, 0), "hips": Vector3(0, 2, 0), "torso": Vector3(0, 4, 0), "shin_l": Vector3(-18, 0, 0)}, "hips": Vector3(0, 0.0, -0.05), "heel": 0, "turn": 10},
			{"u": 3.0, "pose": {}, "hips": Vector3(0, 0, 0), "heel": 0, "turn": 0},
		],
	},
	# B: knee to the chest, then the whole body shoves forward through a flat sole and holds it, like pushing a door open. Support heel lifts.
	"push": {
		"title": "B  push kick",
		"keys": [
			{"u": 0.0, "pose": {}, "hips": Vector3(0, 0, 0), "heel": 0, "turn": 0},
			{"u": 0.3, "pose": {"arm_l": Vector3(70, 0, -25), "forearm_l": Vector3(108, 0, 0), "arm_r": Vector3(55, 0, 25), "forearm_r": Vector3(110, 0, 0), "leg_r": Vector3(45, 0, 0), "shin_r": Vector3(-100, 0, 0), "hips": Vector3(0, -6, 0), "torso": Vector3(-4, 4, 0), "shin_l": Vector3(-26, 0, 0)}, "hips": Vector3(0, -0.02, 0.02), "heel": 0, "turn": 5},
			{"u": 0.65, "pose": {"arm_l": Vector3(70, 0, -25), "forearm_l": Vector3(108, 0, 0), "arm_r": Vector3(55, 0, 25), "forearm_r": Vector3(110, 0, 0), "leg_r": Vector3(118, 0, 0), "shin_r": Vector3(-145, 0, 0), "foot_r": Vector3(55, 0, 0), "hips": Vector3(0, 2, 0), "torso": Vector3(6, 0, 0), "head": Vector3(-4, 0, 0), "shin_l": Vector3(-16, 0, 0)}, "hips": Vector3(0, 0.02, 0.03), "heel": 0, "turn": 10},
			{"u": 1.0, "pose": {"arm_l": Vector3(75, 0, -30), "forearm_l": Vector3(108, 0, 0), "arm_r": Vector3(-20, 0, 30), "forearm_r": Vector3(60, 0, 0), "leg_r": Vector3(96, 0, 0), "shin_r": Vector3(-4, 0, 0), "foot_r": Vector3(75, 0, 0), "hips": Vector3(-4, 4, 0), "torso": Vector3(16, 0, 0), "head": Vector3(-12, 0, 0), "leg_l": Vector3(-12, 0, 0), "shin_l": Vector3(-2, 0, 0)}, "hips": Vector3(0, 0.05, -0.3), "heel": 0.6, "turn": 15},
			{"u": 2.0, "pose": {"arm_l": Vector3(75, 0, -30), "forearm_l": Vector3(108, 0, 0), "arm_r": Vector3(-20, 0, 30), "forearm_r": Vector3(60, 0, 0), "leg_r": Vector3(98, 0, 0), "shin_r": Vector3(-2, 0, 0), "foot_r": Vector3(78, 0, 0), "hips": Vector3(-4, 4, 0), "torso": Vector3(17, 0, 0), "head": Vector3(-12, 0, 0), "leg_l": Vector3(-14, 0, 0), "shin_l": Vector3(-2, 0, 0)}, "hips": Vector3(0, 0.05, -0.34), "heel": 0.7, "turn": 15},
			{"u": 2.35, "pose": {"arm_l": Vector3(70, 0, -25), "forearm_l": Vector3(108, 0, 0), "arm_r": Vector3(55, 0, 25), "forearm_r": Vector3(110, 0, 0), "leg_r": Vector3(110, 0, 0), "shin_r": Vector3(-135, 0, 0), "foot_r": Vector3(30, 0, 0), "torso": Vector3(8, 0, 0), "head": Vector3(-5, 0, 0), "shin_l": Vector3(-10, 0, 0)}, "hips": Vector3(0, 0.02, -0.22), "heel": 0.2, "turn": 10},
			{"u": 2.7, "pose": {"arm_l": Vector3(70, 0, -25), "forearm_l": Vector3(108, 0, 0), "arm_r": Vector3(55, 0, 25), "forearm_r": Vector3(110, 0, 0), "leg_r": Vector3(45, 0, 0), "shin_r": Vector3(-80, 0, 0), "torso": Vector3(0, 3, 0), "shin_l": Vector3(-22, 0, 0)}, "hips": Vector3(0, -0.01, -0.08), "heel": 0, "turn": 4},
			{"u": 3.0, "pose": {}, "hips": Vector3(0, 0, 0), "heel": 0, "turn": 0},
		],
	},
	# C: the body turns side-on, the knee lifts across, and the sole stamps out with the shoulders turned away and arms thrown for balance.
	"stomp": {
		"title": "C  side-on stomp",
		"keys": [
			{"u": 0.0, "pose": {}, "hips": Vector3(0, 0, 0), "heel": 0, "turn": 0},
			{"u": 0.3, "pose": {"arm_l": Vector3(70, 0, -25), "forearm_l": Vector3(108, 0, 0), "arm_r": Vector3(55, 0, 25), "forearm_r": Vector3(110, 0, 0), "leg_r": Vector3(40, 0, -10), "shin_r": Vector3(-90, 0, 0), "hips": Vector3(0, 25, 0), "torso": Vector3(0, -15, 0), "shin_l": Vector3(-22, 0, 0)}, "hips": Vector3(0, -0.01, -0.02), "heel": 0, "turn": 25},
			{"u": 0.7, "pose": {"arm_l": Vector3(70, 0, -25), "forearm_l": Vector3(108, 0, 0), "arm_r": Vector3(20, 0, 40), "forearm_r": Vector3(90, 0, 0), "leg_r": Vector3(115, 0, -25), "shin_r": Vector3(-140, 0, 0), "foot_r": Vector3(30, 0, 0), "hips": Vector3(0, 50, 0), "torso": Vector3(10, -30, 0), "head": Vector3(-6, -15, 0), "shin_l": Vector3(-12, 0, 0)}, "hips": Vector3(0, 0.02, -0.06), "heel": 0, "turn": 55},
			{"u": 1.0, "pose": {"arm_l": Vector3(60, 0, -45), "forearm_l": Vector3(108, 0, 0), "arm_r": Vector3(-15, 0, 55), "forearm_r": Vector3(30, 0, 0), "leg_r": Vector3(95, 0, -15), "shin_r": Vector3(-4, 0, 0), "foot_r": Vector3(70, 0, 0), "hips": Vector3(0, 55, 0), "torso": Vector3(22, -35, 0), "head": Vector3(-14, -20, 0), "leg_l": Vector3(0, 0, 0), "shin_l": Vector3(-4, 0, 0)}, "hips": Vector3(0, 0.04, -0.14), "heel": 0, "turn": 70},
			{"u": 2.0, "pose": {"arm_l": Vector3(60, 0, -45), "forearm_l": Vector3(108, 0, 0), "arm_r": Vector3(-15, 0, 55), "forearm_r": Vector3(30, 0, 0), "leg_r": Vector3(96, 0, -15), "shin_r": Vector3(-3, 0, 0), "foot_r": Vector3(72, 0, 0), "hips": Vector3(0, 55, 0), "torso": Vector3(23, -35, 0), "head": Vector3(-14, -20, 0), "shin_l": Vector3(-4, 0, 0)}, "hips": Vector3(0, 0.04, -0.15), "heel": 0, "turn": 70},
			{"u": 2.35, "pose": {"arm_l": Vector3(70, 0, -25), "forearm_l": Vector3(108, 0, 0), "arm_r": Vector3(55, 0, 25), "forearm_r": Vector3(110, 0, 0), "leg_r": Vector3(110, 0, -20), "shin_r": Vector3(-135, 0, 0), "foot_r": Vector3(25, 0, 0), "hips": Vector3(0, 40, 0), "torso": Vector3(10, -25, 0), "head": Vector3(-6, -10, 0), "shin_l": Vector3(-10, 0, 0)}, "hips": Vector3(0, 0.02, -0.1), "heel": 0, "turn": 50},
			{"u": 2.7, "pose": {"arm_l": Vector3(70, 0, -25), "forearm_l": Vector3(108, 0, 0), "arm_r": Vector3(55, 0, 25), "forearm_r": Vector3(110, 0, 0), "leg_r": Vector3(45, 0, -5), "shin_r": Vector3(-85, 0, 0), "hips": Vector3(0, 15, 0), "torso": Vector3(0, -6, 0), "shin_l": Vector3(-20, 0, 0)}, "hips": Vector3(0, 0, -0.04), "heel": 0, "turn": 15},
			{"u": 3.0, "pose": {}, "hips": Vector3(0, 0, 0), "heel": 0, "turn": 0},
		],
	},
}


## Puts option `name` on anim (a copy of its tuning). Returns the option, or {} if unknown.
static func apply(anim: RigAnimator, name: String) -> Dictionary:
	var o: Dictionary = OPTIONS.get(name, {})
	if o.is_empty():
		return {}
	var t: RigAnimationTuning = anim.tuning.duplicate()
	t.front_kick_keys = o["keys"]
	anim.tuning = t
	return o
