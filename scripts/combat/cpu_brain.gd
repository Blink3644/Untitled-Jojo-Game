class_name CpuBrain
extends FighterBrain
## The CPU opponent's mind (host only). Unlike the training dummy it plays to win: it
## keeps its distance, reads what you're doing a human reaction time late, defends with
## the answer that beats your move (guard breaks are perfect blocked, dodged or jabbed
## out of; barrages are clashed, dodged or blocked), punishes whiffs and staggers, grabs
## you when you keep blocking, and breathes for Hamon when it has room.
## It sees only what a player would: your fighter's state and position, never your
## buttons. Every number is in data/cpu_tuning.tres, one per difficulty.

enum Difficulty { EASY, NORMAL, HARD }
## What it is doing on offense.
enum Plan { NONE, JABS, HEAVY, GRAB, BARRAGE, DASH_JAB, DASH_KNEE, BREATHE, BACK_OFF, FRONT_KICK, LOW_KICK, ROUND_KICK }
## How it answers an attack it sees coming.
enum Answer { NONE, BLOCK, PERFECT_BLOCK, DASH, PERFECT_DASH, INTERRUPT, CLASH }

const DIFFICULTY_NAMES: PackedStringArray = ["Easy", "Normal", "Hard"]
const A := FighterState.Action
const TUNING: CpuTuning = preload("res://data/cpu_tuning.tres")
## How many past target states it keeps (more than the slowest reaction).
const MEMORY: int = 40

var difficulty: int = Difficulty.NORMAL

var _rng := RandomNumberGenerator.new()
var _t: int = 0
var _seen: Array[FighterState] = []
## Share of time the target spends guarding while near (0..1, slow running average).
var _guard_share: float = 0.0

# Defence: the serial of their move it last decided on, the answer, ticks until the press
# (-1: pressed or none), and ticks left to hold guard.
var _answered: int = -1
var _answer: int = Answer.NONE
var _press_in: int = -1
var _hold_left: int = 0
var _dash_side: float = 1.0
var _grab_answered: int = -1
var _punished: int = -1
## Blocking a barrage: the serial it rolled for answering with its own, and the roll.
var _rush_rolled: int = -1
var _rush_answer: bool = false
## Neutral guard: whether it rests with guard up, re-rolled every so often.
var _rest_guard: bool = false
var _rest_roll_at: int = 0

# Offense.
var _plan: int = Plan.NONE
var _plan_t: int = 0
var _wait: int = 60
var _jabs_started: int = 0
var _last_jab_serial: int = -1
var _string_len: int = 3
var _stop_string: bool = false
var _want_light: int = 0
var _want_heavy: int = 0
var _want_dash: int = 0
var _want_grab: int = 0
var _want_kick: int = 0
var _strafe_dir: float = 1.0
## Breathing: the hit on you it last rolled for breathing after.
var _opening_rolled: int = -1
## Knockdowns: the one it last decided on, and what it throws as you get up.
var _wakeup_rolled: int = -1
var _wakeup_plan: int = Plan.NONE
var _strafe_flip_at: int = 0
## Tell: ticks it still stands planted before this plan's swing. Whiff: this plan swings
## from too far away (a mistake).
var _tell_left: int = 0
var _whiff: bool = false
## The last two plans it started (newest last), so it can avoid repeating itself.
var _recent: Array[int] = []
## No new breath before this tick.
var _breath_ready_at: int = 0
## Whether the target blocked anything during the current plan.
var _blocked_in_plan: bool = false

# Habits it reads (Hard): shares 0..1 of the chances the target had. Mashing: attacking
# right after blockstun ends. Wake-up: attacking right as it gets up. Dash away: dashing
# away from the CPU rather than in.
var _mash_share: float = 0.0
var _wakeup_share: float = 0.0
var _dash_away_share: float = 0.0
var _prev_their_action: int = A.NONE
var _watch_mash: int = -1
var _watch_wakeup: int = -1
var _dash_seen: int = -1
## Bait: ticks it holds guard and waits, expecting you to swing (then punishes).
var _bait_guard: int = 0
var _wakeup_bait: bool = false


func _init(level: int = Difficulty.NORMAL, rng_seed: int = -1) -> void:
	set_difficulty(level)
	if rng_seed >= 0:
		_rng.seed = rng_seed
	else:
		_rng.randomize()


func set_difficulty(level: int) -> void:
	difficulty = clampi(level, 0, DIFFICULTY_NAMES.size() - 1)


func ignores_dummy() -> bool:
	return true


func think(me: FighterBrain.Body, target: FighterBrain.Body, t: CombatTuning) -> NetCodec.InputFrame:
	var f := NetCodec.InputFrame.new()
	f.face = me.yaw
	if target == null:
		_seen.clear()
		_plan = Plan.NONE
		return f
	_seen.append(target.fight.copy())
	if _seen.size() > MEMORY:
		_seen.pop_front()
	var to: Vector3 = target.position - me.position
	var flat := Vector2(to.x, to.z)
	var dist: float = flat.length()
	var toward: Vector2 = flat / dist if dist > 0.001 else Vector2(0, -1)
	if dist > 0.001:
		f.face = atan2(-to.x, -to.z)
	f.move = decide(me.fight, _their(), dist, toward, t, f)
	# The stick is camera-relative, like a player's: the CPU's camera looks where it faces,
	# so pulling the stick away from the target reads as "back" (the low kick).
	f.yaw = f.face
	var local: Vector3 = Basis(Vector3.UP, -f.yaw) * Vector3(f.move.x, 0.0, f.move.y)
	f.move = Vector2(local.x, local.z)
	take_presses(f)
	return f


## Puts this tick's buffered presses (light, heavy, dash, grab) on `f`. A press stays
## wanted for a few ticks, like a player's input buffer, until the sim uses it.
func take_presses(f: NetCodec.InputFrame) -> void:
	f.light = _want_light > 0
	f.heavy = _want_heavy > 0
	f.dash = _want_dash > 0
	f.grab = _want_grab > 0
	f.kick = _want_kick > 0
	_want_light = maxi(0, _want_light - 1)
	_want_heavy = maxi(0, _want_heavy - 1)
	_want_dash = maxi(0, _want_dash - 1)
	_want_grab = maxi(0, _want_grab - 1)
	_want_kick = maxi(0, _want_kick - 1)


func used(r: FighterSim.StepResult) -> void:
	if r.used_light:
		_want_light = 0
	if r.used_heavy:
		_want_heavy = 0
	if r.used_dash:
		_want_dash = 0
	if r.used_grab:
		_want_grab = 0
	if r.used_kick:
		_want_kick = 0


## The target as it was `reaction` ticks ago: what the CPU has seen so far.
func _their() -> FighterState:
	return _seen[maxi(0, _seen.size() - 1 - _reaction())]


func _reaction() -> int:
	return TUNING.reaction_ticks[difficulty]


func _roll(chances: Array[float]) -> bool:
	return _rng.randf() < chances[difficulty]


## One tick of decisions from its own state `my` and what it has seen of the target.
## Fills held buttons on `f` (guard, barrage, breathe, sprint) and returns the stick.
## Public so tests can drive it without a scene.
func decide(my: FighterState, their: FighterState, dist: float, toward: Vector2, t: CombatTuning, f: NetCodec.InputFrame) -> Vector2:
	_t += 1
	var side := Vector2(-toward.y, toward.x)
	if dist < 3.5:
		_guard_share = lerpf(_guard_share, 1.0 if their.is_guarding() else 0.0, 0.01)
	_track_habits(their, toward)
	match my.action:
		A.KO:
			_reset_plan(40)
			return Vector2.ZERO
		A.CLASH:
			var period: int = TUNING.clash_mash_period[difficulty]
			f.barrage = _t % period < period / 2
			return Vector2.ZERO
		A.GRABBED:
			if my.serial != _grab_answered and my.frame >= mini(_reaction(), t.throw_break_frames - 2):
				_grab_answered = my.serial
				if _roll(TUNING.break_chance):
					_want_grab = 4
			return Vector2.ZERO
		A.THROWING:
			return Vector2.ZERO
		A.BLOCKSTUN:
			# A blocked barrage can be answered with our own barrage: a clash.
			if my.rush_answer > 0 and my.barrage_cd == 0:
				if their.serial != _rush_rolled:
					_rush_rolled = their.serial
					_rush_answer = _rng.randf() < TUNING.defend_chance[difficulty] * 0.5
				f.barrage = _rush_answer
			f.guard = true
			return Vector2.ZERO
	if my.is_stunned():
		_hold_left = 0
		_press_in = -1
		return Vector2.ZERO
	if their.action == A.KO:
		_reset_plan(60)
		return Vector2.ZERO

	if _defend(my, their, dist, t, f):
		_plan = Plan.NONE
		if _answer == Answer.DASH or _answer == Answer.PERFECT_DASH:
			return side * _dash_side
		return side * _strafe_dir * 0.4
	_breathe_on_opening(my, their, dist, t)
	if their.action == A.KNOCKDOWN and _plan != Plan.BREATHE:
		return _wake_up(my, their, dist, toward, side, t, f)
	if _plan == Plan.NONE and _punish(my, their, dist, t):
		pass
	if _plan == Plan.NONE and _bait_guard > 0:
		# Waiting for the swing it expects: guard up, then the punish above catches it.
		_bait_guard -= 1
		f.guard = true
		return side * _strafe_dir * 0.2
	if _plan == Plan.NONE:
		_pick_plan(my, their, dist, t)
	if _plan != Plan.NONE:
		return _run_plan(my, their, dist, toward, side, t, f)
	# Neutral: circle at a distance, guard up some of the time when close.
	if _t >= _rest_roll_at:
		_rest_roll_at = _t + 20 + _rng.randi() % 30
		_rest_guard = _rng.randf() < TUNING.defend_chance[difficulty] * 0.8
	f.guard = _rest_guard and dist < TUNING.attack_range + 0.8 and my.stamina_fraction(t.max_stamina) > 0.15
	return _space(dist, toward, side, f)


## Neutral footwork: close in from far, back off when too near, circle in between.
func _space(dist: float, toward: Vector2, side: Vector2, f: NetCodec.InputFrame) -> Vector2:
	if _t >= _strafe_flip_at:
		_strafe_flip_at = _t + TUNING.strafe_flip_ticks + _rng.randi() % maxi(1, TUNING.strafe_flip_spread)
		_strafe_dir = -_strafe_dir
	var want: float = TUNING.neutral_distance
	if dist > want + 0.6:
		f.sprint = dist > want + 4.0
		return (toward + side * _strafe_dir * 0.3).normalized()
	if dist < want - 0.6:
		return (side * _strafe_dir - toward).normalized()
	return side * _strafe_dir


# --- Defence ------------------------------------------------------------------

## Picks and times an answer to each new attack it sees coming. Returns whether it is
## busy defending this tick (guard held, or waiting to press).
func _defend(my: FighterState, their: FighterState, dist: float, t: CombatTuning, f: NetCodec.InputFrame) -> bool:
	var m: MoveData = FighterSim.move_of(their, t)
	if m != null and m != t.grab and their.serial != _answered and their.frame < m.startup \
			and dist < m.reach + m.radius + m.lunge + t.personal_space + 0.6:
		_answered = their.serial
		_plan_answer(my, their, m, dist, t)
	elif their.action == A.DASH and their.serial != _answered and dist < TUNING.dash_attack_range \
			and their.frame < t.dash_attack_from and _answer == Answer.NONE and not my.is_attacking():
		# A dash coming in is usually a dash attack: guard up (a dash knee seen next
		# replaces the plan, since guarding loses to it).
		_answered = their.serial
		if _roll(TUNING.defend_chance):
			_answer = Answer.BLOCK
			_press_in = 0
	if _answer == Answer.NONE:
		return false
	if _press_in > 0:
		_press_in -= 1
		if _answer == Answer.BLOCK:
			f.guard = true
		return true  # guard stays down until a perfect press, so it counts as fresh
	if _press_in == 0:
		_press_in = -1
		match _answer:
			Answer.BLOCK, Answer.PERFECT_BLOCK:
				_hold_left = 24 if _answer == Answer.BLOCK else 14
			Answer.DASH, Answer.PERFECT_DASH:
				_want_dash = 3
				_hold_left = 10
			Answer.INTERRUPT:
				_want_light = 4
				_hold_left = 6
			Answer.CLASH:
				_hold_left = 30
	if _hold_left > 0:
		_hold_left -= 1
		f.guard = _answer == Answer.BLOCK or _answer == Answer.PERFECT_BLOCK
		f.barrage = _answer == Answer.CLASH
		return _answer != Answer.INTERRUPT
	_answer = Answer.NONE
	return false


func _plan_answer(my: FighterState, their: FighterState, m: MoveData, dist: float, t: CombatTuning) -> void:
	# Too late to see it, busy with its own swing past the point of no return, or not
	# paying attention: whatever it was already doing (a raised guard) stays.
	if my.is_attacking() and not FighterSim._can_dash_cancel(my, t):
		return
	var until_hit: int = m.startup - their.frame - _reaction()
	if until_hit < 1 or not _roll(TUNING.defend_chance):
		return
	_answer = Answer.NONE
	_press_in = -1
	_hold_left = 0
	var jitter: int = TUNING.perfect_jitter[difficulty]
	var perfect: bool = _roll(TUNING.perfect_chance)
	var jab: MoveData = t.jabs[0] if t.jabs.size() > 0 else null
	if m.hit_interval > 0:
		# Barrage: meet it with our own, dodge to the side, or block it.
		if my.barrage_cd == 0 and dist < t.clash_distance and _rng.randf() < 0.45:
			_answer = Answer.CLASH
			_press_in = maxi(0, until_hit - 6)
		elif perfect:
			_answer = Answer.PERFECT_DASH
			_press_in = maxi(0, until_hit - TUNING.perfect_dash_lead + _rng.randi_range(-jitter, jitter))
		else:
			_answer = Answer.BLOCK
			_press_in = 0
	elif m.guard_break:
		# Blocking loses: jab it before it lands, perfect block it, or get out of the way.
		if jab != null and until_hit > jab.startup + 1 and dist < TUNING.attack_range and _roll(TUNING.interrupt_chance):
			_answer = Answer.INTERRUPT
			_press_in = 0
		elif perfect:
			_answer = Answer.PERFECT_BLOCK
			_press_in = _perfect_block_press(my, until_hit, t, jitter)
		else:
			_answer = Answer.DASH
			_press_in = maxi(0, until_hit - TUNING.dash_lead)
	elif perfect:
		if _rng.randf() < 0.5:
			_answer = Answer.PERFECT_BLOCK
			_press_in = _perfect_block_press(my, until_hit, t, jitter)
		else:
			_answer = Answer.PERFECT_DASH
			_press_in = maxi(0, until_hit - TUNING.perfect_dash_lead + _rng.randi_range(-jitter, jitter))
	else:
		_answer = Answer.BLOCK
		_press_in = 0
	_dash_side = -_dash_side


## Ticks until it presses guard so the hit lands inside the perfect window. A guard let go
## recently shrinks the window (anti-mash), so it aims later then.
func _perfect_block_press(my: FighterState, until_hit: int, t: CombatTuning, jitter: int) -> int:
	var lead: int = TUNING.perfect_guard_lead
	if my.guard_cd >= until_hit - lead:
		lead = t.perfect_block_spam_frames - 1
	return maxi(0, until_hit - lead + _rng.randi_range(-jitter, jitter))


# --- Offense ------------------------------------------------------------------

## Starts a punish when it sees an opening it can reach in time. Returns whether it did.
func _punish(my: FighterState, their: FighterState, dist: float, t: CombatTuning) -> bool:
	if their.serial == _punished or my.stamina <= 0:
		return false
	var left: int = -1  # ticks the target stays open, from what it saw
	match their.action:
		A.STAGGERED, A.GUARD_BROKEN:
			left = their.stun - their.frame - _reaction()
		A.BREATHE:
			left = 30
		_:
			var m: MoveData = FighterSim.move_of(their, t)
			if m != null and not their.is_barrage() and their.frame >= m.startup + m.active \
					and m.recovery >= TUNING.punish_min_recovery[difficulty]:
				left = m.total_frames() - their.frame - _reaction()
	if left <= 0:
		return false
	var jab: MoveData = t.jabs[0]
	var plan: int = Plan.NONE
	var special_ready: bool = my.hamon >= CombatTuning.hamon_units(t.hamon_special_cost)
	var heavy_startup: int = t.hamon_special.startup if special_ready else t.heavy.startup
	if dist < TUNING.attack_range:
		if left > heavy_startup + 2:
			plan = Plan.HEAVY
		elif left > jab.startup + 1:
			plan = Plan.JABS
	elif dist < TUNING.dash_attack_range and left > t.dash_attack_from + t.dash_jab.startup:
		plan = Plan.DASH_JAB
	if plan == Plan.NONE:
		return false
	_punished = their.serial
	if not _roll(TUNING.punish_chance):
		return false
	_start(plan, false)
	return true


## Neutral: once the gap is over, picks its next attack from distance, stamina, Hamon and
## how much the target has been blocking.
func _pick_plan(my: FighterState, their: FighterState, dist: float, t: CombatTuning) -> void:
	_wait -= 1
	if _wait > 0:
		return
	var stamina: float = my.stamina_fraction(t.max_stamina)
	if stamina < TUNING.low_stamina:
		_start(Plan.BACK_OFF)
		return
	if my.stamina < CombatTuning.stamina_units(TUNING.stamina_reserve):
		return
	var hamon: float = my.hamon / float(FighterState.HAMON_SCALE)
	if hamon < _hamon_goal(t) and _t >= _breath_ready_at and dist > TUNING.attack_range - 0.4 and _roll(TUNING.breathe_chance):
		_start(Plan.BREATHE)
		return
	var turtle: bool = _guard_share > TUNING.turtle_share
	var reads: bool = TUNING.reads_habits[difficulty] == 1
	var grab_w: float = TUNING.grab_weight[difficulty]
	var dash_w: float = TUNING.dash_attack_weight[difficulty]
	var far: bool = dist > TUNING.attack_range
	var weights: Dictionary = {
		Plan.JABS: 4.0,
		Plan.HEAVY: 1.0 + (2.0 if turtle else 0.0) + (TUNING.special_weight[difficulty] if hamon >= t.hamon_special_cost else 0.0),
		Plan.GRAB: grab_w + (3.0 * grab_w if turtle else 0.0),
		Plan.BARRAGE: TUNING.barrage_weight[difficulty] if my.barrage_cd == 0 else 0.0,
		# You like to dash away: it chases with dash attacks.
		Plan.DASH_JAB: dash_w * ((1.0 if far else 0.15) + (1.0 if reads and _dash_away_share > TUNING.habit_share else 0.0)),
		Plan.DASH_KNEE: dash_w * (0.6 if turtle and far else 0.08),
		Plan.FRONT_KICK: TUNING.front_kick_weight[difficulty],
		Plan.LOW_KICK: TUNING.low_kick_weight[difficulty],
		Plan.ROUND_KICK: TUNING.round_kick_weight[difficulty] + (1.0 if turtle else 0.0),
	}
	# A plan it just used is less likely, the one before a little less: it mixes up.
	var repeat: float = TUNING.repeat_factor[difficulty]
	for i: int in _recent.size():
		var used_plan: int = _recent[i]
		if weights.has(used_plan):
			weights[used_plan] *= repeat if i == _recent.size() - 1 else sqrt(repeat)
	if dist > TUNING.dash_attack_range + 2.0:
		return  # still walking in
	var total: float = 0.0
	for w: float in weights.values():
		total += w
	var pick: float = _rng.randf() * total
	for plan: int in weights:
		pick -= weights[plan]
		if pick <= 0.0:
			# Saving for the special: a jab would spend the meter on the smaller Hamon strike.
			if plan == Plan.JABS and hamon >= t.hamon_special_cost and TUNING.breathe_for_special[difficulty] == 1:
				plan = Plan.HEAVY
			_start(plan)
			return


## You're knocked down (hits pass through you): it drops any attack, walks into reach and,
## by chance, times a jab, or a grab if you like to block, to land just after you get up
## (wakeup_delay ticks late, so you have time to raise your guard).
func _wake_up(my: FighterState, their: FighterState, dist: float, toward: Vector2, side: Vector2, t: CombatTuning, f: NetCodec.InputFrame) -> Vector2:
	if _plan != Plan.NONE and _jabs_started == 0 and not my.is_attacking():
		_plan = Plan.NONE
	if _plan != Plan.NONE:
		return _run_plan(my, their, dist, toward, side, t, f)
	var left: int = their.stun - their.frame - _reaction()  # ticks until they're up
	if their.serial != _wakeup_rolled:
		_wakeup_rolled = their.serial
		_wakeup_plan = Plan.NONE
		# You like to swing as you get up: it waits with its guard up instead, to punish.
		_wakeup_bait = TUNING.reads_habits[difficulty] == 1 and _wakeup_share > TUNING.habit_share
		if not _wakeup_bait and _roll(TUNING.punish_chance):
			_wakeup_plan = Plan.GRAB if _guard_share > TUNING.turtle_share else Plan.JABS
	if _wakeup_bait:
		if left <= 6:
			_bait_guard = 30
			f.guard = true
		return toward * 0.5 if dist > TUNING.attack_range else side * _strafe_dir * 0.2
	if _wakeup_plan == Plan.NONE:
		return _space(dist, toward, side, f)
	var m: MoveData = t.grab if _wakeup_plan == Plan.GRAB else t.jabs[0]
	var reach: float = TUNING.grab_range if _wakeup_plan == Plan.GRAB else TUNING.attack_range - 0.3
	if left <= m.startup - 1 - TUNING.wakeup_delay[difficulty] and dist < reach + 0.3:
		_start(_wakeup_plan, false)
		_wakeup_plan = Plan.NONE
		return _run_plan(my, their, dist, toward, side, t, f)
	return toward if dist > reach else side * _strafe_dir * 0.3


## The meter it breathes up to: enough for the Hamon strike, or (Hard) the special, with
## room to spare for the fade.
func _hamon_goal(t: CombatTuning) -> float:
	var cost: float = t.hamon_special_cost if TUNING.breathe_for_special[difficulty] == 1 else t.hamon_strike_cost
	return minf(t.max_hamon, cost + TUNING.breathe_margin)


## You've been knocked out of reach: a good moment to breathe (rolled once per hit).
func _breathe_on_opening(my: FighterState, their: FighterState, dist: float, t: CombatTuning) -> void:
	if _plan != Plan.NONE and _plan != Plan.BACK_OFF:
		return
	if their.action != A.HITSTUN and their.action != A.GUARD_BROKEN and their.action != A.KNOCKDOWN:
		return
	if their.serial == _opening_rolled or dist < TUNING.breathe_stop + 0.8:
		return
	_opening_rolled = their.serial
	if my.hamon < CombatTuning.hamon_units(_hamon_goal(t)) and _t >= _breath_ready_at and _roll(TUNING.breathe_on_opening):
		_start(Plan.BREATHE)


## Starts a plan. `tell`: plant the feet first (neutral attacks; punishes are too urgent).
func _start(plan: int, tell: bool = true) -> void:
	if OS.has_environment("CPU_DEBUG"):
		print("[cpudbg] plan %s" % Plan.keys()[plan])
	_plan = plan
	_plan_t = 0
	_jabs_started = 0
	_stop_string = false
	_blocked_in_plan = false
	_string_len = TUNING.string_length[difficulty]
	var strike: bool = plan != Plan.BREATHE and plan != Plan.BACK_OFF
	_tell_left = TUNING.tell_ticks[difficulty] if tell and strike else 0
	_whiff = tell and strike and _roll(TUNING.whiff_chance)
	if plan == Plan.BREATHE:
		_breath_ready_at = _t + TUNING.breathe_cooldown[difficulty]
	if strike:
		_recent.append(plan)
		if _recent.size() > 2:
			_recent.pop_front()


## Reads the target's habits from what it sees (Hard counters them; see TUNING.reads_habits).
func _track_habits(their: FighterState, toward: Vector2) -> void:
	var prev: int = _prev_their_action
	_prev_their_action = their.action
	if prev == A.BLOCKSTUN and their.action != A.BLOCKSTUN:
		_watch_mash = 14
	if prev == A.KNOCKDOWN and their.action != A.KNOCKDOWN:
		_watch_wakeup = 14
	var swinging: bool = their.is_attacking() or their.action == A.GRAB
	if _watch_mash >= 0:
		if swinging:
			_mash_share = lerpf(_mash_share, 1.0, 0.25)
			_watch_mash = -1
		else:
			_watch_mash -= 1
			if _watch_mash < 0:
				_mash_share = lerpf(_mash_share, 0.0, 0.25)
	if _watch_wakeup >= 0:
		if swinging:
			_wakeup_share = lerpf(_wakeup_share, 1.0, 0.34)
			_watch_wakeup = -1
		else:
			_watch_wakeup -= 1
			if _watch_wakeup < 0:
				_wakeup_share = lerpf(_wakeup_share, 0.0, 0.34)
	if their.action == A.DASH and their.serial != _dash_seen:
		_dash_seen = their.serial
		var dir := Vector2(-sin(their.dash_yaw), -cos(their.dash_yaw))
		_dash_away_share = lerpf(_dash_away_share, 1.0 if dir.dot(toward) > 0.5 else 0.0, 0.2)


func _reset_plan(wait: int) -> void:
	_plan = Plan.NONE
	_answer = Answer.NONE
	_press_in = -1
	_hold_left = 0
	_wait = wait


## Runs the current plan one tick: walk into range, then press. Returns the stick.
func _run_plan(my: FighterState, their: FighterState, dist: float, toward: Vector2, side: Vector2, t: CombatTuning, f: NetCodec.InputFrame) -> Vector2:
	_plan_t += 1
	var move: Vector2 = toward
	var done: bool = false
	var reach: float = TUNING.grab_range if _plan == Plan.GRAB else TUNING.attack_range
	if _whiff:
		reach += TUNING.whiff_extra
	var dash_in: bool = _plan == Plan.DASH_JAB or _plan == Plan.DASH_KNEE
	var free: bool = my.action == A.NONE or my.action == A.GUARD
	if their.action == A.BLOCKSTUN:
		_blocked_in_plan = true
	# Walk in first (gives up after 1.5 s).
	if not dash_in and _plan != Plan.BREATHE and _plan != Plan.BACK_OFF and not my.is_attacking() \
			and my.action != A.GRAB and _jabs_started == 0 and dist > reach:
		f.sprint = dist > reach + 2.5
		if _plan_t > 90:
			_end_plan()
		return move
	# The tell: in reach, it plants its feet for a moment before it swings.
	if _tell_left > 0 and _jabs_started == 0 and not my.is_attacking() and my.action != A.DASH:
		_tell_left -= 1
		_plan_t = 0
		return Vector2.ZERO
	match _plan:
		Plan.JABS:
			if (my.action == A.JAB or my.action == A.HAMON_STRIKE) and my.serial != _last_jab_serial:
				_last_jab_serial = my.serial
				_jabs_started += 1
				# A mistake: it drops the string here.
				if _jabs_started < _string_len and _roll(TUNING.drop_string_chance):
					_stop_string = true
			# The string's first jab was blocked: a careful CPU stops, staying safe.
			if _jabs_started == 1 and their.action == A.BLOCKSTUN and not _stop_string:
				_stop_string = _roll(TUNING.string_stop_chance)
			var chain: bool = my.action == A.JAB and my.frame >= t.combo_cancel_frame - 3 and my.combo < t.jabs.size() - 1
			if _jabs_started < _string_len and not _stop_string and (free or chain) and _want_light == 0:
				_want_light = 6
			done = (_jabs_started >= _string_len or _stop_string or _plan_t > 120) and not my.is_attacking()
		Plan.HEAVY:
			if my.action == A.HEAVY or my.action == A.HAMON_SPECIAL:
				_jabs_started = 1
			elif _jabs_started == 0 and _want_heavy == 0:
				_want_heavy = 6
			done = (_jabs_started > 0 and not my.is_attacking()) or _plan_t > 60
		Plan.FRONT_KICK, Plan.LOW_KICK, Plan.ROUND_KICK:
			var want: int = A.LOW_KICK if _plan == Plan.LOW_KICK else (A.ROUND_KICK if _plan == Plan.ROUND_KICK else A.FRONT_KICK)
			if my.action == want:
				_jabs_started = 1
			elif _jabs_started == 0 and free and _want_kick == 0:
				_want_kick = 6
			# Low kick: the stick pulls back (away from the target) while the press is waiting.
			if _plan == Plan.LOW_KICK and _jabs_started == 0:
				move = -toward
			# Round kick: the stick pushes toward the target.
			if _plan == Plan.ROUND_KICK and _jabs_started == 0:
				move = toward
			done = (_jabs_started > 0 and not my.is_attacking()) or _plan_t > 60
		Plan.GRAB:
			if my.action == A.GRAB or my.action == A.THROWING:
				_jabs_started = 1
			elif _jabs_started == 0 and free and _want_grab == 0:
				_want_grab = 6
			done = (_jabs_started > 0 and my.action != A.GRAB and my.action != A.THROWING) or _plan_t > 70
		Plan.BARRAGE:
			# Holds it for a while.
			# Letting go throws the finisher, which is unsafe on block: Hard dashes out of a
			# blocked barrage instead.
			var blocked: bool = their.action == A.BLOCKSTUN and _plan_t > 25 and difficulty == Difficulty.HARD
			if blocked and my.is_barrage():
				_want_dash = 4
				move = -toward
			f.barrage = _plan_t < TUNING.barrage_hold[difficulty] and (not blocked or my.is_barrage())
			done = not my.is_barrage() and (not f.barrage or my.action == A.DASH)
		Plan.DASH_JAB, Plan.DASH_KNEE:
			if _plan_t == 1:
				_want_dash = 4
			elif my.action == A.DASH and my.frame >= t.dash_attack_from - 2:
				if _plan == Plan.DASH_JAB:
					_want_light = 6
				else:
					_want_heavy = 6
			done = _plan_t > 6 and my.action != A.DASH and not my.is_attacking() and my.dash_grace == 0
			if _plan_t > 60:
				done = true
		Plan.BREATHE:
			var hamon: float = my.hamon / float(FighterState.HAMON_SCALE)
			var goal: float = _hamon_goal(t)
			# Backs off to breathing room first (gives up after 1.5 s), then breathes until the
			# meter is up, you come close, or it would run out of breath.
			if _plan_t == 1 and dist < TUNING.breathe_start and my.action != A.BREATHE and _roll(TUNING.breathe_back_dash):
				_want_dash = 4  # back-dash for room (the stick points away)
			if my.action == A.DASH or _want_dash > 0:
				move = -toward
			elif my.action != A.BREATHE and dist < TUNING.breathe_start:
				move = (-toward + side * _strafe_dir * 0.4).normalized()
				done = _plan_t > 90
			else:
				f.breathe = hamon < goal and dist > TUNING.breathe_stop and (my.action != A.BREATHE or my.frame < t.breath_max_frames - 10)
				move = side * _strafe_dir * 0.2
				done = not f.breathe and _plan_t > 2
		Plan.BACK_OFF:
			# Catching its breath without running: circles at neutral distance, guard up
			# when you're close.
			move = _space(dist, toward, side, f)
			f.guard = dist < TUNING.attack_range + 0.5
			done = my.stamina_fraction(t.max_stamina) > TUNING.recovered_stamina or _plan_t > 100
	if done:
		_end_plan()
	return move


func _end_plan() -> void:
	# You were blocking it and you like to swing back right away: it waits, guard up.
	if _blocked_in_plan and TUNING.reads_habits[difficulty] == 1 and _mash_share > TUNING.habit_share:
		_bait_guard = 24
	_plan = Plan.NONE
	_wait = TUNING.attack_gap[difficulty] + _rng.randi() % maxi(1, TUNING.attack_gap_spread[difficulty])
