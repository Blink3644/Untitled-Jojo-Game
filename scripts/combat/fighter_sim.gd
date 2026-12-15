class_name FighterSim
extends RefCounted
## Fight rules as pure functions over FighterState, so host and client step a fighter
## identically from the same inputs (prediction and replays depend on it), and tests
## can run them without a scene.
##
## step(): one physics tick of one fighter from its input. Starts and ends actions,
## spends and refills stamina, and says how the body may move this tick and whether a
## hit is checked. apply_hit(): the host's ruling when a hit lands.

const A := FighterState.Action


## What a fighter may do with its body this tick, and what its move does.
class StepResult:
	## Walk/sprint from the stick, scaled by speed_scale. False: knockback slides to a stop.
	var input_moves: bool = true
	var speed_scale: float = 1.0
	var can_sprint: bool = true
	var can_jump: bool = true
	## Whether the fighter may turn to its wanted facing this tick (attacks commit).
	var can_turn: bool = true
	## Set while dashing: the body moves at this horizontal velocity.
	var dashing: bool = false
	var dash_velocity: Vector3 = Vector3.ZERO
	## Set during an attack's startup: the body steps forward (facing) at this speed, m/s.
	var lunge_speed: float = 0.0
	## The move whose hit is checked this tick, or null.
	var hit_move: MoveData = null
	## Buffered presses this tick used up (the client clears its buffers for these).
	var used_light: bool = false
	var used_heavy: bool = false
	var used_dash: bool = false
	## Set by the player after moving: whether it jumped this tick.
	var jumped: bool = false


## Buttons for one tick. light/heavy/dash are buffered presses; barrage/guard/sprint are held.
class Buttons:
	var light: bool = false
	var heavy: bool = false
	var dash: bool = false
	var barrage: bool = false
	var guard: bool = false
	## Held: breathe to charge Hamon; with light or heavy, spend it.
	var breathe: bool = false
	var sprint: bool = false
	## Stick direction in world space (length 0..1), for the dash and sprint.
	var move_dir: Vector3 = Vector3.ZERO
	## Where the fighter wants to face (yaw), for a back-dash when the stick is idle.
	var face: float = 0.0


static func step(s: FighterState, b: FighterSim.Buttons, t: CombatTuning) -> StepResult:
	var r := StepResult.new()
	s.barrage_cd = maxi(0, s.barrage_cd - 1)
	s.breath_cd = maxi(0, s.breath_cd - 1)
	# Hamon fades whenever you aren't breathing (stunned or knocked out too).
	if s.action != A.BREATHE:
		s.hamon = maxi(0, s.hamon - CombatTuning.hamon_units(t.hamon_fade_per_second / Engine.physics_ticks_per_second))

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
				_regen(s, t, A.GUARD if s.action == A.BLOCKSTUN else A.NONE)
				return r
			_set_action(s, A.NONE, false)
		A.JAB, A.HEAVY, A.HAMON_STRIKE, A.HAMON_SPECIAL:
			s.frame += 1
			if s.frame >= move_of(s, t).total_frames():
				_set_action(s, A.NONE, false)
		A.BREATHE:
			s.frame += 1
			if not b.breathe:
				_set_action(s, A.NONE, false)
			elif s.frame >= t.breath_max_frames:
				# Out of breath.
				_set_action(s, A.NONE, false)
				s.breath_cd = t.winded_frames
		A.BARRAGE:
			s.frame += 1
			var past_startup: bool = s.frame > t.barrage.startup
			if s.frame >= t.barrage_max_frames or (past_startup and not b.barrage) or s.stamina <= 0:
				_set_action(s, A.NONE, false)
				s.barrage_cd = t.barrage_cooldown
		A.DASH:
			s.frame += 1
			if s.frame >= t.dash_frames:
				_set_action(s, A.NONE, false)

	# Start a new action if allowed: every one needs some stamina left. Dash first, so it
	# can always get you out.
	var free: bool = s.action == A.NONE or s.action == A.GUARD or s.action == A.BREATHE
	var has_stamina: bool = s.stamina > 0
	if b.dash and (free or _can_dash_cancel(s, t)) and has_stamina:
		_set_action(s, A.DASH, true)
		_spend(s, t, t.dash_stamina)
		if b.move_dir.length_squared() > 0.01:
			s.dash_yaw = atan2(-b.move_dir.x, -b.move_dir.z)
		else:
			s.dash_yaw = wrapf(b.face + PI, -PI, PI)
		r.used_dash = true
	elif b.heavy and b.breathe and free and has_stamina and _can_spend_hamon(s, t.hamon_special, t.hamon_special_cost):
		_set_action(s, A.HAMON_SPECIAL, true)
		_spend(s, t, t.hamon_special.stamina_cost)
		s.hamon -= CombatTuning.hamon_units(t.hamon_special_cost)
		r.used_heavy = true
	elif b.light and b.breathe and free and has_stamina and _can_spend_hamon(s, t.hamon_strike, t.hamon_strike_cost):
		_set_action(s, A.HAMON_STRIKE, true)
		_spend(s, t, t.hamon_strike.stamina_cost)
		s.hamon -= CombatTuning.hamon_units(t.hamon_strike_cost)
		r.used_light = true
	elif b.heavy and free and has_stamina and t.heavy != null:
		_set_action(s, A.HEAVY, true)
		_spend(s, t, t.heavy.stamina_cost)
		r.used_heavy = true
	elif b.light and has_stamina and t.jabs.size() > 0 and (free or _can_chain(s, t)):
		var next: int = s.combo + 1 if s.action == A.JAB else 0
		_set_action(s, A.JAB, true)
		s.combo = next
		_spend(s, t, move_of(s, t).stamina_cost)
		r.used_light = true
	elif b.barrage and free and has_stamina and s.barrage_cd == 0 and t.barrage != null:
		_set_action(s, A.BARRAGE, true)
	elif b.guard and (s.action == A.NONE or s.action == A.BREATHE):
		_set_action(s, A.GUARD, true)
	elif not b.guard and s.action == A.GUARD:
		_set_action(s, A.NONE, false)
	elif b.breathe and s.action == A.NONE and s.breath_cd == 0 and t.breath_max_frames > 0:
		_set_action(s, A.BREATHE, true)

	# What the body may do.
	var moving: bool = b.move_dir.length_squared() > 0.01
	if s.action == A.BREATHE:
		s.hamon = mini(CombatTuning.hamon_units(t.max_hamon), s.hamon + CombatTuning.hamon_units(t.hamon_charge_per_second / Engine.physics_ticks_per_second))
	match s.action:
		A.NONE:
			if b.sprint and moving and s.stamina > 0:
				_spend(s, t, t.sprint_stamina_per_second / Engine.physics_ticks_per_second)
			else:
				_regen(s, t, A.NONE)
			r.can_sprint = s.stamina > 0
		A.GUARD:
			r.speed_scale = t.guard_move_scale
			r.can_sprint = false
			r.can_jump = false
			_regen(s, t, A.GUARD)
		A.DASH:
			# Burst, then a short recovery at a crawl.
			r.dashing = s.frame < t.dash_move_frames
			r.speed_scale = t.dash_recovery_speed_scale
			r.dash_velocity = Basis(Vector3.UP, s.dash_yaw) * Vector3(0.0, 0.0, -t.dash_speed)
			r.can_sprint = false
			r.can_jump = false
			r.can_turn = false
		A.BREATHE:
			r.speed_scale = t.breathe_move_scale
			r.can_sprint = false
			r.can_jump = false
			_regen(s, t, A.NONE)
		A.JAB, A.HEAVY, A.BARRAGE, A.HAMON_STRIKE, A.HAMON_SPECIAL:
			var m: MoveData = move_of(s, t)
			r.speed_scale = m.move_speed_scale
			r.can_sprint = false
			r.can_jump = false
			r.can_turn = s.frame < m.tracking_frames
			if m.lunge > 0.0 and m.startup > 0 and s.frame < m.startup:
				r.lunge_speed = m.lunge * Engine.physics_ticks_per_second / m.startup
			if m.hits_on_frame(s.frame):
				r.hit_move = m
				if s.action == A.BARRAGE:
					_spend(s, t, m.stamina_cost)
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
		A.HAMON_STRIKE:
			return t.hamon_strike
		A.HAMON_SPECIAL:
			return t.hamon_special
	return null


## Whether hits pass through the fighter right now (the dash's i-frames).
static func is_invulnerable(s: FighterState, t: CombatTuning) -> bool:
	return s.action == A.DASH and s.frame >= t.dash_iframe_start and s.frame < t.dash_iframe_end


## Outcome of apply_hit, for effects.
enum HitResult { IGNORED, HIT, BLOCKED, GUARD_BROKEN, KO, DODGED }


## The host's ruling on a hit. `from_front`: the attacker is inside the target's guard
## angle. Sets the target's action, stun, stamina and hp; returns what happened and the damage.
static func apply_hit(target: FighterState, m: MoveData, from_front: bool, t: CombatTuning) -> Dictionary:
	if target.action == A.KO:
		return {"result": HitResult.IGNORED, "damage": 0, "blocked": false}
	if is_invulnerable(target, t):
		return {"result": HitResult.DODGED, "damage": 0, "blocked": false}
	if target.action == A.BARRAGE:
		target.barrage_cd = t.barrage_cooldown
	var result: HitResult = HitResult.HIT
	var damage: int = m.damage
	var blocked: bool = false
	if target.is_guarding() and from_front:
		target.stamina = maxi(0, target.stamina - CombatTuning.stamina_units(m.damage * t.guard_stamina_per_damage))
		target.stamina_delay = t.stamina_regen_delay
		if m.guard_break or target.stamina == 0:
			result = HitResult.GUARD_BROKEN
			_set_action(target, A.GUARD_BROKEN, true)
			target.stun = t.guard_broken_frames
			if not m.guard_break:
				damage = roundi(m.damage * m.chip)
		else:
			result = HitResult.BLOCKED
			blocked = true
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
	return {"result": result, "damage": damage, "blocked": blocked}


## Back to a fresh round.
static func reset(s: FighterState, t: CombatTuning) -> void:
	_set_action(s, A.NONE, true)
	s.hp = t.max_hp
	s.stamina = CombatTuning.stamina_units(t.max_stamina)
	s.stamina_delay = 0
	s.barrage_cd = 0
	s.combo = 0
	s.stun = 0
	s.hamon = 0
	s.breath_cd = 0


## Dashing out of an attack once its hits are done (the flow Elijah asked for).
static func _can_dash_cancel(s: FighterState, t: CombatTuning) -> bool:
	if not t.dash_cancels_recovery:
		return false
	if s.action == A.BARRAGE:
		return s.frame > t.barrage.startup
	var m: MoveData = move_of(s, t)
	return m != null and s.frame >= m.startup + m.active


static func _can_spend_hamon(s: FighterState, m: MoveData, cost: float) -> bool:
	return m != null and s.hamon >= CombatTuning.hamon_units(cost)


static func _can_chain(s: FighterState, t: CombatTuning) -> bool:
	return s.action == A.JAB and s.frame >= t.combo_cancel_frame and s.combo < t.jabs.size() - 1


static func _spend(s: FighterState, t: CombatTuning, points: float) -> void:
	s.stamina = maxi(0, s.stamina - CombatTuning.stamina_units(points))
	s.stamina_delay = t.stamina_regen_delay


## Refills stamina after the delay; `as_action` GUARD refills slower.
static func _regen(s: FighterState, t: CombatTuning, as_action: FighterState.Action) -> void:
	if s.stamina_delay > 0:
		s.stamina_delay -= 1
		return
	var per_second: float = t.stamina_regen * (t.guard_regen_scale if as_action == A.GUARD else 1.0)
	s.stamina = mini(CombatTuning.stamina_units(t.max_stamina), s.stamina + CombatTuning.stamina_units(per_second / Engine.physics_ticks_per_second))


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
	r.can_turn = false


## Whether a hit from an attacker at `attacker_pos` facing `attacker_yaw` reaches a
## target standing at `target_pos` (both at the feet). Checks a sphere `reach` metres in
## front of the attacker against the target's body (CombatTuning.body_radius / body_height).
static func in_reach(attacker_pos: Vector3, attacker_yaw: float, m: MoveData, target_pos: Vector3, t: CombatTuning) -> bool:
	var forward: Vector3 = Basis(Vector3.UP, attacker_yaw) * Vector3.FORWARD
	var point: Vector3 = attacker_pos + forward * m.reach
	var flat := Vector2(target_pos.x - point.x, target_pos.z - point.z)
	if flat.length() > m.radius + t.body_radius:
		return false
	return absf(target_pos.y - attacker_pos.y) < t.body_height


## Whether an attacker at `attacker_pos` is in front of a target facing `target_yaw`,
## within `angle_deg` either side.
static func is_in_front(target_pos: Vector3, target_yaw: float, attacker_pos: Vector3, angle_deg: float) -> bool:
	var to_attacker := Vector3(attacker_pos.x - target_pos.x, 0.0, attacker_pos.z - target_pos.z)
	if to_attacker.length_squared() < 0.0001:
		return true
	var forward: Vector3 = Basis(Vector3.UP, target_yaw) * Vector3.FORWARD
	return forward.dot(to_attacker.normalized()) >= cos(deg_to_rad(angle_deg))
