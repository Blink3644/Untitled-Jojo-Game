class_name FighterState
extends RefCounted
## A fighter's combat state: what it is doing and for how long, and its stamina. The
## host owns it and sends it with every movement update; the owning client predicts it
## from its own inputs with FighterSim, the same way it predicts movement, so its own
## moves start on the first frame. Everything except hp changes only through
## FighterSim.step() (deterministic from inputs) or FighterSim.apply_hit() (host only).

enum Action { NONE, JAB, HEAVY, BARRAGE, DASH, GUARD, HITSTUN, BLOCKSTUN, GUARD_BROKEN, KO, BREATHE, HAMON_STRIKE, HAMON_SPECIAL,
	STAGGERED, DASH_JAB, DASH_HEAVY, DASH_BARRAGE, CLASH, GRAB, THROWING, GRABBED,
	BARRAGE_FINISHER, KNOCKDOWN, FRONT_KICK, LOW_KICK, ROUND_KICK, DONUT, DONUT_HOLD, IMPALED }
const LAST_ACTION: Action = Action.IMPALED

## Fields in network order. Host and client must match: NetFingerprint checks that on join.
const PACKED_SIZE: int = 25
## Stamina is kept in tenths of a point, so it stays a whole number (exact on host and client).
const STAMINA_SCALE: int = 10
## Hamon is kept in hundredths, fine enough for its slow fade to be exact per tick.
const HAMON_SCALE: int = 100

var action: Action = Action.NONE
## Frames since the action started (0 on its first frame).
var frame: int = 0
## Which jab of the light combo (0-based) while action is JAB.
var combo: int = 0
## Stamina in tenths (see STAMINA_SCALE).
var stamina: int = 1000
## Frames until stamina starts coming back.
var stamina_delay: int = 0
## Frames until another barrage is allowed.
var barrage_cd: int = 0
## Length of the current stun (HITSTUN, BLOCKSTUN, GUARD_BROKEN, KNOCKDOWN), in frames.
var stun: int = 0
## Counts up every time an action starts, so effects and animations can tell a new jab
## from the same jab seen twice.
var serial: int = 0
var hp: int = 100
## Direction of the current dash (world yaw, same convention as facing).
var dash_yaw: float = 0.0
## Hamon in hundredths of a point (see HAMON_SCALE), charged by breathing.
var hamon: int = 0
## Frames until you can breathe again after running out of breath.
var breath_cd: int = 0
## Frames the guard button has been held (0 while released). A guard pressed this
## recently turns a hit into a perfect block.
var guard_age: int = 0
## Perfect-block window of the current guard press, in frames: short if the guard was
## let go of and pressed again just before (anti-spam).
var parry_window: int = 0
## Frames after letting go of guard during which a new press gets the short window.
var guard_cd: int = 0
## Physics ticks of slow time left (FighterSim.time_rate), and the slow-time clock in
## hundredths of a fight frame (a fight frame passes each time it reaches 100).
var slow: int = 0
var time_acc: int = 0
## Physics ticks until slow time starts. The host sets this a round trip ahead, so a
## remote player learns of the slowdown before it begins and its prediction stays right.
var slow_in: int = 0
## Frames during which a barrage may start out of blockstun: set when a barrage hit is
## blocked, so the blocker can answer with its own barrage (a clash).
var rush_answer: int = 0
## 1 while the barrage button is held (taps in a clash are counted on each press).
var barrage_held: int = 0
## Physics ticks until another clash tap can count.
var tap_cd: int = 0
## Frames after a dash ends during which an attack comes out as its dash version.
var dash_grace: int = 0
## Barrage clash: taps of the barrage button so far.
var clash_taps: int = 0
## Caught in a grab: the last frame of the hold on which grab breaks free. The host sets
## it from the break window plus this fighter's round trip, so a remote player who sees
## the catch late still gets the whole window.
var break_until: int = 0
## Frames until the Donut special can be used again.
var special_cd: int = 0


func pack() -> Array:
	return [int(action), frame, combo, stamina, stamina_delay, barrage_cd, stun, serial, hp, dash_yaw, hamon, breath_cd,
		guard_age, parry_window, guard_cd, slow, time_acc, dash_grace, clash_taps, slow_in, rush_answer, barrage_held, tap_cd, break_until, special_cd]


## Returns null if the data is malformed.
static func unpack(data: Variant) -> FighterState:
	if typeof(data) != TYPE_ARRAY or (data as Array).size() != PACKED_SIZE:
		return null
	var a: Array = data
	for i: int in PACKED_SIZE:
		if i != 9 and typeof(a[i]) != TYPE_INT:
			return null
	if typeof(a[9]) != TYPE_FLOAT or not is_finite(a[9]):
		return null
	if int(a[0]) < 0 or int(a[0]) > LAST_ACTION:
		return null
	var s := FighterState.new()
	s.action = a[0] as Action
	s.frame = a[1]
	s.combo = a[2]
	s.stamina = a[3]
	s.stamina_delay = a[4]
	s.barrage_cd = a[5]
	s.stun = a[6]
	s.serial = a[7]
	s.hp = a[8]
	s.dash_yaw = a[9]
	s.hamon = a[10]
	s.breath_cd = a[11]
	s.guard_age = a[12]
	s.parry_window = a[13]
	s.guard_cd = a[14]
	s.slow = a[15]
	s.time_acc = a[16]
	s.dash_grace = a[17]
	s.clash_taps = a[18]
	s.slow_in = a[19]
	s.rush_answer = a[20]
	s.barrage_held = a[21]
	s.tap_cd = a[22]
	s.break_until = a[23]
	s.special_cd = a[24]
	return s


func copy() -> FighterState:
	return FighterState.unpack(pack())


func copy_from(other: FighterState) -> void:
	action = other.action
	frame = other.frame
	combo = other.combo
	stamina = other.stamina
	stamina_delay = other.stamina_delay
	barrage_cd = other.barrage_cd
	stun = other.stun
	serial = other.serial
	hp = other.hp
	dash_yaw = other.dash_yaw
	hamon = other.hamon
	breath_cd = other.breath_cd
	guard_age = other.guard_age
	parry_window = other.parry_window
	guard_cd = other.guard_cd
	slow = other.slow
	time_acc = other.time_acc
	dash_grace = other.dash_grace
	clash_taps = other.clash_taps
	slow_in = other.slow_in
	rush_answer = other.rush_answer
	barrage_held = other.barrage_held
	tap_cd = other.tap_cd
	break_until = other.break_until
	special_cd = other.special_cd


## Same simulation state (hp is left out: only the host changes it).
func same_as(other: FighterState) -> bool:
	return other != null and action == other.action and frame == other.frame and combo == other.combo \
		and stamina == other.stamina and stamina_delay == other.stamina_delay and barrage_cd == other.barrage_cd \
		and stun == other.stun and serial == other.serial and is_equal_approx(dash_yaw, other.dash_yaw) \
		and hamon == other.hamon and breath_cd == other.breath_cd and guard_age == other.guard_age \
		and parry_window == other.parry_window and guard_cd == other.guard_cd and slow == other.slow \
		and time_acc == other.time_acc and dash_grace == other.dash_grace and clash_taps == other.clash_taps and slow_in == other.slow_in and rush_answer == other.rush_answer \
		and barrage_held == other.barrage_held and tap_cd == other.tap_cd and break_until == other.break_until \
		and special_cd == other.special_cd


func is_stunned() -> bool:
	return action == Action.HITSTUN or action == Action.BLOCKSTUN or action == Action.GUARD_BROKEN \
		or action == Action.STAGGERED or action == Action.GRABBED or action == Action.IMPALED \
		or action == Action.KNOCKDOWN


func is_attacking() -> bool:
	return action == Action.JAB or action == Action.HEAVY or is_barrage() \
		or action == Action.HAMON_STRIKE or action == Action.HAMON_SPECIAL \
		or action == Action.DASH_JAB or action == Action.DASH_HEAVY or action == Action.BARRAGE_FINISHER \
		or is_kick()


## A kick of any kind (front kick to the gut, low kick to the legs, heavy round kick).
func is_kick() -> bool:
	return action == Action.FRONT_KICK or action == Action.LOW_KICK or action == Action.ROUND_KICK


## A barrage of either kind (the dash barrage drives forward first).
func is_barrage() -> bool:
	return action == Action.BARRAGE or action == Action.DASH_BARRAGE


func is_guarding() -> bool:
	return action == Action.GUARD or action == Action.BLOCKSTUN


## Stamina as a 0..1 fraction of `max_points`.
func stamina_fraction(max_points: float) -> float:
	return clampf(stamina / (max_points * STAMINA_SCALE), 0.0, 1.0)


## Hamon as a 0..1 fraction of `max_points`.
func hamon_fraction(max_points: float) -> float:
	return clampf(hamon / (max_points * HAMON_SCALE), 0.0, 1.0)
