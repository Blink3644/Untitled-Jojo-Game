class_name DummyBrain
extends RefCounted
## The training dummy's mind (host only). Each physics tick it looks at the nearest
## player, as that player was `reaction` ticks ago, and fills an input frame: how it
## defends against the attack it sees coming, what it attacks with, and how it moves.
## Settings are indices into the Dummy page's rows (DummyPanel.ROWS).

enum Defense { NONE, BLOCK, PERFECT_BLOCK, DASH, PERFECT_DASH, MIX }
enum When { ALWAYS, AFTER_FIRST, P25, P50, P75 }
enum Offense { IDLE, JABS, HEAVY, BARRAGE, DASH_ATTACK, HAMON, RANDOM }
enum Movement { STILL, STRAFE, CHASE }
enum Health { INFINITE, REFILL }
enum Reaction { INSTANT, FAST, HUMAN }

const A := FighterState.Action
## Ticks between seeing something and reacting, by Reaction (0 / 120 / 250 ms).
const REACTION_TICKS: Array[int] = [0, 7, 15]
## How many ticks before the hit to press guard so it's a perfect block (window is
## CombatTuning.perfect_block_frames), and to press dash so the hit meets the dash in its
## perfect frames or only in its later i-frames.
const PERFECT_GUARD_LEAD: int = 5
const PERFECT_DASH_LEAD: int = 4
const LATE_DASH_LEAD: int = 7
## After being hit, "After 1st hit" defends for this long.
const STRING_TICKS: int = 45
## Attacks start within this distance (m); the dash attack from further out.
const ATTACK_RANGE: float = 1.9
const DASH_ATTACK_RANGE: float = 4.5
## Pause between its attacks, in ticks.
const OFFENSE_GAP: int = 80
## The guard stays up this near (m) in Block mode.
const GUARD_RANGE: float = 4.0

var settings: Dictionary = {
	&"defense": Defense.BLOCK, &"when": When.ALWAYS, &"offense": Offense.IDLE,
	&"movement": Movement.STILL, &"health": Health.INFINITE, &"reaction": Reaction.INSTANT,
}

var _seen: Array[FighterState] = []
var _answered: int = -1
var _t: int = 0
var _last_hurt: int = -1000
var _rng := RandomNumberGenerator.new()
## Planned defence: ticks until the press (-1 none), which button, how long to hold it.
var _press_in: int = -1
var _press_dash: bool = false
var _hold_left: int = 0
var _skip_serial: int = -1
var _dash_side: float = 1.0
## Offense: the move running (Offense value or -1), its tick, wait until the next.
var _attack: int = -1
var _attack_t: int = 0
var _wait: int = 40
var _want_light: int = 0
var _want_heavy: int = 0
var _want_dash: int = 0
var _strafe_dir: float = 1.0


func _init() -> void:
	_rng.seed = 7


func set_setting(key: StringName, value: int) -> void:
	settings[key] = value
	_attack = -1
	_wait = 30


func get_setting(key: StringName) -> int:
	return int(settings.get(key, 0))


## The input for this tick. `me` is the dummy, `target` the player it trains against.
func think(me: Player, target: Player, t: CombatTuning) -> NetCodec.InputFrame:
	_t += 1
	var f := NetCodec.InputFrame.new()
	f.face = me.facing_yaw()
	if me.fight.action == A.HITSTUN or me.fight.action == A.BLOCKSTUN or me.fight.action == A.GUARD_BROKEN:
		_last_hurt = _t
	if target == null:
		_seen.clear()
		return f
	_seen.append(target.fight.copy())
	if _seen.size() > 20:
		_seen.pop_front()
	var reaction: int = REACTION_TICKS[get_setting(&"reaction")]
	var their: FighterState = _seen[maxi(0, _seen.size() - 1 - reaction)]
	var to: Vector3 = target.global_position - me.global_position
	var flat := Vector2(to.x, to.z)
	var dist: float = flat.length()
	var toward: Vector2 = flat.normalized() if dist > 0.001 else Vector2.ZERO
	if dist > 0.001:
		f.face = atan2(-to.x, -to.z)

	if me.fight.action == A.CLASH:
		# Mash at a fair speed in a clash, so the player can win it by mashing faster.
		f.barrage = _t % 8 < 4
		return f
	var guard: bool = _defend(their, me, dist, reaction, t)
	var move: Vector2 = _move(dist, toward)
	if _offense(f, me, dist, t):
		guard = false
		if _attack == Offense.DASH_ATTACK and _t - _attack_t < 3:
			move = toward
	elif _hold_left > 0 and _press_dash:
		move = Vector2(-toward.y, toward.x) * _dash_side
	f.guard = guard
	f.move = move
	f.light = _want_light > 0
	f.heavy = _want_heavy > 0
	f.dash = _want_dash > 0
	_want_light = maxi(0, _want_light - 1)
	_want_heavy = maxi(0, _want_heavy - 1)
	_want_dash = maxi(0, _want_dash - 1)
	return f


## The sim used a press this tick: stop holding it.
func used(r: FighterSim.StepResult) -> void:
	if r.used_light:
		_want_light = 0
	if r.used_heavy:
		_want_heavy = 0
	if r.used_dash:
		_want_dash = 0


## Picks and times a defence for each new attack it sees. Returns whether guard is held.
func _defend(their: FighterState, me: Player, dist: float, reaction: int, t: CombatTuning) -> bool:
	var defense: int = get_setting(&"defense")
	var m: MoveData = FighterSim.move_of(their, t)
	if m != null and their.serial != _answered and their.frame < m.startup and dist < GUARD_RANGE + 1.0:
		_answered = their.serial
		_press_in = -1
		_skip_serial = -1
		if not _wants_to_defend():
			_skip_serial = their.serial
		elif defense != Defense.NONE:
			var plan: int = defense
			if plan == Defense.MIX:
				plan = [Defense.BLOCK, Defense.PERFECT_BLOCK, Defense.DASH, Defense.PERFECT_DASH][_rng.randi() % 4]
			# Ticks until the hit lands, judged from what it saw `reaction` ticks ago.
			var until_hit: int = m.startup - their.frame - reaction
			_press_dash = plan == Defense.DASH or plan == Defense.PERFECT_DASH
			match plan:
				Defense.BLOCK:
					# Block mode rests with its guard up; Mix raises it now and holds it.
					_press_in = -1 if defense == Defense.BLOCK else 0
				Defense.PERFECT_BLOCK:
					# Guard let go recently shrinks the window (anti-mash), so aim later then.
					var lead: int = PERFECT_GUARD_LEAD if me.fight.guard_cd < until_hit - PERFECT_GUARD_LEAD \
						else t.perfect_block_spam_frames - 1
					_press_in = maxi(0, until_hit - lead)
					_hold_left = 0
				Defense.DASH:
					_press_in = maxi(0, until_hit - LATE_DASH_LEAD)
				Defense.PERFECT_DASH:
					_press_in = maxi(0, until_hit - PERFECT_DASH_LEAD)
			_dash_side = -_dash_side
	if _press_in > 0:
		_press_in -= 1
		if not _press_dash:
			return false  # guard stays down until the press, so it counts as fresh
	elif _press_in == 0:
		_press_in = -1
		if _press_dash:
			_want_dash = 3
			_hold_left = 10
		else:
			_hold_left = 30 if defense != Defense.PERFECT_BLOCK else 12
	var holding: bool = _hold_left > 0 and not _press_dash
	_hold_left = maxi(0, _hold_left - 1)
	if holding:
		return true
	# Block mode keeps its guard up between attacks, except for an attack it lets through.
	return defense == Defense.BLOCK and _skip_serial != their.serial and _guard_up() and dist < GUARD_RANGE


## Block mode's resting guard: always, or only during a string ("After 1st hit").
func _guard_up() -> bool:
	match get_setting(&"when"):
		When.ALWAYS:
			return true
		When.AFTER_FIRST:
			return _t - _last_hurt < STRING_TICKS
	return true


func _wants_to_defend() -> bool:
	match get_setting(&"when"):
		When.ALWAYS:
			return true
		When.AFTER_FIRST:
			return _t - _last_hurt < STRING_TICKS
		When.P25:
			return _rng.randf() < 0.25
		When.P50:
			return _rng.randf() < 0.5
		When.P75:
			return _rng.randf() < 0.75
	return true


func _move(dist: float, toward: Vector2) -> Vector2:
	var attacking: bool = get_setting(&"offense") != Offense.IDLE
	match get_setting(&"movement"):
		Movement.CHASE:
			return toward if dist > 1.6 else Vector2.ZERO
		Movement.STRAFE:
			if _t % 150 == 0:
				_strafe_dir = -_strafe_dir
			var side: Vector2 = Vector2(-toward.y, toward.x) * _strafe_dir
			if attacking and _wait <= 0 and dist > ATTACK_RANGE:
				return toward
			if dist > 3.2:
				return (side + toward).normalized()
			if dist < 2.2:
				return (side - toward).normalized()
			return side
	return Vector2.ZERO


## Runs its attack loop. Returns whether it is attacking (guard down) this tick.
func _offense(f: NetCodec.InputFrame, me: Player, dist: float, t: CombatTuning) -> bool:
	var offense: int = get_setting(&"offense")
	if offense == Offense.IDLE:
		_attack = -1
		return false
	var busy: bool = me.fight.is_stunned() or me.fight.action == A.DASH and _attack != Offense.DASH_ATTACK
	if _attack < 0:
		_wait -= 1
		var reach: float = DASH_ATTACK_RANGE if _next_kind(offense, false) == Offense.DASH_ATTACK else ATTACK_RANGE
		if _wait > 0 or busy or dist > reach or _hold_left > 0 or _press_in >= 0:
			return false
		_attack = _next_kind(offense, true)
		_attack_t = _t
	var k: int = _t - _attack_t
	var done: bool = false
	match _attack:
		Offense.JABS:
			if k == 0 or k == 12 or k == 24:
				_want_light = 6
			done = k > 30 and not me.fight.is_attacking()
		Offense.HEAVY:
			if k == 0:
				_want_heavy = 6
			done = k > 4 and not me.fight.is_attacking()
		Offense.BARRAGE:
			f.barrage = k < 50
			done = k >= 50 and not me.fight.is_barrage()
		Offense.DASH_ATTACK:
			if k == 0:
				_want_dash = 4
			elif k == t.dash_attack_from:
				_want_light = 8
			done = k > t.dash_attack_from + 4 and not me.fight.is_attacking() and me.fight.action != A.DASH
		Offense.HAMON:
			var ready: bool = me.fight.hamon >= CombatTuning.hamon_units(t.hamon_strike_cost)
			f.breathe = not ready or k < 200
			if ready and _want_light == 0 and me.fight.action == A.BREATHE:
				_want_light = 4
			done = (ready and k > 10 and me.fight.action != A.BREATHE and not me.fight.is_attacking()) or k > 300
	if done or me.fight.is_stunned():
		_attack = -1
		_wait = OFFENSE_GAP
		f.breathe = false
		return false
	return true


var _random_next: int = Offense.JABS


## The attack to throw next (Random picks one; `commit` moves on to a new pick).
func _next_kind(offense: int, commit: bool) -> int:
	if offense != Offense.RANDOM:
		return offense
	var kind: int = _random_next
	if commit:
		_random_next = [Offense.JABS, Offense.HEAVY, Offense.BARRAGE, Offense.DASH_ATTACK, Offense.HAMON][_rng.randi() % 5]
	return kind
