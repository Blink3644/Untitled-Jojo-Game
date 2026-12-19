class_name NetCodec
extends RefCounted
## Encoding and validation helpers for network messages.
## Layout changes need no version bump: NetFingerprint rejects joins between different builds.

const FLAG_JUMP: int = 1
const FLAG_SPRINT: int = 2
const FLAG_LIGHT: int = 4
const FLAG_HEAVY: int = 8
const FLAG_DASH: int = 16
const FLAG_BARRAGE: int = 32
const FLAG_GUARD: int = 64
const FLAG_BREATHE: int = 128
const FLAG_GRAB: int = 256
const FLAG_KICK: int = 512
const FLAG_SPECIAL: int = 1024
const MAX_NAME_LENGTH: int = 16
const DEFAULT_NAME: String = "Player"


## One tick of player input. Clients send these to the host; the host never trusts anything else.
class InputFrame:
	var seq: int = 0
	var move: Vector2 = Vector2.ZERO
	var yaw: float = 0.0
	var jump: bool = false
	var sprint: bool = false
	## Fight buttons: light, heavy and dash are buffered presses; barrage, guard and
	## breathe are held.
	var light: bool = false
	var heavy: bool = false
	var dash: bool = false
	var barrage: bool = false
	var guard: bool = false
	var breathe: bool = false
	## Buffered press, like light.
	var grab: bool = false
	## Buffered press, like light.
	var kick: bool = false
	## Buffered press: the special move (Donut).
	var special: bool = false
	## Where the player wants to face (world yaw): toward the lock-on target, or the way
	## it moves. The client chooses it, like the camera yaw.
	var face: float = 0.0
	## Client-only, never sent: where the client's prediction put the player after this input.
	var predicted_position: Vector3 = Vector3.ZERO
	## Client-only, never sent: the predicted fight state after this input.
	var predicted_fight: FighterState = null


static func pack_input(f: InputFrame) -> Array:
	var flags: int = 0
	if f.jump:
		flags |= FLAG_JUMP
	if f.sprint:
		flags |= FLAG_SPRINT
	if f.light:
		flags |= FLAG_LIGHT
	if f.heavy:
		flags |= FLAG_HEAVY
	if f.dash:
		flags |= FLAG_DASH
	if f.barrage:
		flags |= FLAG_BARRAGE
	if f.guard:
		flags |= FLAG_GUARD
	if f.breathe:
		flags |= FLAG_BREATHE
	if f.grab:
		flags |= FLAG_GRAB
	if f.kick:
		flags |= FLAG_KICK
	if f.special:
		flags |= FLAG_SPECIAL
	return [f.seq, f.move, f.yaw, flags, f.face]


## Returns null if the data is malformed, so the host can drop it.
static func unpack_input(data: Variant) -> InputFrame:
	if typeof(data) != TYPE_ARRAY:
		return null
	var a: Array = data
	if a.size() != 5:
		return null
	if typeof(a[0]) != TYPE_INT or typeof(a[1]) != TYPE_VECTOR2 or typeof(a[2]) != TYPE_FLOAT or typeof(a[3]) != TYPE_INT \
			or typeof(a[4]) != TYPE_FLOAT:
		return null
	var move: Vector2 = a[1]
	var yaw: float = a[2]
	var face: float = a[4]
	if not move.is_finite() or not is_finite(yaw) or not is_finite(face):
		return null
	var flags: int = a[3]
	var f := InputFrame.new()
	f.seq = a[0]
	f.move = move.limit_length(1.0)
	f.yaw = wrapf(yaw, -PI, PI)
	f.jump = (flags & FLAG_JUMP) != 0
	f.sprint = (flags & FLAG_SPRINT) != 0
	f.light = (flags & FLAG_LIGHT) != 0
	f.heavy = (flags & FLAG_HEAVY) != 0
	f.dash = (flags & FLAG_DASH) != 0
	f.barrage = (flags & FLAG_BARRAGE) != 0
	f.guard = (flags & FLAG_GUARD) != 0
	f.breathe = (flags & FLAG_BREATHE) != 0
	f.grab = (flags & FLAG_GRAB) != 0
	f.kick = (flags & FLAG_KICK) != 0
	f.special = (flags & FLAG_SPECIAL) != 0
	f.face = wrapf(face, -PI, PI)
	return f


## Character model ids are file names: letters, digits, _ and - only, at most 40 long.
## Anything else becomes "" (the default model for that side).
static func sanitize_model_id(raw: String) -> String:
	if raw.length() > 40:
		return ""
	for c: String in raw:
		if not (c.is_valid_identifier() or c == "-" or (c >= "0" and c <= "9")):
			return ""
	return raw


static func sanitize_name(raw: String) -> String:
	var cleaned: String = ""
	for c: String in raw.strip_edges():
		if c.unicode_at(0) >= 32:
			cleaned += c
	cleaned = cleaned.strip_edges().left(MAX_NAME_LENGTH)
	return cleaned if not cleaned.is_empty() else DEFAULT_NAME


## Parses user args given after "--" on the command line, e.g. `-- --host --name=Elijah --sim-latency=100`.
static func parse_user_args(args: PackedStringArray) -> Dictionary[String, String]:
	var out: Dictionary[String, String] = {}
	for arg: String in args:
		var trimmed: String = arg.trim_prefix("--")
		var eq: int = trimmed.find("=")
		if eq == -1:
			out[trimmed] = ""
		else:
			out[trimmed.substr(0, eq)] = trimmed.substr(eq + 1)
	return out
