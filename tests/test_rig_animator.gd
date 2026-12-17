extends SceneTree
## Headless check of RigAnimator, the code-driven pose animator for voxel rigs:
##   godot --headless --script res://tests/test_rig_animator.gd
## Uses bare Node3D parts, so no model files are needed. Time is driven by step(dt).

const PARTS: PackedStringArray = [
	"hips", "torso", "head", "arm_l", "forearm_l", "hand_l", "arm_r", "forearm_r",
	"hand_r", "leg_l", "shin_l", "foot_l", "leg_r", "shin_r", "foot_r"]
const FRAME: float = 1.0 / 60.0

var failures: int = 0
var roots: Array[Node] = []


func check(cond: bool, what: String) -> void:
	if cond:
		print("PASS ", what)
	else:
		failures += 1
		print("FAIL ", what)


func _init() -> void:
	test_phase_advances_with_speed()
	test_phase_stops_at_zero_speed()
	test_left_thigh_forward_at_contact()
	test_knee_bends_in_swing()
	test_guard_raises_fists()
	test_large_dt_does_not_overshoot()
	test_missing_parts_are_skipped()
	test_punch_extends_on_active_frames()
	test_punch_returns_after_recovery()
	test_punch_snaps()
	test_punch_ignored_while_busy()
	test_freeze_holds_pose_and_clock()
	test_barrage_alternates_and_leaves_afterimages()
	test_hit_snaps_then_recovers()
	test_hit_shows_during_hitstop()
	test_body_hit_folds_forward()
	test_barrage_hits_throw_back()
	test_hit_takes_vary()
	test_punch_aim()
	test_barrage_punches_spread()
	test_fists_close_to_fight()
	test_hit_squashes_torso()
	test_looks_at_target()
	test_fight_stance_is_side_on()
	test_strafe_leans_into_step()
	for r: Node in roots:
		r.free()
	print("rig animator tests: %d failure(s)" % failures)
	quit(1 if failures > 0 else 0)


func _make(skip: PackedStringArray = []) -> RigAnimator:
	var root := Node3D.new()
	roots.append(root)
	var rig: Dictionary = {}
	for p: String in PARTS:
		if p in skip:
			continue
		var n := Node3D.new()
		n.name = p
		root.add_child(n)
		rig[p] = n
	var a := RigAnimator.new()
	root.add_child(a)
	a.setup(rig)
	return a


func _run(a: RigAnimator, seconds: float) -> void:
	var t: float = 0.0
	while t < seconds - 0.0001:
		a.step(FRAME)
		t += FRAME


func _rot(a: RigAnimator, part: String) -> Vector3:
	return (a.rig[part] as Node3D).rotation_degrees


func test_phase_advances_with_speed() -> void:
	var a := _make()
	a.set_move_speed(2.0)
	_run(a, 0.5)
	var p1: float = a.phase
	_run(a, 0.5)
	check(p1 > 0.0 and a.phase > p1 * 1.9, "phase advances with time at a steady speed (%.2f, %.2f)" % [p1, a.phase])
	var b := _make()
	b.set_move_speed(4.0)
	_run(b, 0.5)
	check(b.phase > p1, "a faster speed advances the phase faster")


func test_phase_stops_at_zero_speed() -> void:
	var a := _make()
	a.set_move_speed(2.0)
	_run(a, 0.5)
	a.set_move_speed(0.0)
	var p: float = a.phase
	_run(a, 1.0)
	check(is_equal_approx(a.phase, p), "phase stops when speed is 0")
	check(absf(_rot(a, "leg_l").x) < 3.0 and absf(_rot(a, "leg_r").x) < 3.0, "legs settle back to stance (%s)" % _rot(a, "leg_l"))


func test_left_thigh_forward_at_contact() -> void:
	var a := _make()
	a.set_move_speed(1.6)
	a.phase = 0.0
	a.hold_phase = true  # keep the cycle at contact while parts settle
	_run(a, 1.0)
	check(_rot(a, "leg_l").x > 15.0, "left thigh is forward at contact (%.1f)" % _rot(a, "leg_l").x)
	check(_rot(a, "leg_r").x < 0.0, "right thigh is back at contact (%.1f)" % _rot(a, "leg_r").x)
	check(_rot(a, "arm_r").x > 5.0, "right arm swings forward, opposite the left leg (%.1f)" % _rot(a, "arm_r").x)


func test_knee_bends_in_swing() -> void:
	var a := _make()
	a.set_move_speed(1.6)
	var most: float = 0.0
	for i: int in 240:
		a.step(FRAME)
		most = minf(most, _rot(a, "shin_l").x)
	check(most < -30.0, "the knee bends in swing (%.1f)" % most)
	var r := _make()
	r.set_move_speed(6.0)
	var run_most: float = 0.0
	for i: int in 240:
		r.step(FRAME)
		run_most = minf(run_most, _rot(r, "shin_l").x)
	check(run_most < most - 20.0, "running bends the knee further (%.1f)" % run_most)


func test_guard_raises_fists() -> void:
	var a := _make()
	a.set_guard(true)
	_run(a, 1.0)
	check(_rot(a, "forearm_l").x > 60.0 and _rot(a, "forearm_r").x > 60.0, "guard bends both elbows up")
	check(_rot(a, "shin_l").x < -5.0, "guard bends the knees")


func test_fight_stance_is_side_on() -> void:
	var a := _make()
	a.fight_stance = true
	_run(a, 1.0)
	check(_rot(a, "hips").y < -10.0, "fight stance turns the hips side-on")
	check(_rot(a, "forearm_l").x > 60.0, "fight stance keeps the fists up")
	a.fight_stance = false
	_run(a, 1.0)
	check(absf(_rot(a, "hips").y) < 2.0, "dropping the stance squares up again")


func test_strafe_leans_into_step() -> void:
	var right := _make()
	right.set_velocity(Vector3(3.0, 0.0, 0.0))
	_run(right, 0.5)
	var left := _make()
	left.set_velocity(Vector3(-3.0, 0.0, 0.0))
	_run(left, 0.5)
	check(_rot(right, "torso").z < _rot(left, "torso").z, "strafing right leans right, left leans left")


func test_large_dt_does_not_overshoot() -> void:
	var a := _make()
	a.set_guard(true)
	a.step(5.0)
	var target: Vector3 = a.target_rotation("forearm_l")
	check(_rot(a, "forearm_l").distance_to(target) < 0.01, "a long frame lands on the target, not past it")


func test_missing_parts_are_skipped() -> void:
	var a := _make(["shin_l", "foot_l", "hand_r", "head"])
	a.set_move_speed(3.0)
	_run(a, 0.5)
	a.play_punch("r", false)
	_run(a, 0.5)
	check(true, "a rig with missing parts animates without errors")
	var empty := RigAnimator.new()
	empty.setup({})
	empty.step(FRAME)
	check(true, "an empty rig (placeholder capsule) is fine")
	empty.free()


func test_punch_extends_on_active_frames() -> void:
	var a := _make()
	a.set_guard(true)
	_run(a, 1.0)
	check(a.play_punch("r", false), "a jab starts from guard")
	var start: int = a.tuning.jab_startup
	for i: int in start:
		a.step(FRAME)
	check(_rot(a, "arm_r").x > 70.0, "the right arm is raised forward on the active frames (%.1f)" % _rot(a, "arm_r").x)
	check(_rot(a, "forearm_r").x < 20.0, "the elbow is straight on the active frames (%.1f)" % _rot(a, "forearm_r").x)
	check(_rot(a, "hips").y > 5.0, "the hips turn into the punch (%.1f)" % _rot(a, "hips").y)


func test_punch_returns_after_recovery() -> void:
	var a := _make()
	a.set_guard(true)
	_run(a, 1.0)
	var guard_arm: Vector3 = _rot(a, "arm_r")
	a.play_punch("r", true)
	var total: int = a.tuning.heavy_startup + a.tuning.heavy_active + a.tuning.heavy_recovery
	for i: int in total:
		a.step(FRAME)
	check(not a.is_busy(), "the heavy is over after startup + active + recovery")
	_run(a, 0.5)
	check(_rot(a, "arm_r").distance_to(guard_arm) < 3.0, "the arm is back in guard")


func test_punch_snaps() -> void:
	var a := _make()
	a.set_guard(true)
	_run(a, 1.0)
	a.play_punch("l", false)
	for i: int in a.tuning.jab_startup:
		a.step(FRAME)
	# The strike whips out on a fast spring: on the active frame the arm has reached its
	# pose (within a few degrees), not lagging like the slow body follow.
	var gap: float = _rot(a, "arm_l").distance_to(a.target_rotation("arm_l"))
	check(gap < 8.0, "the extended arm is out on the active frame (%.1f deg off)" % gap)


func test_punch_ignored_while_busy() -> void:
	var a := _make()
	a.play_punch("r", false)
	a.step(FRAME * 3)
	check(not a.play_punch("l", false), "a second punch during the first is refused")
	a.start_barrage()
	check(not a.play_punch("l", false), "a punch during a barrage is refused")


func test_freeze_holds_pose_and_clock() -> void:
	var a := _make()
	a.set_guard(true)
	_run(a, 1.0)
	a.play_punch("r", false)
	for i: int in a.tuning.jab_startup:
		a.step(FRAME)
	var held: Vector3 = _rot(a, "arm_r")
	a.freeze(0.15)
	_run(a, 0.15)
	check(_rot(a, "arm_r").is_equal_approx(held), "hitstop holds the pose")
	check(a.punch_frame() == a.tuning.jab_startup, "hitstop holds the punch clock (%d)" % a.punch_frame())


func test_barrage_alternates_and_leaves_afterimages() -> void:
	var a := _make()
	a.set_guard(true)
	_run(a, 0.5)
	a.start_barrage()
	var l_out: bool = false
	var r_out: bool = false
	var most_images: int = 0
	for i: int in 30:
		a.step(FRAME)
		l_out = l_out or _rot(a, "arm_l").x > 70.0
		r_out = r_out or _rot(a, "arm_r").x > 70.0
		most_images = maxi(most_images, a.afterimages.size())
	check(l_out and r_out, "both arms punch within half a second")
	check(most_images >= 4 and most_images <= a.tuning.afterimage_max, "a fan of afterimages, capped by the tuning (%d)" % most_images)
	var fading: bool = true
	for i: int in range(1, a.afterimages.size()):
		fading = fading and a.afterimage_alpha(i) <= a.afterimage_alpha(i - 1)
	check(fading, "older afterimages are fainter")
	a.stop_barrage()
	_run(a, 0.5)
	check(a.afterimages.is_empty(), "afterimages are gone after the barrage")


func test_hit_snaps_then_recovers() -> void:
	var a := _make()
	a.set_guard(true)
	_run(a, 1.0)
	var guard_torso: Vector3 = _rot(a, "torso")
	a.hit(true)
	a.step(FRAME)
	check(_rot(a, "torso").x > guard_torso.x + 8.0, "a hit from the front snaps the chest back (+X leans back) (%.1f)" % _rot(a, "torso").x)
	_run(a, 1.0)
	# Compare with the live target: the guard chest breathes, so it never sits still.
	check(_rot(a, "torso").distance_to(a.target_rotation("torso")) < 1.0, "the chest eases back to its guard pose")


## A knee or a gut shot folds the chest forward over the blow; a jab to the head throws
## it back.
func test_body_hit_folds_forward() -> void:
	var a := _make()
	a.set_guard(true)
	_run(a, 1.0)
	var guard_torso: Vector3 = _rot(a, "torso")
	a.hit_by(true, true, &"body")
	a.step(FRAME)
	check(_rot(a, "torso").x < guard_torso.x - 8.0, "a body hit folds the chest forward (-X) (%.1f)" % _rot(a, "torso").x)
	var b := _make()
	b.set_guard(true)
	_run(b, 1.0)
	b.hit_by(true, false, &"head")
	b.step(FRAME)
	check(_rot(b, "head").x > guard_torso.x, "a head hit snaps the head back")


## Barrage hits land where the barrage's data says (the chest), and every one throws
## the chest and head back (+X), never forward into the attacker (which read as a headbutt).
func test_barrage_hits_throw_back() -> void:
	var bm: MoveData = (load("res://data/combat/combat_tuning.tres") as CombatTuning).barrage
	var a := _make()
	a.set_guard(true)
	_run(a, 1.0)
	var torso0: Vector3 = _rot(a, "torso")
	var head0: Vector3 = _rot(a, "head")
	for i: int in 6:
		a.hit_by(true, false, bm.zone_for_hit(i))
		a.step(FRAME)
		check(_rot(a, "torso").x > torso0.x and _rot(a, "head").x > head0.x - 0.5,
			"barrage hit %d (%s) throws the chest and head back (torso %.1f, head %.1f)" % [i + 1, bm.zone_for_hit(i), _rot(a, "torso").x - torso0.x, _rot(a, "head").x - head0.x])
		_run(a, 0.1)


## The same zone hit three times in a row plays three different takes: straight, turned
## one way, turned the other.
func test_hit_takes_vary() -> void:
	var yaws: Array[float] = []
	for i: int in 3:
		var a := _make()
		a.set_guard(true)
		_run(a, 1.0)
		var y0: float = _rot(a, "torso").y
		for j: int in i:
			a.hit_by(true, false, &"chest")
			_run(a, 1.0)
		y0 = _rot(a, "torso").y
		a.hit_by(true, false, &"chest")
		_run(a, 0.05)
		yaws.append(_rot(a, "torso").y - y0)
	check(absf(yaws[0]) < 2.0 and yaws[1] > 3.0 and yaws[2] < -3.0,
		"three chest hits turn the chest 0, one way, then the other (%.1f, %.1f, %.1f)" % yaws)


## A punch aimed at the head lifts the striking arm above the authored pose; one aimed at
## the gut drops it.
func test_punch_aim() -> void:
	var lifts: Array[float] = []
	for aim: StringName in [&"chest", &"head", &"gut"]:
		var a := _make()
		a.set_guard(true)
		_run(a, 1.0)
		a.play_move("r", false, 5, 3, 12, aim)
		_run(a, 6.0 / 60.0)
		lifts.append(_rot(a, "arm_r").x)
	check(lifts[1] > lifts[0] + 8.0 and lifts[2] < lifts[0] - 8.0,
		"aimed jabs: head lifts the arm, gut drops it (chest %.1f, head %.1f, gut %.1f)" % lifts)


func test_hit_shows_during_hitstop() -> void:
	var a := _make()
	a.set_guard(true)
	_run(a, 1.0)
	var guard_torso: Vector3 = _rot(a, "torso")
	a.hit(true)
	a.freeze(0.15)
	a.step(FRAME)
	check(_rot(a, "torso").x > guard_torso.x + 8.0, "the recoil shows at once, even in hitstop (%.1f)" % _rot(a, "torso").x)
	var held: Vector3 = _rot(a, "torso")
	_run(a, 0.1)
	check(_rot(a, "torso").is_equal_approx(held), "then hitstop holds the recoil")


## Barrage fists land in different spots, so the afterimages fan out instead of
## stacking on the live arm.
func test_barrage_punches_spread() -> void:
	var a := _make()
	a.start_barrage()
	var aims: Array[Vector3] = []
	var was_out: bool = false
	for i: int in 40:
		a.step(FRAME)
		var out: bool = _rot(a, "arm_r").x > 60.0
		if out and not was_out:
			aims.append(_rot(a, "arm_r"))
		was_out = out
	var spread: float = 0.0
	for i: int in range(1, aims.size()):
		spread = maxf(spread, aims[i].distance_to(aims[i - 1]))
	check(aims.size() >= 3 and spread > 8.0, "right-hand barrage punches aim at different spots (%d punches, %.1f)" % [aims.size(), spread])


## Hands close into fists in guard, punches and barrages, and open again after.
func test_fists_close_to_fight() -> void:
	var a := _make()
	for side: String in ["l", "r"]:
		var hand: Node3D = a.rig["hand_" + side]
		var open_mesh := Node3D.new()
		open_mesh.name = "Mesh"
		hand.add_child(open_mesh)
		var fist := Node3D.new()
		fist.name = "Fist"
		fist.visible = false
		hand.add_child(fist)
	var closed := func(side: String) -> bool:
		var hand: Node3D = a.rig["hand_" + side]
		return (hand.get_node("Fist") as Node3D).visible and not (hand.get_node("Mesh") as Node3D).visible
	a.step(FRAME)
	check(closed.call("l") and closed.call("r"), "by default the hands stay fists, even standing")
	a.tuning = a.tuning.duplicate()
	a.tuning.open_hands_idle = true
	a.step(FRAME)
	check(not closed.call("l") and not closed.call("r"), "hands are open standing")
	a.set_guard(true)
	a.step(FRAME)
	check(closed.call("l") and closed.call("r"), "guard closes both fists")
	a.set_guard(false)
	a.step(FRAME)
	check(not closed.call("r"), "dropping the guard opens them")
	a.play_punch("r", false)
	a.step(FRAME)
	check(closed.call("r"), "a punch closes the fist")
	_run(a, 1.0)
	check(not closed.call("r"), "it opens after the punch")
	a.start_barrage()
	a.step(FRAME)
	check(closed.call("l") and closed.call("r"), "a barrage closes both fists")
	a.stop_barrage()
	_run(a, 1.0)
	a.hit_by(true, false)
	a.step(FRAME)
	check(closed.call("l") and closed.call("r"), "a hit reaction keeps fists")


func test_hit_squashes_torso() -> void:
	var a := _make()
	var mesh := Node3D.new()
	mesh.name = "Mesh"
	mesh.position = Vector3(0, 0.3, 0.05)
	(a.rig["torso"] as Node3D).add_child(mesh)
	a.hit_by(true, true)
	a.step(FRAME)
	check(mesh.scale.z < 0.9 and mesh.scale.x > 1.0, "a hit flattens the torso along the blow (z %.2f, x %.2f)" % [mesh.scale.z, mesh.scale.x])
	check(mesh.position.is_equal_approx(Vector3(0, 0.3, 0.05) * mesh.scale), "the squash keeps the torso joint in place")
	_run(a, 1.0)
	check(is_equal_approx(mesh.scale.z, 1.0) and mesh.position.is_equal_approx(Vector3(0, 0.3, 0.05)), "the torso is back to rest after the hit")


func test_looks_at_target() -> void:
	var a := _make()
	a.look_at_point(Vector3(-5.0, 0.0, -0.5))  # off to the left, a bit ahead
	_run(a, 1.5)
	var head: float = _rot(a, "head").y
	var chest: float = _rot(a, "torso").y
	check(chest > 5.0 and head > 30.0, "locked on, the chest and head turn toward the target (chest %.0f, head %.0f)" % [chest, head])
	# The test rig is flat (the head isn't the chest's child), so the head alone must
	# cover the 84 degrees and stops at its neck limit.
	check(absf(head - a.tuning.look_head_yaw) < 2.0, "the head stops at its neck limit (%.0f)" % head)
	a.stop_looking()
	_run(a, 1.5)
	check(absf(_rot(a, "head").y) < 3.0, "the head comes back when the look stops (%.1f)" % _rot(a, "head").y)
