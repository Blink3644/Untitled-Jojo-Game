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
## Fight frames per second of game time. Fixed, so a slowed-down game (--slowmo) still
## steps the fight at the same rate per game second.
const TICK_RATE: int = 60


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
	var used_kick: bool = false
	var used_dash: bool = false
	var used_grab: bool = false
	var used_special: bool = false
	## Set when a caught fighter breaks the grab this tick (it is already in blockstun);
	## the host then lets go of the thrower and pushes both apart (Arena.break_throw).
	var broke_free: bool = false
	## Set by the player after moving: whether it jumped this tick.
	var jumped: bool = false
	## How fast the fighter's time runs this tick: 1, or less in slow time. The body's
	## speeds are in fight time, so the player moves it this much slower.
	var time_rate: float = 1.0


## Buttons for one tick. light/heavy/dash are buffered presses; barrage/guard/sprint are held.
class Buttons:
	var light: bool = false
	var heavy: bool = false
	var dash: bool = false
	## Buffered press: grab (beats a guard, loses to strikes), or break a grab just caught in.
	var grab: bool = false
	## Buffered press: a front kick, or a low kick with the stick held away from the facing.
	var kick: bool = false
	## Buffered press: the special move (Donut), when it's off cooldown.
	var special: bool = false
	var barrage: bool = false
	var guard: bool = false
	## Held: breathe to charge Hamon (attacks spend it whenever the meter is high enough).
	var breathe: bool = false
	var sprint: bool = false
	## The stick as pressed, camera-relative (y > 0 is back, toward the camera).
	var stick: Vector2 = Vector2.ZERO
	## Stick direction in world space (length 0..1), for the dash and sprint.
	var move_dir: Vector3 = Vector3.ZERO
	## Where the fighter wants to face (yaw), for a back-dash when the stick is idle.
	var face: float = 0.0


static func step(s: FighterState, b: FighterSim.Buttons, t: CombatTuning) -> StepResult:
	var r := StepResult.new()
	_track_barrage_taps(s, b, t)
	if s.slow_in > 0:
		s.slow_in -= 1
		if s.slow_in == 0:
			if s.slow == 0:
				s.time_acc = 0
			s.slow = t.slow_ticks
	# Slow time (perfect block / perfect dash): only some ticks advance the fight; on the
	# others the body keeps moving, slowed, but nothing starts, ends, hits or refills.
	if s.slow > 0:
		s.slow -= 1
		r.time_rate = t.slow_rate_percent / 100.0
		s.time_acc += t.slow_rate_percent
		if s.time_acc < 100:
			_body(s, b, t, r)
			return r
		s.time_acc -= 100
	else:
		s.time_acc = 0
	s.barrage_cd = maxi(0, s.barrage_cd - 1)
	s.breath_cd = maxi(0, s.breath_cd - 1)
	s.dash_grace = maxi(0, s.dash_grace - 1)
	s.rush_answer = maxi(0, s.rush_answer - 1)
	s.special_cd = maxi(0, s.special_cd - 1)
	_track_guard_button(s, b, t)
	# Hamon fades whenever you aren't breathing (stunned or knocked out too).
	if s.action != A.BREATHE:
		s.hamon = maxi(0, s.hamon - CombatTuning.hamon_units(t.hamon_fade_per_second / TICK_RATE))

	# Advance the current action and end it when it runs out.
	match s.action:
		A.KO:
			s.frame += 1
			_body(s, b, t, r)
			return r
		A.HITSTUN, A.BLOCKSTUN, A.GUARD_BROKEN, A.STAGGERED, A.KNOCKDOWN:
			s.frame += 1
			if s.frame < s.stun:
				if s.action == A.BLOCKSTUN and s.rush_answer > 0 and b.barrage and s.barrage_cd == 0 and s.stamina > 0 and t.barrage != null:
					# Answering a blocked barrage with your own: the two meet in a clash.
					_set_action(s, A.BARRAGE, true)
				else:
					_body(s, b, t, r)
					_regen(s, t, A.GUARD if s.action == A.BLOCKSTUN else A.NONE)
					return r
			else:
				_set_action(s, A.NONE, false)
		A.JAB, A.HEAVY, A.HAMON_STRIKE, A.HAMON_SPECIAL, A.DASH_JAB, A.DASH_HEAVY, A.GRAB, A.BARRAGE_FINISHER, A.FRONT_KICK, A.LOW_KICK, A.ROUND_KICK, A.DONUT:
			s.frame += 1
			if s.frame >= move_of(s, t).total_frames():
				_set_action(s, A.NONE, false)
		A.THROWING:
			# Holding a caught fighter: the knee, then the throw, at fixed frames. The host
			# applies both to whoever it is holding (Arena.resolve_throw).
			s.frame += 1
			if s.frame == t.throw_knee_frame:
				r.hit_move = t.throw_knee
			elif s.frame == t.throw_frame:
				r.hit_move = t.throw_finish
			if s.frame >= t.throw_total_frames:
				_set_action(s, A.NONE, false)
			else:
				_body(s, b, t, r)
				return r
		A.DONUT_HOLD:
			# Fist through the victim's gut: it goes in, hangs there, then is ripped out.
			# The host applies both to whoever is impaled (Arena.resolve_throw).
			s.frame += 1
			if s.frame == t.donut_impale_frame:
				r.hit_move = t.donut_impale
			elif s.frame == t.donut_rip_tick():
				r.hit_move = t.donut_rip
			if s.frame >= t.donut_end_tick():
				_set_action(s, A.NONE, false)
			else:
				_body(s, b, t, r)
				return r
		A.IMPALED:
			# No break: once the fist is through, it's through. Let go if the rip never comes.
			s.frame += 1
			if s.frame >= s.stun:
				_set_action(s, A.NONE, false)
			_body(s, b, t, r)
			return r
		A.GRABBED:
			s.frame += 1
			if s.frame <= s.break_until and b.grab:
				# Broke free in time: both are pushed apart, no damage.
				break_throw(s, t)
				r.broke_free = true
				r.used_grab = true
			elif s.frame >= s.stun:
				# The host's throw never came (thrower knocked away): let go.
				_set_action(s, A.NONE, false)
			_body(s, b, t, r)
			return r
		A.BREATHE:
			s.frame += 1
			if not b.breathe:
				_set_action(s, A.NONE, false)
			elif s.frame >= t.breath_max_frames:
				# Out of breath.
				_set_action(s, A.NONE, false)
				s.breath_cd = t.winded_frames
		A.BARRAGE, A.DASH_BARRAGE:
			s.frame += 1
			var past_startup: bool = s.frame > move_of(s, t).startup
			if s.frame >= t.barrage_max_frames or (past_startup and not b.barrage) or s.stamina <= 0:
				# Let go (or held to the end): one last, harder punch. Out of stamina: none.
				if s.stamina > 0 and t.barrage_finisher != null:
					_set_action(s, A.BARRAGE_FINISHER, true)
				else:
					_set_action(s, A.NONE, false)
				s.barrage_cd = t.barrage_cooldown
		A.DASH:
			s.frame += 1
			if s.frame >= t.dash_frames:
				_set_action(s, A.NONE, false)
				s.dash_grace = t.dash_attack_grace
		A.GUARD:
			s.frame += 1
		A.CLASH:
			s.frame += 1
			# The host ends the clash with its ruling; this only lets go if that never comes.
			if s.frame >= t.clash_frames + t.clash_ruling_timeout:
				_set_action(s, A.NONE, false)
				s.barrage_cd = t.barrage_cooldown

	# Start a new action if allowed: every one needs some stamina left. Dash first, so it
	# can always get you out. Hamon is banked: a fresh heavy or jab spends the meter on its
	# Hamon version whenever there's enough, breathing or not. Dash attacks stay dash
	# attacks, so a dash in never loses its lunge to the meter.
	var free: bool = s.action == A.NONE or s.action == A.GUARD or s.action == A.BREATHE
	var has_stamina: bool = s.stamina > 0
	# Late in a dash, or just after it, attacks come out as their dash versions.
	var from_dash: bool = (s.action == A.DASH and s.frame >= t.dash_attack_from) or (s.action == A.NONE and s.dash_grace > 0)
	if b.dash and (free or _can_dash_cancel(s, t)) and has_stamina:
		if s.is_barrage():
			s.barrage_cd = t.barrage_cooldown
		_set_action(s, A.DASH, true)
		_spend(s, t, t.dash_stamina)
		if b.move_dir.length_squared() > 0.01:
			s.dash_yaw = atan2(-b.move_dir.x, -b.move_dir.z)
		else:
			s.dash_yaw = wrapf(b.face + PI, -PI, PI)
		r.used_dash = true
	elif b.special and free and has_stamina and can_donut(s, t):
		_set_action(s, A.DONUT, true)
		_spend(s, t, t.donut_stamina)
		s.special_cd = t.donut_cooldown
		r.used_special = true
	elif b.grab and free and has_stamina and t.grab != null:
		_set_action(s, A.GRAB, true)
		_spend(s, t, t.grab_stamina)
		r.used_grab = true
	elif b.heavy and free and not from_dash and has_stamina and _can_spend_hamon(s, t.hamon_special, t.hamon_special_cost):
		_set_action(s, A.HAMON_SPECIAL, true)
		_spend(s, t, t.hamon_special.stamina_cost)
		s.hamon -= CombatTuning.hamon_units(t.hamon_special_cost)
		r.used_heavy = true
	elif b.light and free and not from_dash and has_stamina and _can_spend_hamon(s, t.hamon_strike, t.hamon_strike_cost):
		_set_action(s, A.HAMON_STRIKE, true)
		_spend(s, t, t.hamon_strike.stamina_cost)
		s.hamon -= CombatTuning.hamon_units(t.hamon_strike_cost)
		r.used_light = true
	elif b.heavy and from_dash and has_stamina and t.dash_heavy != null:
		_set_action(s, A.DASH_HEAVY, true)
		_spend(s, t, t.dash_heavy.stamina_cost)
		r.used_heavy = true
	elif b.light and from_dash and has_stamina and t.dash_jab != null:
		_set_action(s, A.DASH_JAB, true)
		_spend(s, t, t.dash_jab.stamina_cost)
		r.used_light = true
	elif b.barrage and from_dash and has_stamina and s.barrage_cd == 0 and t.dash_barrage != null:
		_set_action(s, A.DASH_BARRAGE, true)
	elif b.kick and free and has_stamina and t.front_kick != null and t.low_kick != null:
		var kick: int = A.FRONT_KICK
		if is_holding_back(b, t):
			kick = A.LOW_KICK
		elif is_holding_forward(b, t) and t.round_kick != null:
			kick = A.ROUND_KICK
		_set_action(s, kick, true)
		_spend(s, t, move_of(s, t).stamina_cost)
		r.used_kick = true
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

	# Stamina and Hamon for this frame.
	var moving: bool = b.move_dir.length_squared() > 0.01
	match s.action:
		A.NONE:
			if b.sprint and moving and s.stamina > 0:
				_spend(s, t, t.sprint_stamina_per_second / TICK_RATE)
			else:
				_regen(s, t, A.NONE)
		A.GUARD:
			_regen(s, t, A.GUARD)
		A.BREATHE:
			s.hamon = mini(CombatTuning.hamon_units(t.max_hamon), s.hamon + CombatTuning.hamon_units(t.hamon_charge_per_second / TICK_RATE))
			_regen(s, t, A.NONE)
	_body(s, b, t, r)
	# The hit, if this frame has one.
	var m: MoveData = move_of(s, t)
	if m != null and m.hits_on_frame(s.frame):
		r.hit_move = m
		if s.is_barrage():
			_spend(s, t, m.stamina_cost)
	return r


## What the body may do this tick, from the state alone (changes nothing, so slow time
## can call it on the ticks that don't advance the fight).
static func _body(s: FighterState, b: FighterSim.Buttons, t: CombatTuning, r: StepResult) -> void:
	match s.action:
		A.KO, A.HITSTUN, A.BLOCKSTUN, A.GUARD_BROKEN, A.STAGGERED, A.CLASH, A.THROWING, A.GRABBED, A.KNOCKDOWN, A.DONUT_HOLD, A.IMPALED:
			_freeze(r)
		A.NONE:
			r.can_sprint = s.stamina > 0
		A.GUARD:
			r.speed_scale = t.guard_move_scale
			r.can_sprint = false
			r.can_jump = false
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
		_:
			var m: MoveData = move_of(s, t)
			if m == null:
				return
			r.speed_scale = m.move_speed_scale
			r.can_sprint = false
			r.can_jump = false
			r.can_turn = s.frame < m.tracking_frames
			var lunge_frames: int = m.lunge_length()
			if m.lunge > 0.0 and lunge_frames > 0 and s.frame < lunge_frames:
				r.lunge_speed = m.lunge * TICK_RATE / lunge_frames


## In a clash, counts taps of the barrage button: each press counts, at most one every
## clash_tap_min_ticks (real ticks, so slow time doesn't lose taps). The host counts them
## from the held button it receives, so a client can't claim taps it didn't make.
static func _track_barrage_taps(s: FighterState, b: FighterSim.Buttons, t: CombatTuning) -> void:
	s.tap_cd = maxi(0, s.tap_cd - 1)
	var pressed: bool = b.barrage and s.barrage_held == 0
	s.barrage_held = 1 if b.barrage else 0
	if pressed and s.action == A.CLASH and s.tap_cd == 0:
		s.clash_taps = mini(s.clash_taps + 1, 999)
		s.tap_cd = t.clash_tap_min_ticks


## Tracks how long guard has been held, and the perfect-block window of each new press.
static func _track_guard_button(s: FighterState, b: FighterSim.Buttons, t: CombatTuning) -> void:
	s.guard_cd = maxi(0, s.guard_cd - 1)
	if b.guard:
		if s.guard_age == 0:
			s.parry_window = t.perfect_block_frames if s.guard_cd == 0 else t.perfect_block_spam_frames
		s.guard_age = mini(s.guard_age + 1, 999)
	else:
		if s.guard_age > 0:
			s.guard_cd = t.guard_spam_frames
		s.guard_age = 0


## The MoveData of the attack in progress, or null.
static func move_of(s: FighterState, t: CombatTuning) -> MoveData:
	match s.action:
		A.JAB:
			return t.jabs[clampi(s.combo, 0, t.jabs.size() - 1)]
		A.HEAVY:
			return t.heavy
		A.BARRAGE:
			return t.barrage
		A.DASH_BARRAGE:
			return t.dash_barrage
		A.DASH_JAB:
			return t.dash_jab
		A.DASH_HEAVY:
			return t.dash_heavy
		A.HAMON_STRIKE:
			return t.hamon_strike
		A.HAMON_SPECIAL:
			return t.hamon_special
		A.GRAB:
			return t.grab
		A.BARRAGE_FINISHER:
			return t.barrage_finisher
		A.FRONT_KICK:
			return t.front_kick
		A.LOW_KICK:
			return t.low_kick
		A.ROUND_KICK:
			return t.round_kick
		A.DONUT:
			return t.donut
	return null


## Whether the stick is pulled back, toward the camera (S, or the stick down): the low
## kick's input. Camera-relative, so it reads the same locked on (away from the target)
## or not (where the facing follows the stick).
static func is_holding_back(b: FighterSim.Buttons, t: CombatTuning) -> bool:
	return b.stick.y > t.kick_back_threshold


## Whether the stick is pushed forward (W, or the stick up): the heavy round kick's input.
static func is_holding_forward(b: FighterSim.Buttons, t: CombatTuning) -> bool:
	return b.stick.y < -t.kick_forward_threshold


## Whether hits pass through the fighter right now (the dash's i-frames).
static func is_invulnerable(s: FighterState, t: CombatTuning) -> bool:
	return s.action == A.DASH and s.frame >= t.dash_iframe_start and s.frame < t.dash_iframe_end


## Outcome of apply_hit, for effects. New values go at the end (sent as numbers).
enum HitResult { IGNORED, HIT, BLOCKED, GUARD_BROKEN, KO, DODGED, PERFECT_BLOCK, PERFECT_DODGE, GRAB_CAUGHT, THROW_BREAK }


## The host's ruling on a hit. `from_front`: the attacker is inside the target's guard
## angle. Sets the target's action, stun, stamina and hp; returns what happened and the damage.
## On PERFECT_BLOCK the host also staggers the attacker (apply_parried), on PERFECT_DODGE
## it ends the attacker's move (apply_dodged), and on PERFECT_BLOCK
## and PERFECT_DODGE, starts slow time for everyone (start_slow).
static func apply_hit(target: FighterState, m: MoveData, from_front: bool, t: CombatTuning) -> Dictionary:
	if target.action == A.KO or target.action == A.KNOCKDOWN:
		return {"result": HitResult.IGNORED, "damage": 0, "blocked": false}
	if is_invulnerable(target, t):
		var perfect: bool = target.frame < t.perfect_dash_frames
		return {"result": HitResult.PERFECT_DODGE if perfect else HitResult.DODGED, "damage": 0, "blocked": false}
	if is_perfect_guard(target) and from_front:
		target.stamina = mini(CombatTuning.stamina_units(t.max_stamina), target.stamina + CombatTuning.stamina_units(t.perfect_block_stamina_refund))
		return {"result": HitResult.PERFECT_BLOCK, "damage": 0, "blocked": true}
	if target.is_barrage() or target.action == A.CLASH:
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
			if m.hit_interval > 0 and t.barrage_answer_from_block:
				target.rush_answer = m.blockstun + 1
			damage = roundi(m.damage * m.chip)
			_set_action(target, A.BLOCKSTUN, true)
			target.stun = m.blockstun
	elif m.knockdown:
		_set_action(target, A.KNOCKDOWN, true)
		target.stun = t.knockdown_frames
	else:
		_set_action(target, A.HITSTUN, true)
		target.stun = m.hitstun
	target.hp = maxi(0, target.hp - damage)
	if target.hp == 0:
		result = HitResult.KO
		_set_action(target, A.KO, true)
	return {"result": result, "damage": damage, "blocked": blocked}


## Whether a hit landing now would be perfectly blocked: guarding, with the guard pressed
## within its window (FighterState.parry_window).
static func is_perfect_guard(s: FighterState) -> bool:
	return s.action == A.GUARD and s.guard_age > 0 and s.guard_age <= s.parry_window


## Host: the attacker's swing was perfectly blocked. It reels, open to a punish.
static func apply_parried(attacker: FighterState, t: CombatTuning) -> void:
	_stagger(attacker, t, t.parry_stagger_frames)


## Host: the attacker's swing was perfectly dashed through. The move ends (a barrage
## stops too) and it's left open while the dodger comes back to punish.
static func apply_dodged(attacker: FighterState, t: CombatTuning) -> void:
	_stagger(attacker, t, t.perfect_dodge_stagger_frames)


static func _stagger(attacker: FighterState, t: CombatTuning, frames: int) -> void:
	if attacker.action == A.KO:
		return
	if attacker.is_barrage():
		attacker.barrage_cd = t.barrage_cooldown
	_set_action(attacker, A.STAGGERED, true)
	attacker.stun = frames


## Host: slow time starts (or restarts) for this fighter in `delay` physics ticks (0: now).
## Call it on every fighter at once with the same delay, so they stay in step.
static func start_slow(s: FighterState, t: CombatTuning, delay: int = 0) -> void:
	if t.slow_ticks <= 0 or t.slow_rate_percent >= 100:
		return
	if delay > 0:
		s.slow_in = delay
		return
	s.slow_in = 0
	if s.slow == 0:
		s.time_acc = 0
	s.slow = t.slow_ticks


## Ticks to hold slow time back: one round trip to the slowest client plus a tick, so
## every client hears of it before it starts (see CombatTuning.slow_max_delay).
static func slow_time_delay(pings_ms: Array, t: CombatTuning) -> int:
	var worst: int = 0
	for ping: Variant in pings_ms:
		worst = maxi(worst, int(ping))
	var ticks: int = ceili(worst / 1000.0 * TICK_RATE) + 1
	return mini(ticks, roundi(t.slow_max_delay * TICK_RATE))


## How fast this fighter's time runs now (1 normally, less in slow time). For drawing.
static func time_rate(s: FighterState, t: CombatTuning) -> float:
	return t.slow_rate_percent / 100.0 if s.slow > 0 else 1.0


## Whether two barrages lock into a clash: both going (startup counts), close, and aimed
## at each other.
static func can_clash(a: FighterState, a_pos: Vector3, a_yaw: float, b: FighterState, b_pos: Vector3, b_yaw: float, t: CombatTuning) -> bool:
	if not a.is_barrage() or not b.is_barrage():
		return false
	if Vector2(a_pos.x - b_pos.x, a_pos.z - b_pos.z).length() > t.clash_distance or absf(a_pos.y - b_pos.y) > t.body_height:
		return false
	return is_in_front(a_pos, a_yaw, b_pos, t.clash_angle_deg) and is_in_front(b_pos, b_yaw, a_pos, t.clash_angle_deg)


## Host: this fighter's barrage met another one. Both are locked in until the ruling.
static func start_clash(s: FighterState) -> void:
	_set_action(s, A.CLASH, true)
	s.clash_taps = 0
	s.stun = 0


## Whether this fighter's clash has run its length and waits for the host's ruling.
static func clash_done(s: FighterState, t: CombatTuning) -> bool:
	return s.action == A.CLASH and s.frame >= t.clash_frames


## Host: the clash's ruling. Returns 1 if `a` wins, -1 if `b` wins, 0 for a tie. Releases
## both; the loser is then hit with t.clash_finisher (apply_clash_loss).
static func rule_clash(a: FighterState, b: FighterState, t: CombatTuning) -> int:
	var diff: int = a.clash_taps - b.clash_taps
	for s: FighterState in [a, b]:
		_set_action(s, A.NONE, true)
		s.barrage_cd = t.barrage_cooldown
	if absi(diff) < t.clash_win_margin:
		return 0
	return 1 if diff > 0 else -1


## Host: a tied clash. Both are thrown back, guarding, and slide apart.
static func apply_clash_tie(s: FighterState, t: CombatTuning) -> void:
	_set_action(s, A.BLOCKSTUN, true)
	s.stun = t.clash_tie_stun


## Host: the clash's loser takes the winner's finisher. It can't be blocked.
static func apply_clash_loss(loser: FighterState, t: CombatTuning) -> Dictionary:
	var m: MoveData = t.clash_finisher
	_set_action(loser, A.HITSTUN, true)
	loser.stun = m.hitstun
	loser.hp = maxi(0, loser.hp - m.damage)
	var result: HitResult = HitResult.HIT
	if loser.hp == 0:
		result = HitResult.KO
		_set_action(loser, A.KO, true)
	return {"result": result, "damage": m.damage, "blocked": false}


## Whether a grab can catch this fighter now. Strikes beat grabs: anyone in the startup or
## hits of an attack (a grab too) slips it, as do the stunned, the knocked out, someone
## already held, and the dash's i-frames. Recovery of a whiffed move can be grabbed.
static func can_be_grabbed(s: FighterState, t: CombatTuning) -> bool:
	match s.action:
		A.NONE, A.GUARD, A.BREATHE:
			return true
		A.DASH:
			return not is_invulnerable(s, t)
		A.KO, A.HITSTUN, A.BLOCKSTUN, A.GUARD_BROKEN, A.STAGGERED, A.CLASH, A.THROWING, A.GRABBED, A.BARRAGE, A.DASH_BARRAGE, A.KNOCKDOWN, \
				A.DONUT_HOLD, A.IMPALED:
			return false
	var m: MoveData = move_of(s, t)
	return m != null and s.frame >= m.startup + m.active


## Whether this fighter's grab (or Donut) is in its catch (startup or active), for a grab
## meeting a grab.
static func is_reaching(s: FighterState, t: CombatTuning) -> bool:
	if s.action == A.DONUT:
		return t.donut != null and s.frame < t.donut.startup + t.donut.active
	return s.action == A.GRAB and t.grab != null and s.frame < t.grab.startup + t.grab.active


## Whether Donut can start now: switched on, set up, and off cooldown.
static func can_donut(s: FighterState, t: CombatTuning) -> bool:
	return t.donut_enabled and t.donut != null and t.donut_impale != null and t.donut_rip != null and s.special_cd == 0


## Host: a Donut caught `victim`. The fist goes through and holds them up until the rip.
static func start_impale(attacker: FighterState, victim: FighterState, t: CombatTuning) -> void:
	_set_action(attacker, A.DONUT_HOLD, true)
	if victim.is_barrage():
		victim.barrage_cd = t.barrage_cooldown
	_set_action(victim, A.IMPALED, true)
	# Held until the rip; a little longer, so a lost ruling still lets go.
	victim.stun = t.donut_rip_tick() + 12
	victim.break_until = 0


## Host: a grab caught `victim`. The thrower holds it for the knee and the throw.
## `late_ticks`: how late the victim's player sees the catch (its round trip), added to
## its break window so lag doesn't eat it.
static func start_throw(thrower: FighterState, victim: FighterState, t: CombatTuning, late_ticks: int = 0) -> void:
	_set_action(thrower, A.THROWING, true)
	if victim.is_barrage():
		victim.barrage_cd = t.barrage_cooldown
	_set_action(victim, A.GRABBED, true)
	# Held until the throw lands; a little longer, so a lost ruling still lets go.
	victim.stun = t.throw_frame + t.throw_break_frames
	victim.break_until = mini(t.throw_break_frames + maxi(late_ticks, 0), t.throw_knee_frame - 1)


## Both fighters of a broken grab (or a grab meeting a grab): pushed apart, no damage.
static func break_throw(s: FighterState, t: CombatTuning) -> void:
	_set_action(s, A.BLOCKSTUN, true)
	s.stun = t.throw_break_stun


## Host: the thrower's knee (`final` false, the victim stays held) or throw (`final`
## true, the victim flies off in hitstun). Can't be blocked. Returns like apply_hit.
static func apply_throw_hit(victim: FighterState, m: MoveData, final: bool, knockdown_frames: int = 60) -> Dictionary:
	if victim.action == A.KO:
		return {"result": HitResult.IGNORED, "damage": 0, "blocked": false}
	victim.hp = maxi(0, victim.hp - m.damage)
	if final and m.knockdown:
		# Donut's rip: flung off the arm onto their back (CombatTuning.knockdown_frames).
		_set_action(victim, A.KNOCKDOWN, true)
		victim.stun = knockdown_frames
	elif final:
		_set_action(victim, A.HITSTUN, true)
		victim.stun = m.hitstun
	if victim.hp == 0:
		_set_action(victim, A.KO, true)
		return {"result": HitResult.KO, "damage": m.damage, "blocked": false}
	return {"result": HitResult.HIT, "damage": m.damage, "blocked": false}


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
	s.guard_age = 0
	s.parry_window = 0
	s.guard_cd = 0
	s.slow = 0
	s.time_acc = 0
	s.dash_grace = 0
	s.clash_taps = 0
	s.slow_in = 0
	s.rush_answer = 0
	s.barrage_held = 0
	s.tap_cd = 0
	s.break_until = 0
	s.special_cd = 0


## Host: a blow that would knock this fighter out leaves it on 1 hp in hitstun instead
## (training dummy hits, which never end a round).
static func survive_ko(s: FighterState, hitstun: int) -> void:
	s.hp = maxi(1, s.hp)
	_set_action(s, A.HITSTUN, true)
	s.stun = hitstun


## Dashing out of an attack once its hits are done (the flow Elijah asked for).
static func _can_dash_cancel(s: FighterState, t: CombatTuning) -> bool:
	if not t.dash_cancels_recovery:
		return false
	if s.is_barrage():
		return s.frame > move_of(s, t).startup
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
	s.stamina = mini(CombatTuning.stamina_units(t.max_stamina), s.stamina + CombatTuning.stamina_units(per_second / TICK_RATE))


static func _set_action(s: FighterState, action: FighterState.Action, counts: bool) -> void:
	s.action = action
	s.frame = 0
	if action != A.JAB:
		s.combo = 0
	if action != A.NONE:
		s.dash_grace = 0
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


## Horizontal push on a target `away` from the attacker (flat offset, attacker -> target).
## A move with hold_distance slides an unblocked target to that distance instead of away:
## knockback slows at a steady knockback_friction, so a start speed of
## sqrt(2 * friction * gap) stops exactly on it.
static func knockback_push(away: Vector3, m: MoveData, blocked: bool, t: CombatTuning) -> Vector3:
	var dir: Vector3 = away.normalized()
	if not blocked and m.hold_distance > 0.0:
		var gap: float = m.hold_distance - away.length()
		return dir * signf(gap) * sqrt(2.0 * t.knockback_friction * absf(gap))
	return dir * m.knockback * (t.block_knockback_scale if blocked else 1.0)


## Whether an attacker at `attacker_pos` is in front of a target facing `target_yaw`,
## within `angle_deg` either side.
static func is_in_front(target_pos: Vector3, target_yaw: float, attacker_pos: Vector3, angle_deg: float) -> bool:
	var to_attacker := Vector3(attacker_pos.x - target_pos.x, 0.0, attacker_pos.z - target_pos.z)
	if to_attacker.length_squared() < 0.0001:
		return true
	var forward: Vector3 = Basis(Vector3.UP, target_yaw) * Vector3.FORWARD
	return forward.dot(to_attacker.normalized()) >= cos(deg_to_rad(angle_deg))
