extends "res://tools/clip_move.gd"
## Mockups of ways Donut can end (how the victim comes off the arm), for Carsen to pick
## from. The impale is the game's own (poses from data/animation/rig_animation_default.tres,
## hole and blood from CharacterModel and HitFx); the endings are keyframed here, with
## their timing taken from CMU motion capture (mocap.cs.cmu.edu, see
## /mnt/project-files/mocap/README.md):
##   kick   front push kick off the fist, 135_04 (chamber, then the knee opens fast)
##   sling  swing the body round and let it fly off the arm, 111_33 (sidearm throw)
##   slam   lift them overhead on the arm and smash them down off it, 113_24 (overhand throw)
##   rip    the game's current ending: the fist is torn back out and the rip flings them
## Pick one with ending= (default kick):
##   tools/clip.sh move=res://tools/clip_moves/donut_end.gd ending=sling name=donut_sling

const T: RigAnimationTuning = preload("res://data/animation/rig_animation_default.tres")
const COMBAT: CombatTuning = preload("res://data/combat/combat_tuning.tres")

## Hold frames: the impale lands on CATCH, the ending starts on END.
const CATCH: int = 8
const END: int = 30
const GRAVITY: float = 16.0
## Wrist past the middle of the hole while hanging (the game uses impale_fist_out, 0.2):
## less puts the body farther out along the arm, away from the attacker.
const FIST_OUT: float = 0.12
## Where the hole ends up as the body slides off the end of the fist (past the knuckles).
const FIST_CLEAR: float = -0.2
## Impact tryout (Elijah, 2026-12-18), three labelled changes in one render:
## 1 a longer freeze on the impale (the game's donut_impale.hitstop is 0.28),
## 2 a big camera shake (the game shakes the attacker's camera 0.1 + hitstop),
## 3 the body knocked back along the arm by the blow, then settling onto the fist.
const IMPACT_HOLD: float = 0.5
const IMPACT_SHAKE: float = 0.7
const KNOCK: float = 0.2
const KNOCK_PEAK: float = 3.0
## Springs that make the victim's limbs lag, overshoot and settle (per part, degrees).
const LIMB_K: float = 70.0
const LIMB_DAMP: float = 7.0
const LIMB_K_GROUND: float = 140.0
const LIMB_DAMP_GROUND: float = 13.0

var ending: String = "kick"
var a_layer: Node
var b_layer: Node
var pin_node: Node
var a_home: Vector3
var b_home: Vector3
var playing: bool = false
var f_now: int = -1
## The victim: pinned to the fist, then flying, then lying.
var pinned: bool = false
var released: bool = false
var landed: bool = false
var b_vel: Vector3 = Vector3.ZERO
var b_prev: Vector3 = Vector3.ZERO
var full_tilt: bool = false
## Body turn onto its back (radians) and its speed, sprung so the fall rolls and settles.
var roll: float = 0.0
var roll_vel: float = 0.0
var bounced: bool = false
## Victim limb springs: part -> current degrees / degrees per second.
var limb: Dictionary = {}
var limb_vel: Dictionary = {}
## The forearm direction last frame (for taking the slide's own speed out at release).
var last_along: Vector3 = Vector3.RIGHT


func p(name: String) -> Dictionary:
	return T.grab_poses.get(name, {})


func title() -> String:
	return "DONUT ENDING: %s" % str(clip.opts.get("ending", "kick")).to_upper()


func length() -> int:
	return END + 90


func start_gap() -> float:
	var gaps: Dictionary = {"rise": "0.87", "dip": "1.03"}
	var dr: String = str(clip.opts.get("drop", "rise"))
	return float(clip.opts.get("gap", gaps.get(dr, "1.1")))


func begin() -> void:
	ending = str(clip.opts.get("ending", "kick"))
	full_tilt = ending == "slam"
	a_layer = clip.pose_layer(true)
	b_layer = clip.pose_layer(false)
	pin_node = PinNode.new()
	pin_node.owner_move = self
	pin_node.process_priority = 70
	clip.world.add_child(pin_node)
	a_home = clip.a_pivot.position
	b_home = clip.b_pivot.position


func start() -> void:
	playing = true


# --- Attacker poses for the endings (degrees, same convention as data/animation/) ------

# Front push kick with the rear (right) leg, from 135_04: the thigh rises first with the
# knee folded, then the knee opens 124 -> 33 deg in ~6 game frames. Chest height, so the
# thigh goes to about 0.75 of the head-high take. Torso leans back only ~16 deg.
func kick_chamber() -> Dictionary:
	var d: Dictionary = p("donut_lift").duplicate()
	d.merge({"hips": Vector3(0, 4, 0), "torso": Vector3(-8, 6, 2), "leg_r": Vector3(112, 0, 0), "shin_r": Vector3(-124, 0, 0),
		"foot_r": Vector3(-30, 0, 0), "leg_l": Vector3(14, 0, 0), "shin_l": Vector3(-36, 0, 0)}, true)
	return d


func kick_out() -> Dictionary:
	var d: Dictionary = p("donut_lift").duplicate()
	d.merge({"hips": Vector3(0, 0, 0), "torso": Vector3(8, -8, 0), "head": Vector3(10, 6, 0), "leg_r": Vector3(116, 0, 0), "shin_r": Vector3(-24, 0, 0),
		"foot_r": Vector3(-70, 0, 0), "leg_l": Vector3(-8, 0, 0), "shin_l": Vector3(-14, 0, 0)}, true)
	return d


func kick_rechamber() -> Dictionary:
	var d: Dictionary = p("donut_rip").duplicate()
	d.merge({"leg_r": Vector3(70, 0, 0), "shin_r": Vector3(-120, 0, 0), "foot_r": Vector3(-20, 0, 0), "leg_l": Vector3(-6, 0, 0), "shin_l": Vector3(-20, 0, 0)}, true)
	return d


# Sidearm sling, from 111_33: the shoulders wind back ~100 deg over ~0.4 s, then whip
# through to -30 in ~0.3 s; the hand is fastest (6.4 hip heights/s) as the shoulders pass
# square, which is where the body comes off the fist. Here the turn is the whole body
# (yaw in the track), the arm stays out with the body on it.
func sling_wind() -> Dictionary:
	var d: Dictionary = p("donut_lift").duplicate()
	d.merge({"torso": Vector3(-10, 30, 0), "hips": Vector3(0, 20, 0), "arm_r": Vector3(100, 0, -30), "leg_l": Vector3(20, -10, 0), "shin_l": Vector3(-30, 0, 0),
		"leg_r": Vector3(-30, -10, 0), "shin_r": Vector3(-10, 0, 0)}, true)
	return d


func sling_through() -> Dictionary:
	var d: Dictionary = p("donut_lift").duplicate()
	d.merge({"torso": Vector3(-18, -34, 0), "hips": Vector3(0, -24, 0), "head": Vector3(0, 30, 0), "arm_r": Vector3(96, 0, 20), "forearm_r": Vector3(0, 0, 0),
		"leg_l": Vector3(34, 10, 0), "shin_l": Vector3(-36, 0, 0), "leg_r": Vector3(-36, 10, 0), "shin_r": Vector3(-6, 0, 0)}, true)
	return d


# Overhand slam, from 113_24: the hand rises for ~0.5 s (wind-up, shoulders turned back
# ~50 deg), then comes forward and down fast, fastest at release (3.9 hip heights/s),
# hand still high; the arm follows through low.
func slam_up() -> Dictionary:
	var d: Dictionary = p("donut_lift").duplicate()
	d.merge({"torso": Vector3(14, 14, 0), "head": Vector3(-24, -10, 0), "arm_r": Vector3(168, 0, -6), "forearm_r": Vector3(6, 0, 0),
		"arm_l": Vector3(30, 0, -30), "leg_l": Vector3(16, -10, 0), "shin_l": Vector3(-20, 0, 0), "leg_r": Vector3(-26, -10, 0), "shin_r": Vector3(-8, 0, 0)}, true)
	return d


func slam_down() -> Dictionary:
	var d: Dictionary = p("donut_lift").duplicate()
	d.merge({"torso": Vector3(-34, -8, 0), "head": Vector3(-20, 6, 0), "arm_r": Vector3(54, 0, -4), "forearm_r": Vector3(0, 0, 0),
		"arm_l": Vector3(40, 0, -30), "leg_l": Vector3(62, 6, 0), "shin_l": Vector3(-80, 0, 0), "leg_r": Vector3(-30, 6, 0), "shin_r": Vector3(-34, 0, 0)}, true)
	return d


# Tearing the arm back out: the donut_rip pose with the hips sat back and both knees bent.
func rip_pull() -> Dictionary:
	var d: Dictionary = p("donut_rip").duplicate()
	d.merge({"torso": Vector3(18, -26, -4), "leg_l": Vector3(26, 0, -8), "shin_l": Vector3(-40, 0, 0), "leg_r": Vector3(-6, 0, 8), "shin_r": Vector3(-36, 0, 0)}, true)
	return d


# The thrust as the fist goes in, aimed at the hole (abs height, 1.11 m on Dio) so the
# body needs no snap onto the fist. Lower than the game's donut_thrust (arm 80), which
# with the shoulder fix arrives 17 cm above the hole. With the 12 cm sink in the track and
# start_gap 0.86 the body moves 2.5 cm onto the fist (was 53 cm).
## How the body drops to the hole's height at the catch (drop= legs|mixed|waist): sink (m),
## torso lean, head (kept up on the target), front and back leg bends. The arm stays near
## level (80, the game's thrust) in all three. At start_gap 1.1 each lands within 5 cm of
## the hole. Elijah (2026-12-18) on legs: too much lean, not enough knee dip -> dip (default,
## lean 10, sink 24 cm, start_gap 1.03, 2 cm snap).
const DROPS: Dictionary = {
	"dip": [-0.24, -10.0, -6.0, Vector2(78, -110), Vector2(-14, -84)],
	"rise": [-0.24, -10.0, -10.0, Vector2(74, -104), Vector2(-18, -70)],
	"legs": [-0.14, -20.0, -14.0, Vector2(50, -66), Vector2(-20, -50)],
	"mixed": [-0.05, -26.0, -20.0, Vector2(44, -48), Vector2(-30, -16)],
	"waist": [0.0, -29.0, -22.0, Vector2(40, -36), Vector2(-38, 0)],
}


func drop() -> Array:
	return DROPS.get(str(clip.opts.get("drop", "rise")), DROPS["rise"])


func catch_thrust() -> Dictionary:
	var dr: Array = drop()
	var front: Vector2 = dr[3]
	var back: Vector2 = dr[4]
	var d: Dictionary = p("donut_thrust").duplicate()
	# "rise": the anime's rising blow. Upper arm down and forward, elbow bent, so the
	# forearm points up into the gut and the fist comes up from below.
	var rise: bool = str(clip.opts.get("drop", "rise")) == "rise"
	d.merge({"arm_r": Vector3(30, 0, -10) if rise else Vector3(80, 0, -10), "forearm_r": Vector3(95, 0, 0) if rise else Vector3(0, 0, 0), "torso": Vector3(dr[1], 8, 4), "head": Vector3(dr[2], -24, -8),
		"leg_l": Vector3(front.x, -20, 0), "shin_l": Vector3(front.y, 0, 0), "leg_r": Vector3(back.x, -20, 0), "shin_r": Vector3(back.y, 0, 0)}, true)
	return d


# The wind-up before the thrust: right arm drawn back, shoulders turned away, weight back.
func donut_windup() -> Dictionary:
	if str(clip.opts.get("drop", "rise")) == "rise":
		# Fist dropped low by the hip, elbow bent, ready to come up.
		return {"hips": Vector3(0, -14, 0), "torso": Vector3(4, -24, 0), "arm_r": Vector3(-10, 0, -20), "forearm_r": Vector3(100, 0, 0),
			"arm_l": Vector3(50, 0, 10), "forearm_l": Vector3(90, 0, 0), "leg_l": Vector3(24, 0, 0), "shin_l": Vector3(-36, 0, 0), "leg_r": Vector3(-14, 0, 0), "shin_r": Vector3(-26, 0, 0)}
	return {"hips": Vector3(0, -14, 0), "torso": Vector3(6, -24, 0), "arm_r": Vector3(-30, 0, -24), "forearm_r": Vector3(110, 0, 0),
		"arm_l": Vector3(50, 0, 10), "forearm_l": Vector3(90, 0, 0), "leg_l": Vector3(20, 0, 0), "shin_l": Vector3(-30, 0, 0), "leg_r": Vector3(-14, 0, 0), "shin_r": Vector3(-22, 0, 0)}


# Back to standing at the end (every part named, so nothing from the ending lingers).
const STAND: Dictionary = {
	"hips": Vector3(0, 0, 0), "torso": Vector3(0, 0, 0), "head": Vector3(0, 0, 0),
	"arm_l": Vector3(40, 0, 10), "forearm_l": Vector3(90, 0, 0), "arm_r": Vector3(40, 0, -10), "forearm_r": Vector3(90, 0, 0),
	"hand_r": Vector3(0, 0, 0), "hand_l": Vector3(0, 0, 0),
	"leg_l": Vector3(12, 0, 0), "shin_l": Vector3(-14, 0, 0), "foot_l": Vector3(0, 0, 0),
	"leg_r": Vector3(-10, 0, 0), "shin_r": Vector3(-8, 0, 0), "foot_r": Vector3(0, 0, 0),
}


# Victim in flight and on the floor.
const FLUNG: Dictionary = {
	"hips": Vector3(0, 0, 0), "torso": Vector3(24, 0, 0), "head": Vector3(30, 0, 0),
	"arm_l": Vector3(40, 0, -70), "forearm_l": Vector3(30, 0, 0), "arm_r": Vector3(40, 0, 70), "forearm_r": Vector3(30, 0, 0),
	"leg_l": Vector3(46, 0, 0), "shin_l": Vector3(-40, 0, 0), "leg_r": Vector3(26, 0, 0), "shin_r": Vector3(-60, 0, 0),
}
const LIMP: Dictionary = {
	"hips": Vector3(0, 0, 0), "torso": Vector3(-4, 0, 0), "head": Vector3(-10, 30, 0),
	"arm_l": Vector3(20, 0, -60), "forearm_l": Vector3(20, 0, 0), "arm_r": Vector3(10, 0, 70), "forearm_r": Vector3(30, 0, 0),
	"leg_l": Vector3(10, 0, -8), "shin_l": Vector3(-20, 0, 0), "leg_r": Vector3(0, 0, 10), "shin_r": Vector3(-10, 0, 0),
}


## [frame, pose, open, forward, up, yaw_deg] for the attacker.
func a_track() -> Array:
	# Cocks the arm back for 4 frames, then the fist speeds up all the way into the hole.
	var head: Array = [[0, {}, false, 0.0, 0.0, 0.0], [4, donut_windup(), false, -0.04, -0.04, 0.0], [CATCH, catch_thrust(), false, 0.34, float(drop()[0]), 0.0, "in"], [CATCH + 6, p("donut_through"), false, 0.34, 0.0, 0.0],
		[CATCH + 22, p("donut_lift"), false, 0.34, 0.0, 0.0], [END, p("donut_lift"), false, 0.34, 0.0, 0.0]]
	match ending:
		"kick":
			# Weight settles onto the front foot, the hip drives forward into the kick, then
			# the kicking foot steps down ahead (mocap 135_04 ends a step forward).
			return head + [[END + 10, kick_chamber(), false, 0.3, -0.03, 0.0], [END + 17, kick_out(), false, 0.42, 0.02, 0.0],
				[END + 21, kick_out(), false, 0.48, 0.02, 0.0], [END + 30, kick_rechamber(), false, 0.5, 0.0, 0.0], [END + 44, STAND, false, 0.58, 0.0, 0.0]]
		"sling":
			# Sinks and loads the back leg on the wind-up, then steps through onto the front.
			return head + [[END + 20, sling_wind(), false, 0.26, -0.05, -70.0], [END + 30, sling_through(), false, 0.46, -0.03, 10.0],
				[END + 36, sling_through(), false, 0.54, -0.02, 34.0], [END + 58, STAND, false, 0.56, 0.0, 0.0]]
		"rip":
			# Sits back on the hips to tear the arm out, a half step back.
			return head + [[END + 4, p("donut_lift"), false, 0.36, 0.0, 0.0], [END + 11, rip_pull(), false, 0.16, -0.04, 0.0],
				[END + 20, rip_pull(), false, 0.12, -0.03, 0.0], [END + 40, STAND, false, 0.12, 0.0, 0.0]]
		_:
			# Rises onto the toes lifting them, then drops into a deep lunge for the smash.
			return head + [[END + 24, slam_up(), false, 0.28, 0.03, 0.0], [END + 32, slam_down(), false, 0.5, -0.1, 0.0],
				[END + 44, slam_down(), false, 0.52, -0.1, 0.0], [END + 66, STAND, false, 0.46, 0.0, 0.0]]


## The grab's "caught" pose with the left arm low (its 70 deg lift reads as the arm
## flying over the head while the impale hitstop holds it, now that the shoulder sits higher).
func impale_caught() -> Dictionary:
	var d: Dictionary = p("caught").duplicate()
	d.merge({"arm_l": Vector3(20, 0, 10), "forearm_l": Vector3(40, 0, 0)}, true)
	return d


func b_track() -> Array:
	return [[0, {}, false], [CATCH, impale_caught(), false], [CATCH + 6, p("impaled"), true], [CATCH + 16, p("impaled_hang"), true], [END, p("impaled_hang"), true]]


## The frames over which the body slides off the end of the fist before it comes free.
func slide_frames() -> int:
	match ending:
		"kick":
			return 4
		"sling":
			return 5
		"rip":
			return 7
		_:
			return 3


## How far the fist is through the hole at frame f (FIST_OUT while hanging, FIST_CLEAR
## once the body is off the knuckles), easing in so it starts slow and leaves fast.
func fist_out(f: int) -> float:
	var s0: int = release_frame() - slide_frames()
	var u: float = clampf(float(f - s0) / float(slide_frames()), 0.0, 1.0)
	return lerpf(FIST_OUT, FIST_CLEAR, u * u) - knock(f)


## How far the blow has knocked the body out along the arm: most of KNOCK already on
## the contact frame (so the freeze holds the shove), peaking just after, then easing
## back onto the fist.
func knock(f: int) -> float:
	var t: float = float(f - CATCH)
	if t < 0.0:
		return 0.0
	var k: float = (t + 1.5) / KNOCK_PEAK
	return KNOCK * k * exp(1.0 - k)


## When the body comes off the fist, and the push it gets (metres/s, x = away from the
## attacker, y = up, z = away from the camera), added to the speed it already has.
func release_frame() -> int:
	match ending:
		"kick":
			return END + 21
		"sling":
			return END + 30
		"rip":
			return END + 11
		_:
			return END + 30


func release_push() -> Vector3:
	match ending:
		"kick":
			return Vector3(6.0, 1.6, 0.0)
		"sling":
			return Vector3(2.5, 1.4, 1.5)
		"rip":
			return Vector3(8.0, 2.4, 0.0)
		_:
			# A little forward so they land clear of the attacker's feet (as far as the drop allows).
			return Vector3(2.2, -6.0, 0.0)


func tick(f: int) -> void:
	f_now = f
	var a: Dictionary = sample(a_track(), f)
	a_layer.apply(a)
	clip.a_pivot.position = a_home + Vector3(a.forward, a.up, 0)
	clip.a_pivot.rotation.y = -PI * 0.5 + deg_to_rad(a.pin)
	_victim_pose(f)
	if f == release_frame() - slide_frames():
		var at0: Vector3 = clip.b_model.hole_world_position(COMBAT.donut_hole_height)
		if at0 != Vector3.INF:
			HitFx.blood(clip.world, at0 - Vector3(0.1, 0, 0), Vector3(-1, 0.2, 0), int(HitFx.tuning().blood_drops_rip * 0.5))
		clip.key("fist slides out")
	if f == CATCH:
		pinned = true
		clip.hitstop(IMPACT_HOLD)
		clip.shake(IMPACT_SHAKE)
		clip.b_model.punch_hole(COMBAT.donut_hole_height, COMBAT.donut_hole_radius)
		var back: Vector3 = Vector3(1, 0, 0)
		var at: Vector3 = clip.b_model.hole_world_position(COMBAT.donut_hole_height)
		if at != Vector3.INF:
			HitFx.blood(clip.world, at + back * 0.2, back, HitFx.tuning().blood_drops)
			var anchor: Array = clip.b_model.hole_anchor(COMBAT.donut_hole_height)
			if not anchor.is_empty():
				HitFx.drip(anchor[0], anchor[1])
		clip.caption("Impale: 1 freeze 0.5 s (was 0.28)  2 screen shake  3 knocked back along the arm", 70)
		clip.key("impale")
	if f == CATCH + 16:
		clip.key("hanging on the arm")
	if f == END + 2:
		clip.key("ending starts")
	if f == release_frame():
		_release()
	if released:
		_fly(1.0 / 60.0)
	_ending_keys(f)


func _ending_keys(f: int) -> void:
	match ending:
		"kick":
			if f == END + 10:
				clip.key("knee chambered")
				clip.caption("Rear knee comes up under them (mocap 135_04: thigh first, knee folded)", 40)
		"sling":
			if f == END + 20:
				clip.key("wound up")
				clip.caption("Body winds back about 70 deg with them on the arm (mocap 111_33)", 40)
		"rip":
			pass
		_:
			if f == END + 24:
				clip.key("overhead")
				clip.caption("Lifted overhead on the fist (mocap 113_24 wind-up)", 40)


func _release() -> void:
	released = true
	pinned = false
	# The speed it had, less most of the slide along the arm (that only carries it off the
	# knuckles; the push decides how far it goes).
	var slide_v: float = (fist_out(f_now) - fist_out(f_now - 1)) * 60.0
	b_vel = (clip.b_pivot.position - b_prev) * 60.0 + last_along * slide_v * 0.8 + release_push()
	b_vel.y = maxf(b_vel.y, -12.0)
	if ending == "slam":
		# Smashed straight down: keep little of the swing's sideways speed, already flat.
		b_vel.x = b_vel.x * 0.3 + release_push().x * 0.7
		b_vel.z *= 0.3
		clip.b_pivot.rotation.z = 0.0
		roll = PI * 0.4
		roll_vel = 3.0
	else:
		roll = clip.b_pivot.rotation.x
		roll_vel = 5.5 if ending != "sling" else 3.5
	# The limbs get left behind by the jolt and swing out (the springs bring them back).
	_kick_limbs({"head": Vector3(-160, 40, 0), "torso": Vector3(-90, 0, 0), "arm_l": Vector3(-260, 0, -200), "arm_r": Vector3(-260, 0, 200),
		"forearm_l": Vector3(220, 0, 0), "forearm_r": Vector3(220, 0, 0), "leg_l": Vector3(320, 0, 0), "leg_r": Vector3(200, 0, 0), "shin_l": Vector3(-300, 0, 0), "shin_r": Vector3(-200, 0, 0)})
	var at: Vector3 = clip.b_model.hole_world_position(COMBAT.donut_hole_height)
	if at != Vector3.INF:
		HitFx.blood(clip.world, at - Vector3(0.15, 0, 0), Vector3(-1, 0.3, 0), HitFx.tuning().blood_drops_rip)
	clip.hitstop(0.14)
	clip.impact(at if at != Vector3.INF else clip.b_pivot.position + Vector3.UP, true)
	match ending:
		"kick":
			clip.caption("Kicked off the fist: 15 damage", 40)
			clip.key("kick lands, off the fist")
		"sling":
			clip.caption("Let go as the body passes square: flies off the arm", 40)
			clip.key("released")
		"rip":
			clip.caption("Fist torn back out: 15 damage, flung", 40)
			clip.key("ripped out, flung")
		_:
			clip.caption("Smashed down off the fist", 40)
			clip.key("slammed off the fist")


func _fly(dt: float) -> void:
	var pos: Vector3 = clip.b_pivot.position
	if not landed:
		b_vel.y -= GRAVITY * dt
		pos += b_vel * dt
		# Keeps tumbling backwards at the speed it left with, pulled gently onto its back.
		roll_vel += (PI * 0.5 - roll) * 8.0 * dt
		if pos.y <= 0.0 and b_vel.y < 0.0:
			pos.y = 0.0
			var hard: bool = ending == "slam" or b_vel.y < -5.0
			# One small bounce, the speed along the floor mostly lost to the hit.
			b_vel = Vector3(b_vel.x, 0, b_vel.z) * (0.1 if ending == "slam" else 0.4)
			if not bounced:
				bounced = true
				b_vel.y = 1.6 if hard else 1.1
			else:
				landed = true
				b_vel.y = 0.0
			clip.impact(pos + Vector3.UP * 0.3, hard and not landed)
			if not landed:
				if ending == "slam":
					clip.hitstop(0.12)
				clip.key("lands")
				# Limbs slap the floor and rebound.
				_kick_limbs({"head": Vector3(-220, 0, 60), "arm_l": Vector3(200, 0, -260), "arm_r": Vector3(200, 0, 260),
					"leg_l": Vector3(-260, 0, 0), "leg_r": Vector3(-180, 0, 0), "shin_l": Vector3(240, 0, 0), "shin_r": Vector3(200, 0, 0)})
				roll_vel = -roll_vel * 0.25
	else:
		b_vel = b_vel.move_toward(Vector3.ZERO, 9.0 * dt)
		pos += b_vel * dt
		# Settles onto its back with a little rock.
		roll_vel += ((PI * 0.5 - roll) * 90.0 - roll_vel * 10.0) * dt
	roll = clampf(roll + roll_vel * dt, -0.3, PI * 0.5 + 0.06)
	clip.b_pivot.position = pos
	# On its back (as a knockout lies), the head away from the attacker.
	clip.b_pivot.rotation.x = roll


## The victim's pose: the keyframed target (the hang, then flung, then limp) chased by a
## damped spring per part, so limbs and head lag behind jolts, overshoot and settle.
func _victim_pose(f: int) -> void:
	var target: Dictionary
	var k: float = LIMB_K
	var damp: float = LIMB_DAMP
	if not released:
		var s: Dictionary = sample(b_track(), f)
		target = s.pose.duplicate()
		if f < CATCH:
			b_layer.apply(s)
			return
		# Still alive on the arm: a slow sway and a few weak twitches, fading out.
		if f > CATCH + 6:
			var t: float = float(f - CATCH)
			var fade: float = clampf(1.0 - (t - 6.0) / 40.0, 0.25, 1.0)
			_add(target, "head", Vector3(5.0 * sin(t * 0.23), 4.0 * sin(t * 0.17), 3.0 * sin(t * 0.31)) * fade)
			_add(target, "arm_l", Vector3(6.0 * sin(t * 0.19 + 1.0), 0, 4.0 * sin(t * 0.27)) * fade)
			_add(target, "arm_r", Vector3(6.0 * sin(t * 0.21 + 2.0), 0, -4.0 * sin(t * 0.25)) * fade)
			_add(target, "leg_l", Vector3(5.0 * sin(t * 0.18), 0, 0) * fade)
			_add(target, "leg_r", Vector3(5.0 * sin(t * 0.16 + 1.5), 0, 0) * fade)
		if f == CATCH:
			# The punch whips the head forward and the legs back.
			_seed_limbs(target)
			_kick_limbs({"head": Vector3(400, 0, 0), "torso": Vector3(200, 0, 0), "leg_l": Vector3(-300, 0, 0), "leg_r": Vector3(-260, 0, 0),
				"arm_l": Vector3(-67, 0, 40), "arm_r": Vector3(-67, 0, -40), "shin_l": Vector3(-200, 0, 0), "shin_r": Vector3(-160, 0, 0)})
		if f == CATCH + 22 or f == CATCH + 35:
			# A weak twitch of one leg.
			_kick_limbs({"leg_r" if f == CATCH + 22 else "leg_l": Vector3(220, 0, 0), "shin_r" if f == CATCH + 22 else "shin_l": Vector3(-260, 0, 0)})
		if ending == "sling" and f > END:
			# Spun round on the arm: the legs swing out wide.
			_add(target, "leg_l", Vector3(30, 0, 0))
			_add(target, "leg_r", Vector3(24, 0, 0))
	elif not landed and not bounced:
		target = FLUNG
	else:
		target = LIMP
		k = LIMB_K_GROUND
		damp = LIMB_DAMP_GROUND
	var dt: float = 1.0 / 60.0
	var pose: Dictionary = {}
	var weight: Dictionary = {}
	for part: String in target:
		var goal: Vector3 = target[part]
		var cur: Vector3 = limb.get(part, goal)
		var vel: Vector3 = limb_vel.get(part, Vector3.ZERO)
		vel += ((goal - cur) * k - vel * damp) * dt
		cur += vel * dt
		limb[part] = cur
		limb_vel[part] = vel
		pose[part] = cur
		weight[part] = 1.0
	b_layer.apply({"pose": pose, "weight": weight, "open": true, "pin": 0.0})


func _seed_limbs(pose: Dictionary) -> void:
	for part: String in pose:
		limb[part] = pose[part]
		limb_vel[part] = Vector3.ZERO


func _kick_limbs(spin: Dictionary) -> void:
	for part: String in spin:
		limb_vel[part] = limb_vel.get(part, Vector3.ZERO) + (spin[part] as Vector3)


static func _add(pose: Dictionary, part: String, d: Vector3) -> void:
	pose[part] = (pose.get(part, Vector3.ZERO) as Vector3) + d


func phase(f: int) -> String:
	if not playing:
		return "stance"
	if f < CATCH:
		return "Donut lunge %d/%d" % [f + 1, CATCH]
	if f < END:
		return "impaled, hanging on the arm"
	if not released:
		return "%s: wind-up" % ending
	return "%s: off the arm" % ending


## After the pose layers (priority 70): keeps the victim's hole on the attacker's fist
## while pinned, turned so the hole runs along the forearm (as Player._align_to_arm does).
class PinNode:
	extends Node
	var owner_move: Object

	func _process(_delta: float) -> void:
		var m: Object = owner_move
		if m == null or not m.playing:
			return
		var c: Object = m.clip
		if not m.released:
			m.b_prev = c.b_pivot.position
		if not m.pinned:
			return
		# Rip: the body stays where it is while the arm tears back out of it.
		if m.ending == "rip" and m.f_now >= m.release_frame() - m.slide_frames():
			return
		var hand: Node3D = c.a_anim.rig.get("hand_r", null) as Node3D
		var forearm: Node3D = c.a_anim.rig.get("forearm_r", null) as Node3D
		var anchor: Array = c.b_model.hole_anchor(COMBAT.donut_hole_height)
		if hand == null or forearm == null or anchor.is_empty():
			return
		var along: Vector3 = (hand.global_position - forearm.global_position).normalized()
		for i: int in 2:
			var back: Vector3 = (anchor[0] as Node3D).global_basis.z.normalized()
			var turn := Quaternion(back, along)
			var goal: Basis = Basis(turn) * c.b_pivot.global_basis.orthonormalized()
			var e: Vector3 = goal.get_euler()
			var tilt: float = PI * 0.5 if m.full_tilt else 0.0
			c.b_pivot.rotation = Vector3(clampf(e.x, -tilt, tilt), e.y, clampf(e.z, -tilt, tilt) if m.full_tilt else 0.0)
		var hole: Vector3 = (anchor[0] as Node3D).global_transform * (anchor[1] as Vector3)
		m.last_along = along
		var target: Vector3 = hand.global_position - along * m.fist_out(m.f_now)
		c.b_pivot.global_position += target - hole
