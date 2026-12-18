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
const END: int = 40
const GRAVITY: float = 16.0
## Wrist past the middle of the hole while hanging (the game uses impale_fist_out, 0.2):
## less puts the body farther out along the arm, away from the attacker.
const FIST_OUT: float = 0.12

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
var lie: float = 0.0


func p(name: String) -> Dictionary:
	return T.grab_poses.get(name, {})


func title() -> String:
	return "DONUT ENDING: %s" % str(clip.opts.get("ending", "kick")).to_upper()


func length() -> int:
	return END + 90


func start_gap() -> float:
	return 1.35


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
		"foot_r": Vector3(-30, 0, 0), "leg_l": Vector3(-4, 0, 0), "shin_l": Vector3(-24, 0, 0)}, true)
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
		"arm_l": Vector3(40, 0, -30), "leg_l": Vector3(50, 6, 0), "shin_l": Vector3(-56, 0, 0), "leg_r": Vector3(-40, 6, 0), "shin_r": Vector3(-6, 0, 0)}, true)
	return d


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
	var head: Array = [[0, {}, false, 0.0, 0.0, 0.0], [5, p("donut_thrust"), false, 0.3, 0.0, 0.0], [CATCH, p("donut_through"), false, 0.34, 0.0, 0.0],
		[CATCH + 14, p("donut_lift"), false, 0.34, 0.0, 0.0], [END, p("donut_lift"), false, 0.34, 0.0, 0.0]]
	match ending:
		"kick":
			return head + [[END + 14, kick_chamber(), false, 0.34, 0.0, 0.0], [END + 19, kick_out(), false, 0.34, 0.0, 0.0],
				[END + 26, kick_out(), false, 0.34, 0.0, 0.0], [END + 34, kick_rechamber(), false, 0.3, 0.0, 0.0], [END + 50, STAND, false, 0.26, 0.0, 0.0]]
		"sling":
			return head + [[END + 22, sling_wind(), false, 0.34, 0.0, -70.0], [END + 33, sling_through(), false, 0.4, 0.0, 10.0],
				[END + 38, sling_through(), false, 0.42, 0.0, 34.0], [END + 62, STAND, false, 0.42, 0.0, 0.0]]
		"rip":
			return head + [[END + 6, p("donut_lift"), false, 0.34, 0.0, 0.0], [END + 12, p("donut_rip"), false, 0.3, 0.0, 0.0],
				[END + 20, p("donut_rip"), false, 0.3, 0.0, 0.0], [END + 40, STAND, false, 0.28, 0.0, 0.0]]
		_:
			return head + [[END + 26, slam_up(), false, 0.3, 0.0, 0.0], [END + 33, slam_down(), false, 0.46, 0.0, 0.0],
				[END + 44, slam_down(), false, 0.46, 0.0, 0.0], [END + 66, STAND, false, 0.4, 0.0, 0.0]]


func b_track() -> Array:
	return [[0, {}, false], [CATCH, p("caught"), false], [CATCH + 6, p("impaled"), true], [CATCH + 20, p("impaled_hang"), true], [END, p("impaled_hang"), true]]


## When the body comes off the fist, and the push it gets (metres/s, x = away from the
## attacker, y = up, z = away from the camera), added to the speed it already has.
func release_frame() -> int:
	match ending:
		"kick":
			return END + 19
		"sling":
			return END + 30
		"rip":
			return END + 7
		_:
			return END + 31


func release_push() -> Vector3:
	match ending:
		"kick":
			return Vector3(7.0, 1.6, 0.0)
		"sling":
			return Vector3(2.5, 1.4, 1.5)
		"rip":
			return Vector3(8.0, 2.4, 0.0)
		_:
			return Vector3(0.6, -6.0, 0.0)


func tick(f: int) -> void:
	f_now = f
	var a: Dictionary = sample(a_track(), f)
	a_layer.apply(a)
	clip.a_pivot.position = a_home + Vector3(a.forward, a.up, 0)
	clip.a_pivot.rotation.y = -PI * 0.5 + deg_to_rad(a.pin)
	if not released:
		b_layer.apply(sample(b_track(), f))
	if f == CATCH:
		pinned = true
		clip.hitstop(0.28)
		clip.b_model.punch_hole(COMBAT.donut_hole_height, COMBAT.donut_hole_radius)
		var back: Vector3 = Vector3(1, 0, 0)
		var at: Vector3 = clip.b_model.hole_world_position(COMBAT.donut_hole_height)
		if at != Vector3.INF:
			HitFx.blood(clip.world, at + back * 0.2, back, HitFx.tuning().blood_drops)
			var anchor: Array = clip.b_model.hole_anchor(COMBAT.donut_hole_height)
			if not anchor.is_empty():
				HitFx.drip(anchor[0], anchor[1])
		clip.caption("Impale: 30 damage", 40)
		clip.key("impale")
	if f == CATCH + 20:
		clip.key("hanging on the arm")
	if f == END + 4:
		clip.key("ending starts")
	if f == release_frame():
		_release()
	if released:
		_fly(1.0 / 60.0)
	_ending_keys(f)


func _ending_keys(f: int) -> void:
	match ending:
		"kick":
			if f == END + 14:
				clip.key("knee chambered")
				clip.caption("Rear knee comes up under them (mocap 135_04: thigh first, knee folded)", 40)
		"sling":
			if f == END + 22:
				clip.key("wound up")
				clip.caption("Body winds back about 70 deg with them on the arm (mocap 111_33)", 40)
		"rip":
			pass
		_:
			if f == END + 26:
				clip.key("overhead")
				clip.caption("Lifted overhead on the fist (mocap 113_24 wind-up)", 40)


func _release() -> void:
	released = true
	pinned = false
	b_vel = (clip.b_pivot.position - b_prev) * 60.0 + release_push()
	b_vel.y = maxf(b_vel.y, -12.0)
	if ending == "slam":
		# Smashed straight down: keep little of the swing's sideways speed, already flat.
		b_vel.x *= 0.3
		b_vel.z *= 0.3
		lie = 1.0
		clip.b_pivot.rotation.z = 0.0
	b_layer.apply(sample([[0, FLUNG, false]], 0))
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
		# Tumble a little while flying.
		lie = minf(lie + dt * 4.0, 1.2)
		if pos.y <= 0.0 and b_vel.y < 0.0:
			pos.y = 0.0
			landed = true
			b_vel = Vector3(b_vel.x, 0, b_vel.z) * (0.08 if ending == "slam" else 0.45)
			clip.impact(pos + Vector3.UP * 0.3, ending == "slam")
			if ending == "slam":
				clip.hitstop(0.12)
			clip.key("lands")
			b_layer.apply(sample([[0, LIMP, false]], 0))
	else:
		b_vel = b_vel.move_toward(Vector3.ZERO, 9.0 * dt)
		pos += b_vel * dt
		lie = move_toward(lie, 1.0, dt * 6.0)
	clip.b_pivot.position = pos
	# On its back (as a knockout lies), the head away from the attacker.
	clip.b_pivot.rotation.x = lerpf(clip.b_pivot.rotation.x, PI * 0.5 * clampf(lie, 0.0, 1.0), 0.6 if ending == "slam" else 0.25)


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
		var target: Vector3 = hand.global_position - along * FIST_OUT
		c.b_pivot.global_position += target - hole
