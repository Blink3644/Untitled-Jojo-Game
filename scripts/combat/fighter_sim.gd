class_name FighterSim
extends RefCounted
## Fight rules as pure functions over FighterState, so host and client step a fighter
## identically from the same inputs (prediction and replays depend on it), and tests
## can run them without a scene.
##
## step(): one physics tick of one fighter from its input. Starts and ends actions,
## counts cooldowns, and says how the body may move this tick and whether a hit is
## checked. apply_hit(): the host's ruling when a hit lands.

const A := FighterState.Action


## What a fighter may do with its body this tick, and what its move does.
class StepResult:
	## Walk/sprint from the stick, scaled by speed_scale. False: knockback slides to a stop.
	var input_moves: bool = true
	var speed_scale: float = 1.0
	var can_sprint: bool = true
	var can_jump: bool = true
	## Set while dashing: the body moves at this horizontal velocity.
	var dashing: bool = false
	var dash_velocity: Vector3 = Vector3.ZERO
	## The move whose hit is checked this tick, or null.
	var hit_move: MoveData = null
	## Buffered presses this tick used up (the client clears its buffers for these).
	var used_light: bool = false
	var used_heavy: bool = false
	var used_dash: bool = false
	## Set by the player after moving: whether it jumped this tick.
	var jumped: bool = false


## Buttons for one tick. light/heavy/dash are buffered presses; barrage/guard are held.
class Buttons:
	var light: bool = false
	var heavy: bool = false
	var dash: bool = false
	var barrage: bool = false
	var guard: bool = false
	## Stick direction in world space (unit or zero), for the dash.
	var move_dir: Vector3 = Vector3.ZERO
	## Where the fighter faces (yaw), for a back-dash when the stick is idle.
	var face: float = 0.0


static func step(s: FighterState, b: Buttons, t: CombatTuning) -> StepResult:
	var r := StepResult.new()
	s.dash_cd = maxi(0, s.dash_cd - 1)
	s.barrage_cd = maxi(0, s.barrage_cd - 1)

	# Advance the current action and end it when it runs out.
	match s.action:
		A.KO:
			s.frame += 1
			_freeze(r)
			return r
		A.HITSTUN, A.BLOCKSTUN, A.GUARD_BROKEN:
			s.frame += 1
			if s.frame < s.stun:
				_freeze(r)
				return r
			_set_action(s, A.NONE, false)
		A.JAB, A.HEAVY:
			s.frame += 1
			if s.frame >= move_of(s, t).total_frames():
				_set_action(s, A.NONE, false)
		A.BARRAGE:
			s.frame += 1
			var past_startup: bool = s.frame > t.barrage.startup
			if s.frame >= t.barrage_max_frames or (past_startup and not b.barrage):
				_set_action(s, A.NONE, false)
				s.barrage_cd = t.barrage_cooldown
		A.DASH:
			s.frame += 1
			if s.frame >= t.dash_frames:
				_set_action(s, A.NONE, false)

	# Start a new action if allowed. Dash first, so it can always get you out.
	var free: bool = s.action == A.NONE or s.action == A.GUARD
	if b.dash and free and s.dash_cd == 0:
		_set_action(s, A.DASH, true)
		s.dash_cd = t.dash_cooldown
		if b.move_dir.length_squared() > 0.01:
			s.dash_yaw = atan2(-b.move_dir.x, -b.move_dir.z)
		else:
			s.dash_yaw = wrapf(b.face + PI, -PI, PI)
		r.used_dash = true
	elif b.heavy and free and t.heavy != null:
		_set_action(s, A.HEAVY, true)
		r.used_heavy = true
	elif b.light and t.jabs.size() > 0 and (free or _can_chain(s, t)):
		var next: int = s.combo + 1 if s.action == A.JAB else 0
		_set_action(s, A.JAB, true)
		s.combo = next
		r.used_light = true
	elif b.barrage and free and s.barrage_cd == 0 and t.barrage != null:
		_set_action(s, A.BARRAGE, true)
	elif b.guard and s.action == A.NONE:
		_set_action(s, A.GUARD, true)
	elif not b.guard and s.action == A.GUARD:
		_set_action(s, A.NONE, false)

	# What the body may do.
	match s.action:
		A.NONE:
			pass
		A.GUARD:
			r.speed_scale = t.guard_move_scale
			r.can_sprint = false
			r.can_jump = false
		A.DASH:
			r.dashing = true
			r.dash_velocity = Basis(Vector3.UP, s.dash_yaw) * Vector3(0.0, 0.0, -t.dash_speed)
			r.can_sprint = false
			r.can_jump = false
		A.JAB, A.HEAVY, A.BARRAGE:
			var m: MoveData = move_of(s, t)
			r.speed_scale = m.move_speed_scale
			r.can_sprint = false
			r.can_jump = false
			if m.hits_on_frame(s.frame):
				r.hit_move = m
	return r


## The MoveData of the attack in progress, or null.
static func move_of(s: FighterState, t: CombatTuning) -> MoveData:
	match s.action:
		A.JAB:
			return t.jabs[clampi(s.combo, 0, t.jabs.size() - 1)]
		A.HEAVY:
			return t.heavy
		A.BARRAGE:
			return t.barrage
	return null


## Outcome of apply_hit, for effects.
enum HitResult { IGNORED, HIT, BLOCKED, GUARD_BROKEN, KO }


## The host's ruling on a hit. `from_front`: the attacker is inside the target's guard
## angle. Sets the target's action, stun and hp; returns what happened and the damage.
static func apply_hit(target: FighterState, m: MoveData, from_front: bool, t: CombatTuning) -> Dictionary:
	if target.action == A.KO:
		return {"result": HitResult.IGNORED, "damage": 0}
	if target.action == A.BARRAGE:
		target.barrage_cd = t.barrage_cooldown
	var result: HitResult = HitResult.HIT
	var damage: int = m.damage
	if target.is_guarding() and from_front:
		if m.guard_break:
			result = HitResult.GUARD_BROKEN
			_set_action(target, A.GUARD_BROKEN, true)
			target.stun = t.guard_broken_frames
		else:
			result = HitResult.BLOCKED
			damage = roundi(m.damage * m.chip)
			_set_action(target, A.BLOCKSTUN, true)
			target.stun = m.blockstun
	else:
		_set_action(target, A.HITSTUN, true)
		target.stun = m.hitstun
	target.hp = maxi(0, target.hp - damage)
	if target.hp == 0:
		result = HitResult.KO
		_set_action(target, A.KO, true)
	return {"result": result, "damage": damage}


## Back to a fresh round.
static func reset(s: FighterState, t: CombatTuning) -> void:
	_set_action(s, A.NONE, true)
	s.hp = t.max_hp
	s.dash_cd = 0
	s.barrage_cd = 0
	s.combo = 0
	s.stun = 0


static func _can_chain(s: FighterState, t: CombatTuning) -> bool:
	return s.action == A.JAB and s.frame >= t.combo_cancel_frame and s.combo < t.jabs.size() - 1


static func _set_action(s: FighterState, action: FighterState.Action, counts: bool) -> void:
	s.action = action
	s.frame = 0
	if action != A.JAB:
		s.combo = 0
	if counts:
		s.serial += 1


static func _freeze(r: StepResult) -> void:
	r.input_moves = false
	r.can_sprint = false
	r.can_jump = false


## Whether a hit from an attacker at `attacker_pos` facing `attacker_yaw` reaches a
## target standing at `target_pos` (both at the feet). Checks a sphere `reach` metres in
## front of the attacker against the target's body (a 0.4 m radius, 1.8 m tall capsule).
static func in_reach(attacker_pos: Vector3, attacker_yaw: float, m: MoveData, target_pos: Vector3) -> bool:
	var forward: Vector3 = Basis(Vector3.UP, attacker_yaw) * Vector3.FORWARD
	var point: Vector3 = attacker_pos + forward * m.reach
	var flat := Vector2(target_pos.x - point.x, target_pos.z - point.z)
	if flat.length() > m.radius + 0.4:
		return false
	return absf(target_pos.y - attacker_pos.y) < 1.8


## Whether an attacker at `attacker_pos` is in front of a target facing `target_yaw`,
## within `angle_deg` either side.
static func is_in_front(target_pos: Vector3, target_yaw: float, attacker_pos: Vector3, angle_deg: float) -> bool:
	var to_attacker := Vector3(attacker_pos.x - target_pos.x, 0.0, attacker_pos.z - target_pos.z)
	if to_attacker.length_squared() < 0.0001:
		return true
	var forward: Vector3 = Basis(Vector3.UP, target_yaw) * Vector3.FORWARD
	return forward.dot(to_attacker.normalized()) >= cos(deg_to_rad(angle_deg))
