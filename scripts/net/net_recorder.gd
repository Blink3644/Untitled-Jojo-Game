class_name NetRecorder
extends Node
## Online session recorder. During an online match the host and the client each write a
## compact per-tick log of the simulation (what the host decided, what the client
## predicted, every correction, hit, ping and hitch), and each sends its log to the other
## side as it goes, so whichever PC you look at holds both halves of the session.
##
## Files: user://netlogs/<session>/host.log and client.log (written on this machine), or
## host.received.log / client.received.log (copied over the network from the other side;
## the last second or so can be missing if the match ended abruptly).
## The analysis script that lines the two logs up lives outside the repo, on Elijah's PC.
##
## Lines are tab separated, one record per line, first field is the record type
## (format in docs/netlog.md). `ms` is milliseconds since this side started recording,
## `tick` is Engine.get_physics_frames(). The two sides line up by input seq, not by clock.
##
## Off with --no-netlog. Only runs while another peer is connected (solo and dummy
## training write nothing).

const FORMAT_VERSION: int = 1
const ROOT: String = "user://netlogs"
## Sessions kept on disk; older session folders are deleted when a new one starts.
const KEEP_SESSIONS: int = 15
## A session stops writing past this size (the host writes ~40 MB an hour).
const MAX_FILE_BYTES: int = 96 * 1024 * 1024
const FLUSH_INTERVAL_S: float = 0.5
const SEND_INTERVAL_S: float = 1.0
## Received chunks: caps on what the other side may send us (compressed and unpacked).
const MAX_CHUNK_BYTES: int = 512 * 1024
const MAX_UNPACKED_BYTES: int = 4 * 1024 * 1024
## The channel for log chunks, apart from game traffic (channel 0), so a big reliable
## chunk never holds up movement or hits.
const CHANNEL: int = 3
## FighterState.pack() field names, for naming what differs in a correction.
const FIGHT_FIELDS: PackedStringArray = ["action", "frame", "combo", "stamina", "stamina_delay", "barrage_cd", "stun",
	"serial", "hp", "dash_yaw", "hamon", "breath_cd", "guard_age", "parry_window", "guard_cd", "slow", "time_acc",
	"dash_grace", "clash_taps", "slow_in", "rush_answer", "barrage_held", "tap_cd", "break_until", "special_cd"]

var enabled: bool = true
var active: bool = false
var session_id: String = ""
var role: String = ""
## The peer whose log we exchange with (1 for a client; the client's id for the host).
var other_peer: int = 0
var folder: String = ""

var _file: FileAccess = null
var _received: FileAccess = null
var _buf: PackedStringArray = []
var _outgoing: String = ""
var _t0: int = 0
var _bytes: int = 0
var _received_bytes: int = 0
var _flush_left: float = FLUSH_INTERVAL_S
var _send_left: float = SEND_INTERVAL_S
var _second_left: float = 1.0
var _frames_this_second: int = 0
var _ticks_at_second: int = 0
var _full: bool = false


## A new session id from this machine's clock (the host makes it; the client is told it).
static func new_session_id() -> String:
	var t: Dictionary = Time.get_datetime_dict_from_system()
	return "%04d-%02d-%02d_%02d-%02d-%02d_%04x" % [t["year"], t["month"], t["day"], t["hour"], t["minute"], t["second"],
		randi() % 0x10000]


## Session ids become folder names, so a client only accepts the host's in this shape.
static func valid_session_id(id: String) -> bool:
	var re := RegEx.create_from_string("^\\d{4}-\\d{2}-\\d{2}_\\d{2}-\\d{2}-\\d{2}_[0-9a-f]{4}$")
	return re.search(id) != null


func start(id: String, my_role: String, peer: int, header: Dictionary = {}) -> void:
	if not enabled:
		return
	stop("new session")
	if not valid_session_id(id):
		push_warning("[netlog] bad session id %s, not recording" % id)
		return
	folder = "%s/%s" % [ROOT, id]
	if DirAccess.make_dir_recursive_absolute(folder) != OK:
		push_warning("[netlog] can't create %s" % folder)
		return
	_prune_old(id)
	_file = FileAccess.open("%s/%s.log" % [folder, my_role], FileAccess.WRITE)
	if _file == null:
		push_warning("[netlog] can't write in %s" % folder)
		return
	session_id = id
	role = my_role
	other_peer = peer
	active = true
	_full = false
	_t0 = Time.get_ticks_msec()
	_bytes = 0
	_received_bytes = 0
	_outgoing = ""
	_buf.clear()
	_ticks_at_second = Engine.get_physics_frames()
	_frames_this_second = 0
	var info: Dictionary = {
		"role": my_role, "peer": multiplayer.get_unique_id(), "other_peer": peer, "session": id,
		"started": Time.get_datetime_string_from_system(true), "tick_rate": Engine.physics_ticks_per_second,
		"time_scale": Engine.time_scale,
		# Enum names, so the analysis script never needs updating when moves are added.
		"actions": ",".join(FighterState.Action.keys()), "results": ",".join(FighterSim.HitResult.keys()),
		"fight_fields": ",".join(FIGHT_FIELDS),
	}
	info.merge(header)
	_buf.append("#netlog %d" % FORMAT_VERSION)
	for key: String in info:
		_buf.append("#%s=%s" % [key, str(info[key])])
	print("[netlog] recording %s as %s in %s" % [id, my_role, ProjectSettings.globalize_path(folder)])


func stop(reason: String) -> void:
	if not active:
		return
	event("end %s" % reason)
	_flush()
	_send_chunk()
	_file.close()
	_file = null
	if _received != null:
		_received.close()
		_received = null
	active = false
	print("[netlog] stopped (%s), %.1f MB written" % [reason, _bytes / 1048576.0])


func _process(delta: float) -> void:
	if not active:
		return
	_frames_this_second += 1
	_second_left -= delta
	if _second_left <= 0.0:
		# Once a second: frame rate and physics ticks actually run, to spot hitches.
		var ticks: int = Engine.get_physics_frames() - _ticks_at_second
		_ticks_at_second = Engine.get_physics_frames()
		line("F\t%d\t%d\t%d\t%d\t%.1f\t%.1f" % [_ms(), _tick(), _frames_this_second, ticks,
			Performance.get_monitor(Performance.TIME_PROCESS) * 1000.0,
			Performance.get_monitor(Performance.TIME_PHYSICS_PROCESS) * 1000.0])
		_frames_this_second = 0
		_second_left += 1.0
	_flush_left -= delta
	if _flush_left <= 0.0:
		_flush_left = FLUSH_INTERVAL_S
		_flush()
	_send_left -= delta
	if _send_left <= 0.0:
		_send_left = SEND_INTERVAL_S
		_send_chunk()


func line(text: String) -> void:
	if active and not _full:
		_buf.append(text)


func _ms() -> int:
	return Time.get_ticks_msec() - _t0


func _tick() -> int:
	return Engine.get_physics_frames()


func _flush() -> void:
	if _buf.is_empty() or _file == null:
		return
	var text: String = "\n".join(_buf) + "\n"
	_buf.clear()
	_bytes += text.length()
	if _bytes > MAX_FILE_BYTES:
		_full = true
		text += "E\t%d\t%d\tlog full, stopped writing\n" % [_ms(), _tick()]
	_file.store_string(text)
	_outgoing += text


# --- Records ------------------------------------------------------------------------

## Host, every tick, every player: the authoritative result. `seq` is the input the host
## just simulated (the client's own numbering for a client's player); `used` is how many
## of that client's inputs this tick consumed (0 = starved, waiting for input; 2+ = catching
## up a backlog); `queue` is what is still waiting.
func host_state(peer: int, pos: Vector3, v: Vector3, facing: float, s: FighterState, seq: int, used: int, queue: int) -> void:
	if not active:
		return
	line("S\t%d\t%d\t%d\t%d\t%d\t%d\t%.3f\t%.3f\t%.3f\t%.2f\t%.2f\t%.2f\t%.3f\t%d\t%d\t%d\t%d\t%d\t%d" % [_ms(), _tick(),
		peer, seq, used, queue, pos.x, pos.y, pos.z, v.x, v.y, v.z, facing,
		s.action, s.frame, s.serial, s.hp, s.stamina, s.hamon])


## Owning client, every tick: the input it sent and where its own prediction put it.
func predicted(f: NetCodec.InputFrame, pos: Vector3, s: FighterState) -> void:
	if not active:
		return
	var input: Array = NetCodec.pack_input(f)
	line("P\t%d\t%d\t%d\t%.3f\t%.3f\t%.3f\t%d\t%d\t%d\t%d\t%d\t%.2f\t%.2f\t%.3f\t%.3f" % [_ms(), _tick(), f.seq,
		pos.x, pos.y, pos.z, s.action, s.frame, s.serial, s.hp, int(input[3]), f.move.x, f.move.y, f.yaw, f.face])


## Owning client: host state for an input disagreed with our prediction, so we rewound and
## replayed. `diverge` is how far the prediction for the acked input was from the host;
## `error` is the correction the player actually sees after replaying newer inputs.
func correction(ack: int, replayed: int, predicted_at_ack: Vector3, host_pos: Vector3, error: Vector3,
		predicted_fight: FighterState, host_fight: FighterState) -> void:
	if not active:
		return
	var diverge: float = predicted_at_ack.distance_to(host_pos) if predicted_fight != null else -1.0
	line("C\t%d\t%d\t%d\t%d\t%.3f\t%.3f\t%.3f\t%.3f\t%.3f\t%.3f\t%.3f\t%d\t%d\t%s" % [_ms(), _tick(), ack, replayed,
		diverge, error.length(), error.x, error.y, error.z, host_pos.x, host_pos.z, host_fight.action,
		predicted_fight.action if predicted_fight != null else -1, fight_diff(predicted_fight, host_fight)])


## Client: a host state for another player (host's own player or the dummy) arrived.
func remote_view(peer: int, ack: int, pos: Vector3, s: FighterState) -> void:
	if not active:
		return
	line("V\t%d\t%d\t%d\t%d\t%.3f\t%.3f\t%.3f\t%d\t%d\t%d" % [_ms(), _tick(), peer, ack, pos.x, pos.y, pos.z,
		s.action, s.frame, s.serial])


## Host: lag compensation for one swing against one target. `rewind` seconds back,
## `seen` where the attacker saw the target, `now` where it really is.
func lag_comp(attacker: int, target: int, action: int, rewind: float, seen: Vector3, now: Vector3, reached: bool) -> void:
	if not active:
		return
	line("L\t%d\t%d\t%d\t%d\t%d\t%.3f\t%.3f\t%.3f\t%.3f\t%.3f\t%.3f\t%d" % [_ms(), _tick(), attacker, target,
		action, rewind, seen.x, seen.z, now.x, now.z, seen.distance_to(now), int(reached)])


## A host-confirmed hit or grab outcome (Arena hit args), on the host ("H") when it's
## decided or on the client ("h") when it arrives.
func hit(args: Array, received: bool) -> void:
	if not active:
		return
	var parts: PackedStringArray = []
	for a: Variant in args:
		parts.append(str(a))
	line("%s\t%d\t%d\t%s" % ["h" if received else "H", _ms(), _tick(), "\t".join(parts)])


func ping(peer: int, rtt_ms: int) -> void:
	line("N\t%d\t%d\t%d\t%d" % [_ms(), _tick(), peer, rtt_ms])


func event(text: String) -> void:
	line("E\t%d\t%d\t%s" % [_ms(), _tick(), text.replace("\t", " ").replace("\n", " ")])


## Names of the fight-state fields that differ ("-" if none).
static func fight_diff(a: FighterState, b: FighterState) -> String:
	if a == null or b == null:
		return "?"
	var pa: Array = a.pack()
	var pb: Array = b.pack()
	var names: PackedStringArray = []
	for i: int in mini(pa.size(), FIGHT_FIELDS.size()):
		var same: bool = is_equal_approx(float(pa[i]), float(pb[i])) if i == 9 else pa[i] == pb[i]
		if not same:
			names.append("%s:%s>%s" % [FIGHT_FIELDS[i], str(pa[i]), str(pb[i])])
	return "-" if names.is_empty() else ",".join(names)


# --- Exchange with the other side ----------------------------------------------------

func _send_chunk() -> void:
	if _outgoing.is_empty() or other_peer == 0 or not multiplayer.has_multiplayer_peer():
		return
	if not multiplayer.get_peers().has(other_peer):
		return
	var raw: PackedByteArray = _outgoing.to_utf8_buffer()
	_outgoing = ""
	var packed: PackedByteArray = raw.compress(FileAccess.COMPRESSION_ZSTD)
	if packed.size() > MAX_CHUNK_BYTES:
		return  # Only after a very long stall; the local file still has it.
	_receive_chunk.rpc_id(other_peer, session_id, role, raw.size(), packed)


@rpc("any_peer", "call_remote", "reliable", CHANNEL)
func _receive_chunk(id: String, sender_role: String, raw_size: int, packed: PackedByteArray) -> void:
	if not active or id != session_id or multiplayer.get_remote_sender_id() != other_peer:
		return
	if sender_role == role or (sender_role != "host" and sender_role != "client"):
		return
	if packed.size() > MAX_CHUNK_BYTES or raw_size <= 0 or raw_size > MAX_UNPACKED_BYTES:
		return
	if _received_bytes + raw_size > MAX_FILE_BYTES:
		return
	var raw: PackedByteArray = packed.decompress(raw_size, FileAccess.COMPRESSION_ZSTD)
	if raw.size() != raw_size:
		return
	if _received == null:
		_received = FileAccess.open("%s/%s.received.log" % [folder, sender_role], FileAccess.WRITE)
		if _received == null:
			return
	_received.store_buffer(raw)
	_received_bytes += raw_size


func _prune_old(keep_id: String) -> void:
	var dir := DirAccess.open(ROOT)
	if dir == null:
		return
	var names: PackedStringArray = []
	for d: String in dir.get_directories():
		if valid_session_id(d) and d != keep_id:
			names.append(d)
	names.sort()  # Ids start with the date, so oldest first.
	while names.size() >= KEEP_SESSIONS:
		_remove_tree("%s/%s" % [ROOT, names[0]])
		names.remove_at(0)


static func _remove_tree(path: String) -> void:
	var dir := DirAccess.open(path)
	if dir == null:
		return
	for f: String in dir.get_files():
		dir.remove(f)
	DirAccess.remove_absolute(path)
