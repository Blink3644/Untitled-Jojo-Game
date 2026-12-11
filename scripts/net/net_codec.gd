class_name NetCodec
extends RefCounted
## Encoding and validation helpers for network messages.
## Bump Lobby.PROTOCOL_VERSION whenever a message layout here changes.

const FLAG_JUMP: int = 1
const FLAG_SPRINT: int = 2
const MAX_NAME_LENGTH: int = 16
const DEFAULT_NAME: String = "Player"


## One tick of player input. Clients send these to the host; the host never trusts anything else.
class InputFrame:
	var seq: int = 0
	var move: Vector2 = Vector2.ZERO
	var yaw: float = 0.0
	var jump: bool = false
	var sprint: bool = false

	func copy_without_jump() -> InputFrame:
		var f := InputFrame.new()
		f.seq = seq
		f.move = move
		f.yaw = yaw
		f.sprint = sprint
		return f


static func pack_input(f: InputFrame) -> Array:
	var flags: int = 0
	if f.jump:
		flags |= FLAG_JUMP
	if f.sprint:
		flags |= FLAG_SPRINT
	return [f.seq, f.move, f.yaw, flags]


## Returns null if the data is malformed, so the host can drop it.
static func unpack_input(data: Variant) -> InputFrame:
	if typeof(data) != TYPE_ARRAY:
		return null
	var a: Array = data
	if a.size() != 4:
		return null
	if typeof(a[0]) != TYPE_INT or typeof(a[1]) != TYPE_VECTOR2 or typeof(a[2]) != TYPE_FLOAT or typeof(a[3]) != TYPE_INT:
		return null
	var move: Vector2 = a[1]
	var yaw: float = a[2]
	if not move.is_finite() or not is_finite(yaw):
		return null
	var flags: int = a[3]
	var f := InputFrame.new()
	f.seq = a[0]
	f.move = move.limit_length(1.0)
	f.yaw = wrapf(yaw, -PI, PI)
	f.jump = (flags & FLAG_JUMP) != 0
	f.sprint = (flags & FLAG_SPRINT) != 0
	return f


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
