extends RefCounted
## Punch options for the barrage finisher, for review clips. Each one is a wind-up and a
## strike pose (right hand, degrees, same convention as data/animation/
## rig_animation_default.tres) played by RigAnimator's "finisher" kind on the game's frame
## data, plus the step in (MoveData.lunge, metres). Film one with
##   tools/clip.sh move=barrage,barrage_finisher finisher=cross name=finisher_cross
##   MOVE=barrage_finisher FINISHER=cross ... tools/motion_study.gd
## The chosen one is copied into finisher_pose / finisher_chamber_pose (and the lunge into
## data/combat/barrage_finisher.tres).

const OPTIONS: Dictionary = {
	# A: the dash jab's long straight off a jab wind-up (the first version).
	"lunge": {
		"title": "A  lunge straight",
		"lunge": 0.4,
		"chamber": {
			"arm_r": Vector3(30, 0, 15), "forearm_r": Vector3(130, 0, 0),
			"hips": Vector3(0, -28, 0), "torso": Vector3(-6, -5, 0),
		},
		"strike": {
			"arm_l": Vector3(30, 0, -12), "arm_r": Vector3(92, 0, -6),
			"forearm_l": Vector3(130, 0, 0), "forearm_r": Vector3(0, 0, 0), "hand_r": Vector3(0, 0, 0),
			"head": Vector3(-10, -18, 0), "hips": Vector3(0, 12, 0),
			"leg_l": Vector3(38, -15, 0), "leg_r": Vector3(-38, -15, 0), "shin_l": Vector3(-20, 0, 0),
			"torso": Vector3(-24, 8, 0),
		},
	},
	# B: a boxer's cross. The fist pulls back by the ribs as the shoulders turn away, then
	# the hips and shoulders whip round and the lead hand snaps back to the chin.
	"cross": {
		"title": "B  cross",
		"lunge": 0.4,
		"chamber": {
			"arm_l": Vector3(85, 0, -5), "forearm_l": Vector3(70, 0, 0),
			"arm_r": Vector3(-20, 0, 20), "forearm_r": Vector3(140, 0, 0),
			"head": Vector3(-6, 18, 0), "hips": Vector3(0, -34, 0), "torso": Vector3(4, -24, 0),
			"leg_l": Vector3(22, 0, -8), "leg_r": Vector3(-16, 0, 8),
			"shin_l": Vector3(-34, 0, 0), "shin_r": Vector3(-36, 0, 0),
		},
		"strike": {
			"arm_l": Vector3(50, 0, 30), "forearm_l": Vector3(130, 0, 0),
			"arm_r": Vector3(90, 0, -12), "forearm_r": Vector3(0, 0, 0), "hand_r": Vector3(0, 0, 0),
			"head": Vector3(-10, -22, -6), "hips": Vector3(0, 24, 0), "torso": Vector3(-16, 20, 6),
			"leg_l": Vector3(30, -18, 0), "leg_r": Vector3(-30, -22, 0),
			"shin_l": Vector3(-28, 0, 0), "shin_r": Vector3(-4, 0, 0),
		},
	},
	# C (in the game, picked 2026-12-17): a drive-through. Sinks low and leans back to
	# load, then throws the whole body in on a deep front knee, chest over the fist, with a bigger step.
	"drive": {
		"title": "C  drive-through",
		"lunge": 0.8,
		"chamber": {
			"arm_l": Vector3(60, 0, -10), "forearm_l": Vector3(100, 0, 0),
			"arm_r": Vector3(-25, 0, 25), "forearm_r": Vector3(140, 0, 0),
			"head": Vector3(-8, 14, 0), "hips": Vector3(0, -26, 0), "torso": Vector3(12, -14, 0),
			"leg_l": Vector3(34, 0, -8), "leg_r": Vector3(-8, 0, 8),
			"shin_l": Vector3(-52, 0, 0), "shin_r": Vector3(-50, 0, 0),
		},
		"strike": {
			"arm_l": Vector3(10, 0, -20), "forearm_l": Vector3(120, 0, 0),
			"arm_r": Vector3(100, 0, -6), "forearm_r": Vector3(0, 0, 0), "hand_r": Vector3(0, 0, 0),
			"head": Vector3(-22, -12, 0), "hips": Vector3(0, 14, 0), "torso": Vector3(-36, 10, 0),
			"leg_l": Vector3(52, -12, 0), "leg_r": Vector3(-46, -12, 0),
			"shin_l": Vector3(-48, 0, 0), "shin_r": Vector3(-4, 0, 0),
		},
	},
	# D: both fists at once. Both hands pull back to the hips, then drive out together,
	# square to the target (the hip twist of a one-hand punch is left out).
	"double": {
		"title": "D  double-fist straight",
		"lunge": 0.5,
		"chamber": {
			"arm_l": Vector3(-20, 0, -25), "forearm_l": Vector3(140, 0, 0),
			"arm_r": Vector3(-20, 0, 25), "forearm_r": Vector3(140, 0, 0),
			"head": Vector3(-4, 0, 0), "hips": Vector3(0, -6, 0), "torso": Vector3(10, -4, 0),
			"leg_l": Vector3(26, 6, -6), "leg_r": Vector3(-12, 6, 6),
			"shin_l": Vector3(-40, 0, 0), "shin_r": Vector3(-36, 0, 0),
		},
		"strike": {
			"arm_l": Vector3(88, 0, 8), "forearm_l": Vector3(0, 0, 0), "hand_l": Vector3(0, 0, 0),
			"arm_r": Vector3(88, 0, -8), "forearm_r": Vector3(0, 0, 0), "hand_r": Vector3(0, 0, 0),
			"head": Vector3(-14, 0, 0), "hips": Vector3(0, 0, 0), "torso": Vector3(-26, 0, 0),
			"leg_l": Vector3(42, -6, 0), "leg_r": Vector3(-38, -6, 0),
			"shin_l": Vector3(-30, 0, 0), "shin_r": Vector3(-4, 0, 0),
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
	t.finisher_chamber_pose = o["chamber"]
	t.finisher_pose = o["strike"]
	anim.tuning = t
	return o
