class_name FighterState
extends RefCounted
## A fighter's combat state: what it is doing and for how long, and its stamina. The
## host owns it and sends it with every movement update; the owning client predicts it
## from its own inputs with FighterSim, the same way it predicts movement, so its own
## moves start on the first frame. Everything except hp changes only through
## FighterSim.step() (deterministic from inputs) or FighterSim.apply_hit() (host only).

enum Action { NONE, JAB, HEAVY, BARRAGE, DASH, GUARD, HITSTUN, BLOCKSTUN, GUARD_BROKEN, KO }

## Fields in network order. Bump Lobby.PROTOCOL_VERSION if this changes.
const PACKED_SIZE: int = 10
## Stamina is kept in tenths of a point, so it stays a whole number (exact on host and client).
const STAMINA_SCALE: int = 10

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
## Length of the current stun (HITSTUN, BLOCKSTUN, GUARD_BROKEN), in frames.
var stun: int = 0
## Counts up every time an action starts, so effects and animations can tell a new jab
## from the same jab seen twice.
var serial: int = 0
var hp: int = 100
## Direction of the current dash (world yaw, same convention as facing).
var dash_yaw: float = 0.0


func pack() -> Array:
	return [int(action), frame, combo, stamina, stamina_delay, barrage_cd, stun, serial, hp, dash_yaw]


## Returns null if the data is malformed.
static func unpack(data: Variant) -> FighterState:
	if typeof(data) != TYPE_ARRAY or (data as Array).size() != PACKED_SIZE:
		return null
	var a: Array = data
	for i: int in PACKED_SIZE - 1:
		if typeof(a[i]) != TYPE_INT:
			return null
	if typeof(a[9]) != TYPE_FLOAT or not is_finite(a[9]):
		return null
	if int(a[0]) < 0 or int(a[0]) > Action.KO:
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


## Same simulation state (hp is left out: only the host changes it).
func same_as(other: FighterState) -> bool:
	return other != null and action == other.action and frame == other.frame and combo == other.combo \
		and stamina == other.stamina and stamina_delay == other.stamina_delay and barrage_cd == other.barrage_cd \
		and stun == other.stun and serial == other.serial and is_equal_approx(dash_yaw, other.dash_yaw)


func is_stunned() -> bool:
	return action == Action.HITSTUN or action == Action.BLOCKSTUN or action == Action.GUARD_BROKEN


func is_attacking() -> bool:
	return action == Action.JAB or action == Action.HEAVY or action == Action.BARRAGE


func is_guarding() -> bool:
	return action == Action.GUARD or action == Action.BLOCKSTUN


## Stamina as a 0..1 fraction of `max_points`.
func stamina_fraction(max_points: float) -> float:
	return clampf(stamina / (max_points * STAMINA_SCALE), 0.0, 1.0)
