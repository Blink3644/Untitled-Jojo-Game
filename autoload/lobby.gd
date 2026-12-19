extends Node
## Networking autoload: hosting, joining, the player registry, ping and simulated latency.
## The host (peer 1) is authoritative. Every game message goes through send(), so --sim-latency applies to all of it.

signal players_changed
signal pings_changed
signal join_failed(reason: String)

const DEFAULT_PORT: int = 7000
## M1 is a two-player duel: the host plus one client.
const MAX_CLIENTS: int = 1
const PING_INTERVAL_S: float = 1.0
const KICK_DELAY_S: float = 0.5
const MENU_SCENE: String = "res://scenes/main_menu.tscn"
const ARENA_SCENE: String = "res://scenes/arena.tscn"

var local_name: String = NetCodec.DEFAULT_NAME
## Character model id this player picked on the menu ("" = the side's default).
var local_character: String = ""
## peer id -> display name. Owned by the host and copied to clients.
var players: Dictionary[int, String] = {}
## peer id -> character model id. Owned by the host and copied to clients.
var characters: Dictionary[int, String] = {}
## peer id -> round-trip time in ms, measured by the host.
var pings: Dictionary[int, int] = {}
## Added delay on every outgoing message, in ms. Set it on both instances to get that much round trip.
var sim_latency_ms: int = 0
## --bot: the local player walks in circles and jumps on its own, for hands-free network tests.
var bot_mode: bool = false
## --bot-focus=grab: the bots stage one mechanic for demo videos (see Player._bot_input).
var bot_focus: String = ""
## Dev (--film-donut): the camera films the locked-on target close up from behind its
## shoulder, so Donut's fist out of the back and the hole show; no lock-on dot.
var film_donut: bool = false
var film_donut_angle: float = 22.0
## Dev, --film-dist=M: --film-donut's camera distance, framed on both fighters when wide.
var film_dist: float = 2.3
## Vs CPU: the difficulty (CpuBrain.Difficulty) of the CPU opponent the next hosted arena
## starts with, or -1 for none. Set by the main menu's VS CPU button, or --cpu=N.
var start_cpu: int = -1
## Test range: the next hosted arena starts with a training dummy. Set by the menu, or --range.
var start_dummy: bool = false
## Dev, --bot-cpu=N: the host's own fighter is played by a CpuBrain of that difficulty
## (with --cpu, two CPUs fight each other headless, to compare difficulties).
var bot_cpu: int = -1
## Dev, --bot-human: the host's own fighter is played like an average person (the dummy's
## brain on Human reaction, Mix defence at 50%, Random attacks, Chase), to test the CPU
## against someone who blocks some attacks, misses others and fights back.
var bot_human: bool = false
## --net-debug: print details of every prediction correction over 10 cm.
var net_debug: bool = false
## Shown on the main menu after a session ends.
var last_message: String = ""
## Set when a host refused us for running another downloaded version; the menu offers
## "Switch and join". {"tag", "title", "player", "address"}; empty otherwise.
var pending_mismatch: Dictionary = {}
## Address of the last join attempt (for rejoining after switching versions).
var last_join_address: String = ""
## Command-line --host / --join only fire once, not every time the menu reopens.
var auto_start_pending: bool = true
## Dev: --record-side films the duel from the side (CameraRig.film_side).
var film_side: bool = false
var film_side_fixed: int = 0

## Online session recorder (scripts/net/net_recorder.gd): per-tick logs of both sides.
var netlog: NetRecorder = null

var _outbox: Array[Dictionary] = []
var _ping_elapsed: float = 0.0


func _ready() -> void:
	var args: Dictionary[String, String] = NetCodec.parse_user_args(OS.get_cmdline_user_args())
	if args.has("sim-latency"):
		sim_latency_ms = maxi(0, args["sim-latency"].to_int())
	bot_mode = args.has("bot")
	bot_focus = args.get("bot-focus", "")
	net_debug = args.has("net-debug")
	if args.has("cpu"):
		start_cpu = clampi(args["cpu"].to_int(), 0, CpuBrain.DIFFICULTY_NAMES.size() - 1)
	start_dummy = args.has("range")
	bot_human = args.has("bot-human")
	if args.has("bot-cpu"):
		bot_cpu = clampi(args["bot-cpu"].to_int(), 0, CpuBrain.DIFFICULTY_NAMES.size() - 1)
	netlog = NetRecorder.new()
	netlog.name = "NetRecorder"
	netlog.enabled = not args.has("no-netlog")
	add_child(netlog)
	if args.has("name"):
		local_name = NetCodec.sanitize_name(args["name"])
	if args.has("character"):
		local_character = NetCodec.sanitize_model_id(args["character"])
	if args.has("slowmo"):
		# Dev, for recording on a slow machine: the whole game runs N times slower but
		# still steps the fight 60 times per game second (Godot's own --time-scale keeps
		# 60 ticks per real second, so fights ran N times too fast next to movement).
		var n: int = clampi(args["slowmo"].to_int(), 1, 8)
		Engine.time_scale = 1.0 / n
		Engine.physics_ticks_per_second = FighterSim.TICK_RATE / n
	film_side = args.has("record-side")
	film_donut = args.has("film-donut")
	# --film-donut=<degrees>: how far round from behind the target (90: side on).
	film_donut_angle = float(args.get("film-donut", "22")) if args.get("film-donut", "") != "" else 22.0
	# --record-side=1 / -1 keeps the camera on one side (default: the roomier side).
	film_side_fixed = signi(args.get("record-side", "0").to_int())
	film_dist = float(args.get("film-dist", "2.3"))
	if args.has("record"):
		var rec := FrameRecorder.new()
		rec.out_dir = args["record"]
		rec.delay = float(args.get("record-delay", "3"))
		rec.seconds = float(args.get("record-seconds", "30"))
		add_child(rec)
	if CharacterPack.is_present():
		print("[pack] using the local character pack next to the game")
	if sim_latency_ms > 0:
		print("[lobby] simulated latency: +%d ms per round trip (when set on both instances)" % sim_latency_ms)
	multiplayer.peer_disconnected.connect(_on_peer_disconnected)
	multiplayer.connected_to_server.connect(_on_connected_to_server)
	multiplayer.connection_failed.connect(_on_connection_failed)
	multiplayer.server_disconnected.connect(_on_server_disconnected)


func _process(delta: float) -> void:
	_flush_outbox()
	if multiplayer.has_multiplayer_peer() and multiplayer.is_server() and players.size() > 1:
		_ping_elapsed += delta
		if _ping_elapsed >= PING_INTERVAL_S:
			_ping_elapsed = 0.0
			_ping_clients()


## True when this launch was told to --host or --join on the command line (tests, bots).
func auto_start_pending_has_args() -> bool:
	var args: Dictionary[String, String] = NetCodec.parse_user_args(OS.get_cmdline_user_args())
	return auto_start_pending and (args.has("host") or args.has("join") or args.has("range"))


func host_game(player_name: String) -> Error:
	local_name = NetCodec.sanitize_name(player_name)
	var peer := ENetMultiplayerPeer.new()
	var err: Error = peer.create_server(DEFAULT_PORT, MAX_CLIENTS)
	if err != OK:
		return err
	multiplayer.multiplayer_peer = peer
	players = {1: local_name}
	characters = {1: local_character}
	pings = {1: 0}
	print("[lobby] hosting on port %d as %s" % [DEFAULT_PORT, local_name])
	get_tree().change_scene_to_file(ARENA_SCENE)
	return OK


func join_game(player_name: String, address: String) -> Error:
	local_name = NetCodec.sanitize_name(player_name)
	last_join_address = address.strip_edges()
	var peer := ENetMultiplayerPeer.new()
	var err: Error = peer.create_client(address.strip_edges(), DEFAULT_PORT)
	if err != OK:
		return err
	multiplayer.multiplayer_peer = peer
	print("[lobby] joining %s:%d as %s" % [address, DEFAULT_PORT, local_name])
	return OK


func leave() -> void:
	# Before the peer closes, so the last chunk of the log still reaches the other side.
	netlog.stop("left")
	if multiplayer.multiplayer_peer != null:
		multiplayer.multiplayer_peer.close()
	multiplayer.multiplayer_peer = null
	players.clear()
	characters.clear()
	pings.clear()
	_outbox.clear()


func is_online() -> bool:
	var peer: MultiplayerPeer = multiplayer.multiplayer_peer
	return peer != null and not (peer is OfflineMultiplayerPeer) \
		and peer.get_connection_status() == MultiplayerPeer.CONNECTION_CONNECTED


## Sends an RPC to one peer (or 0 for everyone), delayed by sim_latency_ms / 2 when latency is simulated.
func send(target: Node, peer: int, method: StringName, args: Array = []) -> void:
	if sim_latency_ms <= 0:
		_deliver(target, peer, method, args)
		return
	_outbox.append({
		"due": Time.get_ticks_msec() + sim_latency_ms / 2,
		"target": target,
		"peer": peer,
		"method": method,
		"args": args,
	})


func _flush_outbox() -> void:
	var now: int = Time.get_ticks_msec()
	while not _outbox.is_empty() and int(_outbox[0]["due"]) <= now:
		var m: Dictionary = _outbox.pop_front()
		_deliver(m["target"], m["peer"], m["method"], m["args"])


func _deliver(target: Variant, peer: int, method: StringName, args: Array) -> void:
	if not is_instance_valid(target) or not is_online():
		return
	var node: Node = target
	if not node.is_inside_tree():
		return
	# A message queued (or sent late) for a peer that has since left would error.
	if peer != 0 and peer != multiplayer.get_unique_id() and not multiplayer.get_peers().has(peer):
		return
	Callable(node, &"rpc_id").callv([peer, method] + args)


# --- Joining handshake -------------------------------------------------------

func _on_connected_to_server() -> void:
	send(self, 1, &"_register", [NetFingerprint.current(), local_name, local_character, CrashReporter.build_version()])


## version is the client's NetFingerprint (a String). Builds from before it sent an int,
## hence the Variant: they get the normal rejection instead of a silently dropped call.
@rpc("any_peer", "call_remote", "reliable")
func _register(version: Variant, player_name: String, character: String = "", build: String = "") -> void:
	if not multiplayer.is_server():
		return
	var sender: int = multiplayer.get_remote_sender_id()
	# Two downloaded builds compare release tags, so a friend on another release gets the
	# "Switch and join" offer. Anything else (a local or dev build on either side) must run
	# the same game files, which the fingerprint checks.
	var mine: String = CrashReporter.build_version()
	if Updater.is_release_tag(build) and Updater.is_release_tag(mine):
		if build != mine:
			send(self, sender, &"_rejected_build", [mine, Changelog.build_title(), local_name])
			_kick_later(sender)
			return
	elif str(version) != NetFingerprint.current():
		print("[lobby] refused peer %d: network fingerprint %s, ours %s" % [sender, str(version), NetFingerprint.current()])
		send(self, sender, &"_rejected", ["You and the host are on different versions of the game. Both need the same build."])
		_kick_later(sender)
		return
	if players.has(sender):
		return
	players[sender] = NetCodec.sanitize_name(player_name)
	characters[sender] = NetCodec.sanitize_model_id(character)
	pings[sender] = 0
	print("[lobby] %s joined (peer %d)" % [players[sender], sender])
	var session: String = NetRecorder.new_session_id()
	netlog.start(session, "host", sender, _netlog_header({"client_build": build, "client_name": players[sender]}))
	# Before _accepted (same reliable channel, so in order): the client records from the start.
	send(self, sender, &"_netlog_begin", [session])
	send(self, sender, &"_accepted", [players, characters])
	_broadcast_players()


## Client: the host started a recorded session; record ours under the same id.
@rpc("authority", "call_remote", "reliable")
func _netlog_begin(session: String) -> void:
	netlog.start(session, "client", 1, _netlog_header({"host_name": players.get(1, "")}))


func _netlog_header(extra: Dictionary) -> Dictionary:
	var h: Dictionary = {"build": CrashReporter.build_version(), "fingerprint": NetFingerprint.current(),
		"name": local_name, "character": local_character, "sim_latency_ms": sim_latency_ms}
	h.merge(extra)
	return h


@rpc("authority", "call_remote", "reliable")
func _accepted(player_list: Dictionary, character_list: Dictionary) -> void:
	players.assign(player_list)
	characters.assign(character_list)
	players_changed.emit()
	print("[lobby] joined as peer %d" % multiplayer.get_unique_id())
	get_tree().change_scene_to_file(ARENA_SCENE)


@rpc("authority", "call_remote", "reliable")
func _rejected(reason: String) -> void:
	_end_session(reason)


@rpc("authority", "call_remote", "reliable")
func _rejected_build(host_tag: String, host_title: String, host_player: String) -> void:
	var title: String = host_title if not host_title.is_empty() else host_tag
	pending_mismatch = {"tag": host_tag, "title": title, "player": NetCodec.sanitize_name(host_player), "address": last_join_address}
	_end_session("%s is on %s and you're on %s." % [NetCodec.sanitize_name(host_player), title, _my_title()])


func _my_title() -> String:
	var t: String = Changelog.build_title()
	return t if not t.is_empty() else CrashReporter.build_version()


@rpc("authority", "call_remote", "reliable")
func _sync_players(player_list: Dictionary, character_list: Dictionary) -> void:
	players.assign(player_list)
	characters.assign(character_list)
	players_changed.emit()


func _broadcast_players() -> void:
	for peer: int in players:
		if peer != 1:
			send(self, peer, &"_sync_players", [players, characters])
	players_changed.emit()


func _kick_later(peer: int) -> void:
	await get_tree().create_timer(KICK_DELAY_S + sim_latency_ms / 1000.0).timeout
	var enet := multiplayer.multiplayer_peer as ENetMultiplayerPeer
	if enet != null:
		enet.disconnect_peer(peer)


func _on_peer_disconnected(id: int) -> void:
	if not multiplayer.is_server():
		return
	if players.has(id):
		print("[lobby] %s left (peer %d)" % [players[id], id])
	if id == netlog.other_peer:
		netlog.stop("peer %d left" % id)
	players.erase(id)
	characters.erase(id)
	pings.erase(id)
	_broadcast_players()
	pings_changed.emit()


func _on_connection_failed() -> void:
	leave()
	join_failed.emit("Couldn't reach the host. Check the IP, that they pressed Host, and that you're both signed in to Tailscale.")


func _on_server_disconnected() -> void:
	_end_session("The host left the match.")


func _end_session(reason: String) -> void:
	print("[lobby] session ended: %s" % reason)
	leave()
	last_message = reason
	get_tree().change_scene_to_file(MENU_SCENE)


# --- Ping ----------------------------------------------------------------

func _ping_clients() -> void:
	var now: int = Time.get_ticks_msec()
	for peer: int in players:
		if peer != 1:
			send(self, peer, &"_ping", [now])
			send(self, peer, &"_sync_pings", [pings])
	pings_changed.emit()


@rpc("authority", "call_remote", "unreliable")
func _ping(sent_at: int) -> void:
	send(self, 1, &"_pong", [sent_at])


@rpc("any_peer", "call_remote", "unreliable")
func _pong(sent_at: int) -> void:
	if not multiplayer.is_server():
		return
	var sender: int = multiplayer.get_remote_sender_id()
	if players.has(sender):
		pings[sender] = maxi(0, Time.get_ticks_msec() - sent_at)
		netlog.ping(sender, pings[sender])


@rpc("authority", "call_remote", "unreliable")
func _sync_pings(ping_list: Dictionary) -> void:
	pings.assign(ping_list)
	netlog.ping(multiplayer.get_unique_id(), int(pings.get(multiplayer.get_unique_id(), 0)))
	pings_changed.emit()
