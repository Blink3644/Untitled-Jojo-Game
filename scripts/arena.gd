class_name Arena
extends Node3D
## The duel arena. The host spawns one Player per peer once that peer has loaded the arena,
## and tells every loaded peer about it. Spawning by RPC (not MultiplayerSpawner) means a peer
## never gets a spawn before its arena exists.

const PLAYER_SCENE: PackedScene = preload("res://scenes/player/player.tscn")
const COMBAT: CombatTuning = preload("res://data/combat/combat_tuning.tres")
const NET: NetTuning = preload("res://data/net_tuning.tres")

## A hit landed (every peer): for the HUD.
signal hit_shown(attacker_id: int, target_id: int, result: FighterSim.HitResult, damage: int)
## Round score or phase changed (every peer).
signal round_changed

## Peers (including the host, 1) that have loaded the arena and receive game state.
var ready_peers: Array[int] = []
## Rounds won, by peer id. Owned by the host, copied to clients.
var scores: Dictionary[int, int] = {}
var round_number: int = 1
## Peer id of the last knockout's winner while the round is over, else 0.
var round_winner: int = 0
## Seconds until the next round starts, while it's over.
var reset_left: float = 0.0
var _round_over: bool = false
var _impact_frame: ImpactFrame
## The slow-time look and the barrage clash effect (every peer draws them from the
## synced fight states; see _update_combat_fx).
var _slow_fx: SlowTimeFx
var _clash_fx: ClashFx
## The clash being drawn: [player A, player B] while one is on, and their last tap counts.
var _clash_pair: Array = []
var _clash_taps: Vector2i = Vector2i.ZERO
## Where the last perfect block / dodge happened (slow time centres its look there).
var _slow_focus: Vector3 = Vector3.INF
## Damage numbers that add up a combo, by target peer id: {label, total, hits, last, target}.
## Game-time seconds since the arena started. Follows Engine.time_scale, so
## combo windows and banner delays stay right in slowed-down recordings.
var clock: float = 0.0
var _combos: Dictionary = {}
## The latest BLOCK / DODGE word over each fighter, by peer id.
var _tags: Dictionary = {}
## Debug view: a labelled dot where each hit landed (Esc > Dummy > HIT SPOTS, or
## --hit-spots). Local to this machine.
var show_hit_spots: bool = false
## Host: who is holding whom in a grab, thrower peer id -> caught peer id.
var _holds: Dictionary = {}

@onready var _players_root: Node3D = $Players
@onready var _spawn_points: Node3D = $SpawnPoints


## CPU opponent (host): its brain outlives it, so the difficulty is kept between spawns.
var _cpu_brain := CpuBrain.new()
## Training dummy (host): the brain's settings outlive the dummy, so a respawn keeps them.
var _dummy_brain := DummyBrain.new()
## Host: the dummy's look picked on the Dummy page ("" = pick one automatically).
var _dummy_character: String = ""
## Clock time of the dummy's last hit taken, and when a knocked-out dummy gets back up (-1: not down).
var _dummy_hurt_at: float = -100.0
var _dummy_revive_at: float = -1.0
## Players the dummy hurt: peer id -> {"dealt": damage it did, "at": clock of its last hit}.
## The damage is given back once its string is over, so dummy practice never costs health.
var _dummy_victims: Dictionary = {}
## Hits from the dummy waiting to see if a late guard or dash press follows:
## peer id -> the player's sim tick at the hit.
var _late_watch: Dictionary = {}
var _readout: TimingReadout
var _menu: PauseMenu


func _ready() -> void:
	if not Lobby.is_online():
		get_tree().change_scene_to_file.call_deferred(Lobby.MENU_SCENE)
		return
	_add_pause_menu()
	if multiplayer.is_server():
		multiplayer.peer_disconnected.connect(_on_peer_disconnected)
		ready_peers.append(1)
		_server_spawn(1)
		if Lobby.bot_cpu >= 0:
			get_player(1).brain = CpuBrain.new(Lobby.bot_cpu)
		elif Lobby.bot_human:
			var human := DummyBrain.new()
			human.set_setting(&"defense", DummyBrain.Defense.MIX)
			human.set_setting(&"when", DummyBrain.When.P50)
			human.set_setting(&"offense", DummyBrain.Offense.RANDOM)
			human.set_setting(&"movement", DummyBrain.Movement.CHASE)
			human.set_setting(&"reaction", DummyBrain.Reaction.HUMAN)
			get_player(1).brain = human
		if Lobby.start_cpu >= 0:
			_cpu_brain.set_difficulty(Lobby.start_cpu)
			Lobby.start_cpu = -1
			spawn_cpu()
		if Lobby.start_dummy:
			Lobby.start_dummy = false
			spawn_dummy()
	else:
		Lobby.send(self, 1, &"_client_ready")


func _add_pause_menu() -> void:
	var menu := PauseMenu.new()
	_menu = menu
	add_child(menu)
	menu.dummy_page.set_values(_dummy_brain.settings)
	menu.dummy_page.set_host(multiplayer.is_server())
	menu.dummy_page.spawn_pressed.connect(spawn_dummy)
	menu.dummy_page.remove_pressed.connect(remove_dummy)
	menu.dummy_page.setting_changed.connect(func(key: StringName, value: int) -> void:
		if key == &"hit_spots":
			show_hit_spots = value == 1
		else:
			_dummy_brain.set_setting(key, value))
	show_hit_spots = NetCodec.parse_user_args(OS.get_cmdline_user_args()).has("hit-spots")
	menu.dummy_page.set_hit_spots(show_hit_spots)
	var mine: String = Lobby.characters.get(multiplayer.get_unique_id(), "")
	if mine.is_empty():
		mine = Player.HOST_MODEL_ID if multiplayer.is_server() else Player.CLIENT_MODEL_ID
	menu.dummy_page.set_characters(CharacterModel.animated_models(), _dummy_model(mine))
	menu.dummy_page.character_picked.connect(set_dummy_character)
	menu.dummy_page.set_cpu_difficulty(_cpu_brain.difficulty)
	menu.dummy_page.cpu_spawn_pressed.connect(spawn_cpu)
	menu.dummy_page.cpu_remove_pressed.connect(remove_cpu)
	menu.dummy_page.cpu_difficulty_changed.connect(set_cpu_difficulty)
	menu.setup(CharacterModel.list_models(), mine, multiplayer.is_server())
	menu.character_picked.connect(_on_character_picked)
	menu.feedback_sent.connect(func(note: String, include_log: bool) -> void:
		CrashReporter.send_feedback(Lobby.local_name, note, include_log))
	CrashReporter.report_sent.connect(menu.show_feedback_result)
	menu.main_menu_pressed.connect(func() -> void:
		Lobby.leave()
		Lobby.last_message = ""
		get_tree().change_scene_to_file(Lobby.MENU_SCENE))
	# Dev: --menu-demo=2:open,3:next,5:close,9:leave drives the menu on a timer (seconds
	# into the match), for screenshots and clips. Steps: open, next, prev, close, feedback, whatsnew, leave.
	var args: Dictionary[String, String] = NetCodec.parse_user_args(OS.get_cmdline_user_args())
	for step: String in args.get("menu-demo", "").split(",", false):
		var at: float = float(step.get_slice(":", 0))
		var what: String = step.get_slice(":", 1)
		get_tree().create_timer(at).timeout.connect(_demo_step.bind(menu, what))


func _demo_step(menu: PauseMenu, what: String) -> void:
	if what == "open":
		menu.open()
	elif what == "close":
		menu.close()
	elif what == "next" or what == "prev":
		menu._step(1 if what == "next" else -1)
	elif what == "feedback":
		menu.open()
		menu.open_feedback()
	elif what == "whatsnew":
		menu.open()
		menu.open_whats_new()
	elif what == "leave":
		menu.main_menu_pressed.emit()
	elif what == "dummy":
		menu.open()
		menu.open_dummy()
	elif what == "spawn_cpu":
		spawn_cpu()
	elif what.begins_with("cpu_difficulty="):
		set_cpu_difficulty(what.trim_prefix("cpu_difficulty=").to_int())
		menu.dummy_page.set_cpu_difficulty(_cpu_brain.difficulty)
	elif what == "spawn_dummy":
		spawn_dummy()
	elif what.begins_with("dummy_character="):
		set_dummy_character(what.trim_prefix("dummy_character="))
		menu.dummy_page.set_characters(CharacterModel.animated_models(), _dummy_character)
	elif what.begins_with("dummy_"):
		# dummy_<key>=<index>, e.g. dummy_defense=2
		var kv: PackedStringArray = what.trim_prefix("dummy_").split("=")
		if kv.size() == 2:
			_dummy_brain.set_setting(StringName(kv[0]), kv[1].to_int())
			menu.dummy_page.set_values(_dummy_brain.settings)


## The local player picked another character in the pause menu. The host applies it and
## tells everyone; a client asks the host. The pick is also remembered for the main menu.
func _on_character_picked(id: String) -> void:
	Lobby.local_character = id
	if Lobby.bot_mode:
		_apply_pick(id)
		return
	var settings := MenuSettings.load_from()
	settings.character = id
	settings.save_to()
	_apply_pick(id)


func _apply_pick(id: String) -> void:
	if multiplayer.is_server():
		_server_set_character(1, id)
	else:
		Lobby.send(self, 1, &"_request_character", [id])


@rpc("any_peer", "call_remote", "reliable")
func _request_character(id: String) -> void:
	if not multiplayer.is_server():
		return
	var sender: int = multiplayer.get_remote_sender_id()
	if ready_peers.has(sender):
		_server_set_character(sender, id)


func _server_set_character(peer: int, id: String) -> void:
	var clean: String = NetCodec.sanitize_model_id(id)
	if clean != id or not Lobby.players.has(peer):
		return
	Lobby.characters[peer] = clean
	_set_character_local(peer, clean)
	for p: int in ready_peers:
		if p != 1:
			Lobby.send(self, p, &"_character_changed", [peer, clean])
	print("[arena] %s is now %s" % [Lobby.players.get(peer, "?"), clean])


@rpc("authority", "call_remote", "reliable")
func _character_changed(peer: int, id: String) -> void:
	var clean: String = NetCodec.sanitize_model_id(id)
	if peer != Player.DUMMY_ID and peer != Player.CPU_ID:
		Lobby.characters[peer] = clean
	_set_character_local(peer, clean)


func _set_character_local(peer: int, id: String) -> void:
	var player: Player = get_player(peer)
	if player != null:
		player.set_model(id)


@rpc("any_peer", "call_remote", "reliable")
func _client_ready() -> void:
	if not multiplayer.is_server():
		return
	var sender: int = multiplayer.get_remote_sender_id()
	if not Lobby.players.has(sender) or ready_peers.has(sender):
		return
	for child: Node in _players_root.get_children():
		var existing := child as Player
		Lobby.send(self, sender, &"_spawn_player", [existing.peer_id, existing.display_name, existing.spawn_position, existing.model_id, existing.spawn_face])
	ready_peers.append(sender)
	_server_spawn(sender)
	_broadcast_round()


func _server_spawn(id: int) -> void:
	var points: Array[Node] = _spawn_points.get_children()
	var point := points[ready_peers.find(id) % points.size()] as Node3D
	var player_name: String = Lobby.players.get(id, NetCodec.DEFAULT_NAME)
	var model: String = Lobby.characters.get(id, "")
	var face: float = _face_centre(point.global_position)
	_spawn_local(id, player_name, point.global_position, model, face)
	for peer: int in ready_peers:
		if peer != 1:
			Lobby.send(self, peer, &"_spawn_player", [id, player_name, point.global_position, model, face])
	print("[arena] spawned %s (peer %d)" % [player_name, id])


@rpc("authority", "call_remote", "reliable")
func _spawn_player(id: int, player_name: String, pos: Vector3, model: String, face: float) -> void:
	_spawn_local(id, player_name, pos, NetCodec.sanitize_model_id(model), face if is_finite(face) else 0.0)


## Spawns face the arena's centre.
static func _face_centre(pos: Vector3) -> float:
	var to_centre := Vector3(-pos.x, 0.0, -pos.z)
	return atan2(-to_centre.x, -to_centre.z) if to_centre.length_squared() > 0.01 else 0.0


func _spawn_local(id: int, player_name: String, pos: Vector3, model: String, face: float) -> void:
	if _players_root.has_node(str(id)):
		return
	var player := PLAYER_SCENE.instantiate() as Player
	player.name = str(id)
	player.peer_id = id
	player.display_name = player_name
	player.model_id = model
	player.spawn_position = pos
	player.position = pos
	player.spawn_face = face
	_players_root.add_child(player)


func get_player(id: int) -> Player:
	return _players_root.get_node_or_null(str(id)) as Player


func get_players() -> Array[Player]:
	var out: Array[Player] = []
	for child: Node in _players_root.get_children():
		if child is Player and not child.is_queued_for_deletion():
			out.append(child)
	return out


@rpc("authority", "call_remote", "reliable")
func _despawn_player(id: int) -> void:
	_despawn_local(id)


func _despawn_local(id: int) -> void:
	var node: Node = _players_root.get_node_or_null(str(id))
	if node != null:
		# Free the name now, so a respawn with this id arriving in the same frame isn't skipped.
		node.name = "gone_%d" % node.get_instance_id()
		node.queue_free()


func _on_peer_disconnected(id: int) -> void:
	ready_peers.erase(id)
	scores.erase(id)
	_despawn_local(id)
	for peer: int in ready_peers:
		if peer != 1:
			Lobby.send(self, peer, &"_despawn_player", [id])


# --- Fight (host) ---------------------------------------------------------------

## Host: how far in the past `player` sees the others, in seconds (0 for the host's own).
## Its view was half a round trip old and its input took the other half to get here; on
## top of that it draws others interpolation_delay in the past. Hits cap the round trip
## at lag_comp_max (`cap` false: no cap, for keeping bodies apart).
func view_rewind(player: Player, cap: bool = true) -> float:
	if player.peer_id == 1 or player.is_bot():
		return 0.0
	var trip: float = Lobby.pings.get(player.peer_id, 0) / 1000.0
	return (minf(trip, COMBAT.lag_comp_max) if cap else trip) + NET.interpolation_delay


## Host: `attacker` is on a frame where `m` can hit. Checks every other player with lag
## compensation (each target is rewound to where the attacker saw it), applies the hit
## and tells every peer.
func resolve_hit(attacker: Player, m: MoveData) -> void:
	if not multiplayer.is_server():
		return
	if attacker.fight.action == FighterState.Action.GRAB or attacker.fight.action == FighterState.Action.DONUT:
		_try_grab(attacker)
		return
	if attacker.fight.action == FighterState.Action.THROWING or attacker.fight.action == FighterState.Action.DONUT_HOLD:
		_resolve_throw(attacker, m)
		return
	var rewind: float = view_rewind(attacker)
	for target: Player in get_players():
		if target == attacker:
			continue
		var seen_at: Vector3 = target.position_at(rewind)
		var reached: bool = FighterSim.in_reach(attacker.global_position, attacker.facing_yaw(), m, seen_at, COMBAT)
		Lobby.netlog.lag_comp(attacker.peer_id, target.peer_id, attacker.fight.action, rewind, seen_at, target.global_position, reached)
		if not reached:
			if Lobby.net_debug:
				var to: Vector3 = seen_at - attacker.global_position
				print("[fight-debug] %s missed %s: %.2f m away, facing off by %.0f deg" % [attacker.display_name, target.display_name,
					Vector2(to.x, to.z).length(), rad_to_deg(absf(angle_difference(attacker.facing_yaw(), atan2(-to.x, -to.z))))])
			continue
		# A barrage that reaches another barrage locks the two into a clash instead.
		if attacker.fight.is_barrage() and _try_clash(attacker, target):
			return
		# The whole ruling uses where the attacker saw the target.
		var front: bool = FighterSim.is_in_front(seen_at, target.facing_yaw(), attacker.global_position, COMBAT.guard_angle_deg)
		var hp_before: int = target.fight.hp
		var before: FighterState = target.fight.copy()
		var outcome: Dictionary = FighterSim.apply_hit(target.fight, m, front, COMBAT)
		var result: FighterSim.HitResult = outcome["result"]
		if result == FighterSim.HitResult.IGNORED:
			continue
		result = _dummy_rules(attacker, target, result, m.hitstun)
		var dodged: bool = result == FighterSim.HitResult.DODGED or result == FighterSim.HitResult.PERFECT_DODGE
		if result == FighterSim.HitResult.PERFECT_BLOCK:
			FighterSim.apply_parried(attacker.fight, COMBAT)
		elif result == FighterSim.HitResult.PERFECT_DODGE:
			FighterSim.apply_dodged(attacker.fight, COMBAT)
		elif not dodged:
			target.apply_knockback(attacker.global_position, m, bool(outcome["blocked"]))
		if result == FighterSim.HitResult.PERFECT_BLOCK or result == FighterSim.HitResult.PERFECT_DODGE:
			_start_slow_time()
		var from_front: bool = FighterSim.is_in_front(seen_at, target.facing_yaw(), attacker.global_position, 90.0)
		# The swing's id (serial and frame), so the attacker can match it to the impact it predicted.
		var swing: int = Player.swing_key(attacker.fight)
		# Show the health actually lost: a finishing blow doesn't count its overkill.
		var lost: int = clampi(hp_before - target.fight.hp, 0, int(outcome["damage"]))
		_dummy_after_damage(attacker, target, lost)
		_dummy_readout(attacker, target, result, before, front)
		var zone: StringName = m.zone_for_hit(m.hit_index(attacker.fight.frame))
		var args: Array = [attacker.peer_id, target.peer_id, int(result), lost, target.fight.hp, from_front, m.hitstop, swing, MoveData.ZONES.find(zone)]
		print("[fight] t=%.2f %s hit %s with %s: %s, %d damage, %d hp left, landed on the %s (rewind %d ms)" % [Engine.get_physics_frames() / float(FighterSim.TICK_RATE),
			attacker.display_name, target.display_name, m.resource_path.get_file().get_basename(), FighterSim.HitResult.keys()[result], outcome["damage"], target.fight.hp,
			zone, roundi(rewind * 1000.0)])
		Lobby.netlog.hit(args + [m.resource_path.get_file().get_basename()], false)
		_show_hit(args)
		for peer: int in ready_peers:
			if peer != 1:
				Lobby.send(self, peer, &"_hit_event", [args])
		if result == FighterSim.HitResult.KO and not target.is_dummy():
			_on_knockout(attacker.peer_id)


# --- Grabs (host) -------------------------------------------------------------------

## Host: `attacker`'s grab (or Donut) is on a catch frame. Catches the first fighter in
## reach that can be grabbed (lag compensated, like hits). A grab meeting a grab is a
## throw break. A Donut catch impales instead of holding for a throw.
func _try_grab(attacker: Player) -> void:
	var donut: bool = attacker.fight.action == FighterState.Action.DONUT
	var reach: MoveData = COMBAT.donut if donut else COMBAT.grab
	var rewind: float = view_rewind(attacker)
	for target: Player in get_players():
		if target == attacker:
			continue
		var seen_at: Vector3 = target.position_at(rewind)
		var reached: bool = FighterSim.in_reach(attacker.global_position, attacker.facing_yaw(), reach, seen_at, COMBAT) \
				and absf(seen_at.y - attacker.global_position.y) <= COMBAT.grab_max_height
		Lobby.netlog.lag_comp(attacker.peer_id, target.peer_id, attacker.fight.action, rewind, seen_at, target.global_position, reached)
		if not reached:
			continue
		if FighterSim.is_reaching(target.fight, COMBAT):
			FighterSim.break_throw(attacker.fight, COMBAT)
			FighterSim.break_throw(target.fight, COMBAT)
			_push_apart(attacker, target)
			_grab_event(attacker, target, FighterSim.HitResult.THROW_BREAK)
			return
		if not FighterSim.can_be_grabbed(target.fight, COMBAT):
			continue
		if donut:
			FighterSim.start_impale(attacker.fight, target.fight, COMBAT)
		else:
			var late: int = 0
			if target.peer_id != 1 and not target.is_bot():
				late = FighterSim.slow_time_delay([Lobby.pings.get(target.peer_id, 0)], COMBAT)
			FighterSim.start_throw(attacker.fight, target.fight, COMBAT, late)
		_holds[attacker.peer_id] = target.peer_id
		target.face_toward(attacker.global_position)
		attacker.face_toward(target.global_position)
		target.pull_toward(attacker.global_position, COMBAT.donut_hold_distance if donut else COMBAT.throw_hold_distance)
		_grab_event(attacker, target, FighterSim.HitResult.GRAB_CAUGHT)
		return


## Host: the thrower's knee or throw (or Donut's impale and rip) lands on whoever it holds.
func _resolve_throw(thrower: Player, m: MoveData) -> void:
	var target: Player = get_player(int(_holds.get(thrower.peer_id, 0)))
	var held: FighterState.Action = FighterState.Action.IMPALED if thrower.fight.action == FighterState.Action.DONUT_HOLD else FighterState.Action.GRABBED
	if target == null or target.fight.action != held:
		_holds.erase(thrower.peer_id)
		return
	var final: bool = m == COMBAT.throw_finish or m == COMBAT.donut_rip
	if m == COMBAT.donut_impale or m == COMBAT.donut_rip:
		# Impale: the hole stays in their body for the rest of the round. Rip: blood
		# out of the front as the fist comes back. Every peer.
		var rip: bool = m == COMBAT.donut_rip
		_donut_hole(target.peer_id, rip)
		for peer: int in ready_peers:
			if peer != 1:
				Lobby.send(self, peer, &"_donut_hole", [target.peer_id, rip])
	var hp_before: int = target.fight.hp
	var before: FighterState = target.fight.copy()
	var outcome: Dictionary = FighterSim.apply_throw_hit(target.fight, m, final, COMBAT.knockdown_frames)
	var result: FighterSim.HitResult = outcome["result"]
	if result == FighterSim.HitResult.IGNORED:
		return
	result = _dummy_rules(thrower, target, result, m.hitstun)
	if final or target.fight.action != held:
		_holds.erase(thrower.peer_id)
	if final:
		target.apply_knockback(thrower.global_position, m, false)
	var lost: int = clampi(hp_before - target.fight.hp, 0, int(outcome["damage"]))
	_dummy_after_damage(thrower, target, lost)
	_dummy_readout(thrower, target, result, before, true)
	var zone: StringName = m.zone_for_hit(0)
	var args: Array = [thrower.peer_id, target.peer_id, int(result), lost, target.fight.hp, true, m.hitstop, Player.swing_key(thrower.fight), MoveData.ZONES.find(zone)]
	print("[fight] t=%.2f %s %s %s: %s, %d damage, %d hp left, landed on the %s" % [Engine.get_physics_frames() / float(FighterSim.TICK_RATE),
		thrower.display_name, _hold_verb(m), target.display_name, FighterSim.HitResult.keys()[result], lost, target.fight.hp, zone])
	var label: String = "throw" if m == COMBAT.throw_finish else ("knee" if m == COMBAT.throw_knee else m.resource_path.get_file().get_basename())
	Lobby.netlog.hit(args + [label], false)
	_show_hit(args)
	for peer: int in ready_peers:
		if peer != 1:
			Lobby.send(self, peer, &"_hit_event", [args])
	if result == FighterSim.HitResult.KO and not target.is_dummy():
		_on_knockout(thrower.peer_id)


func _hold_verb(m: MoveData) -> String:
	if m == COMBAT.donut_impale:
		return "donut-impaled"
	if m == COMBAT.donut_rip:
		return "ripped Donut out of"
	return "threw" if m == COMBAT.throw_finish else "kneed"


## Every peer: Donut punched a hole through this player (it stays until the next round),
## or, with `rip`, the fist was torn back out of it.
@rpc("authority", "call_remote", "reliable")
func _donut_hole(peer_id: int, rip: bool = false) -> void:
	var p: Player = get_player(peer_id)
	if p == null:
		return
	if rip:
		p.show_donut_rip()
	else:
		p.show_donut_hole()


## A Donut hit (impale or rip): its blood comes from _donut_hole, so the usual punch
## sparks and Hamon ring are left out.
static func _is_donut_hit(attacker: Player, target: Player) -> bool:
	const A := FighterState.Action
	if target != null and (target.fight.action == A.IMPALED or target.display_fight.action == A.IMPALED):
		return true
	return attacker != null and (attacker.fight.action == A.DONUT_HOLD or attacker.display_fight.action == A.DONUT_HOLD)


## Host: a caught fighter broke free (its own step already put it in blockstun).
func break_throw(victim: Player) -> void:
	for thrower_id: int in _holds.keys():
		if int(_holds[thrower_id]) != victim.peer_id:
			continue
		_holds.erase(thrower_id)
		var thrower: Player = get_player(thrower_id)
		if thrower == null:
			return
		FighterSim.break_throw(thrower.fight, COMBAT)
		_push_apart(thrower, victim)
		_grab_event(thrower, victim, FighterSim.HitResult.THROW_BREAK)
		return


## Host, every tick of a thrower: if it was knocked out of the throw (or its catch left),
## the caught fighter is let go at once instead of waiting out the hold.
func check_hold(thrower: Player) -> void:
	if not _holds.has(thrower.peer_id):
		return
	var target: Player = get_player(int(_holds[thrower.peer_id]))
	if thrower.fight.action == FighterState.Action.THROWING and target != null \
			and target.fight.action == FighterState.Action.GRABBED:
		return
	if thrower.fight.action == FighterState.Action.DONUT_HOLD and target != null \
			and target.fight.action == FighterState.Action.IMPALED:
		return
	_holds.erase(thrower.peer_id)
	if target != null and (target.fight.action == FighterState.Action.GRABBED or target.fight.action == FighterState.Action.IMPALED):
		FighterSim.break_throw(target.fight, COMBAT)


func _push_apart(a: Player, b: Player) -> void:
	var push := MoveData.new()
	push.knockback = COMBAT.throw_break_push
	a.apply_knockback(b.global_position, push, false)
	b.apply_knockback(a.global_position, push, false)


## Host: tells every peer a grab caught or broke (no damage).
func _grab_event(attacker: Player, target: Player, result: FighterSim.HitResult) -> void:
	print("[fight] t=%.2f %s grabbed %s: %s" % [Engine.get_physics_frames() / float(FighterSim.TICK_RATE),
		attacker.display_name, target.display_name, FighterSim.HitResult.keys()[result]])
	var hitstop: float = COMBAT.grab.hitstop if COMBAT.grab != null else 0.0
	var args: Array = [attacker.peer_id, target.peer_id, int(result), 0, target.fight.hp, true, hitstop, Player.swing_key(attacker.fight), 0]
	Lobby.netlog.hit(args, false)
	_show_hit(args)
	for peer: int in ready_peers:
		if peer != 1:
			Lobby.send(self, peer, &"_hit_event", [args])


@rpc("authority", "call_remote", "reliable")
func _hit_event(args: Array) -> void:
	if args.size() != HIT_ARGS:
		return
	Lobby.netlog.hit(args, true)
	_show_hit(args)


## Fields in a hit message: attacker, target, result, damage, hp, from_front, hitstop,
## swing key, and where it landed (an index into MoveData.ZONES), which picks the flinch.
const HIT_ARGS: int = 9


## The zone a hit message says the blow landed on (the head if it's out of range).
static func zone_of(args: Array) -> StringName:
	return MoveData.zone_from_index(args[8] if args.size() > 8 else 0)


## Every peer: effects for a hit the host confirmed.
func _show_hit(args: Array) -> void:
	var attacker: Player = get_player(int(args[0]))
	var target: Player = get_player(int(args[1]))
	var result: FighterSim.HitResult = int(args[2]) as FighterSim.HitResult
	var damage: int = int(args[3])
	# Hitstop is capped at 0.3 s, except Donut's impale (its long freeze is the impact).
	var impale_hit: bool = target != null and (target.display_fight.action == FighterState.Action.IMPALED or target.fight.action == FighterState.Action.IMPALED)
	var hitstop: float = clampf(float(args[6]), 0.0, maxf(0.3, COMBAT.donut_impale.hitstop) if impale_hit and COMBAT.donut_impale != null else 0.3)
	if target == null:
		return
	# Clients learn health from state updates too; this shows it without waiting.
	target.fight.hp = int(args[4])
	var predicted: bool = attacker != null and attacker.consume_predicted_hit(int(args[7]))
	# The knockout blow holds longer, so the finish lands with weight.
	var ko: bool = target.fight.hp <= 0 and (result == FighterSim.HitResult.HIT or result == FighterSim.HitResult.KO or result == FighterSim.HitResult.GUARD_BROKEN)
	if ko:
		hitstop = maxf(hitstop, HitFx.tuning().ko_hold)
	if result == FighterSim.HitResult.GRAB_CAUGHT:
		if attacker != null:
			attacker.show_landed(hitstop)
		target.hold_for_hitstop(hitstop, false)
		hit_shown.emit(int(args[0]), int(args[1]), result, 0)
		return
	if result == FighterSim.HitResult.THROW_BREAK:
		var bdir: Vector3 = target.global_position - attacker.global_position if attacker != null else Vector3.ZERO
		HitFx.impact(self, contact_point(attacker, target), HitFx.Kind.BLOCK, bdir)
		_show_tag(target, "BREAK", Color(0.75, 0.9, 1.0))
		if attacker != null:
			_show_tag(attacker, "BREAK", Color(0.75, 0.9, 1.0))
		hit_shown.emit(int(args[0]), int(args[1]), result, 0)
		return
	if result == FighterSim.HitResult.DODGED or result == FighterSim.HitResult.PERFECT_DODGE:
		var perfect_dodge: bool = result == FighterSim.HitResult.PERFECT_DODGE
		_show_tag(target, "PERFECT DODGE" if perfect_dodge else "DODGE", Color(1.0, 0.92, 0.45) if perfect_dodge else Color(0.8, 0.8, 0.8))
		if perfect_dodge:
			var ddir: Vector3 = target.global_position - attacker.global_position if attacker != null else Vector3.ZERO
			_slow_focus = target.global_position + Vector3.UP * 1.1
			DeflectFx.evade(self, _slow_focus, ddir)
		hit_shown.emit(int(args[0]), int(args[1]), result, 0)
		return
	if result == FighterSim.HitResult.PERFECT_BLOCK:
		# The guard spark plays even where the attacker predicted a plain hit: it's the
		# moment that matters most to see.
		var pdir: Vector3 = target.global_position - attacker.global_position if attacker != null else Vector3.ZERO
		var at: Vector3 = contact_point(attacker, target)
		_slow_focus = at
		DeflectFx.play(self, at, pdir, 1.0, CharacterModel.parry_style_of(target.model_id))
		if not predicted and attacker != null:
			attacker.show_landed(hitstop)
		target.show_hit(result, bool(args[5]), hitstop)
		_show_tag(target, "PERFECT BLOCK", Color(1.0, 0.92, 0.45))
		hit_shown.emit(int(args[0]), int(args[1]), result, 0)
		return
	var kind: HitFx.Kind = HitFx.Kind.BLOCK if result == FighterSim.HitResult.BLOCKED else \
		(HitFx.Kind.HEAVY if hitstop >= HitFx.tuning().heavy_hitstop or result != FighterSim.HitResult.HIT else HitFx.Kind.LIGHT)
	# A local attacker already showed its own impact the moment it swung (Player._predict_impact).
	if not predicted:
		var dir: Vector3 = target.global_position - attacker.global_position if attacker != null else Vector3.ZERO
		var donut: bool = _is_donut_hit(attacker, target)
		if not donut:
			HitFx.impact(self, contact_point(attacker, target), kind, dir)
		if attacker != null:
			if result != FighterSim.HitResult.BLOCKED and not donut:
				attacker.show_hamon_impact(contact_point(attacker, target))
			attacker.show_landed(hitstop)
	if ko and attacker != null:
		attacker.hold_for_hitstop(hitstop, false)
	var zone: StringName = zone_of(args)
	target.show_hit(result, bool(args[5]), hitstop, ko, zone)
	if show_hit_spots:
		_mark_hit_spot(attacker, target, zone, result)
	_show_damage(target, damage, result)
	hit_shown.emit(int(args[0]), int(args[1]), result, damage)


## The two duelists' colours for shared effects (host: crimson, client: violet), from
## the art direction's character palettes.
const FIGHTER_COLORS: Array[Color] = [Color(1.0, 0.32, 0.22), Color(0.68, 0.36, 1.0)]


## Host: slow time for every fighter at once (a perfect block or perfect dash).
func _start_slow_time() -> void:
	var delay: int = FighterSim.slow_time_delay(Lobby.pings.values(), COMBAT)
	Lobby.netlog.event("slow time in %d ticks" % delay)
	for p: Player in get_players():
		FighterSim.start_slow(p.fight, COMBAT, delay)



## Host: locks two barrages that meet into a clash, and rules on clashes that are done.
## Runs before the players step (parents process first), so it acts on last tick's states.
func _update_clashes() -> void:
	var players: Array[Player] = get_players()
	for i: int in players.size():
		for j: int in range(i + 1, players.size()):
			var a: Player = players[i]
			var b: Player = players[j]
			if _try_clash(a, b):
				pass
			elif a.fight.action == FighterState.Action.CLASH and b.fight.action == FighterState.Action.CLASH \
					and (FighterSim.clash_done(a.fight, COMBAT) or FighterSim.clash_done(b.fight, COMBAT)):
				# Ruled as soon as either side's clash is over: a client whose inputs stall
				# can't hold it open (its unsent taps don't count).
				_rule_clash(a, b)
	# A fighter left alone in a clash (the other left the game) lets go.
	for p: Player in players:
		if p.fight.action == FighterState.Action.CLASH:
			var partner: bool = false
			for o: Player in players:
				partner = partner or (o != p and o.fight.action == FighterState.Action.CLASH)
			if not partner:
				FighterSim.rule_clash(p.fight, FighterState.new(), COMBAT)


## Host: starts a clash if these two players' barrages meet. Returns whether it did.
func _try_clash(a: Player, b: Player) -> bool:
	if not FighterSim.can_clash(a.fight, a.global_position, a.facing_yaw(), b.fight, b.global_position, b.facing_yaw(), COMBAT):
		return false
	FighterSim.start_clash(a.fight)
	FighterSim.start_clash(b.fight)
	Lobby.netlog.event("clash %d %d" % [a.peer_id, b.peer_id])
	print("[fight] t=%.2f barrage clash: %s vs %s" % [Engine.get_physics_frames() / float(FighterSim.TICK_RATE), a.display_name, b.display_name])
	return true


func _rule_clash(a: Player, b: Player) -> void:
	var taps: Vector2i = Vector2i(a.fight.clash_taps, b.fight.clash_taps)
	var winner: int = FighterSim.rule_clash(a.fight, b.fight, COMBAT)
	print("[fight] clash ruling: %s %d taps, %s %d taps" % [a.display_name, taps.x, b.display_name, taps.y])
	if winner == 0:
		for pair: Array in [[a, b], [b, a]]:
			var pushed: Player = pair[0]
			var from: Player = pair[1]
			FighterSim.apply_clash_tie(pushed.fight, COMBAT)
			var away := Vector3(pushed.global_position.x - from.global_position.x, 0.0, pushed.global_position.z - from.global_position.z)
			var push: Vector3 = away.normalized() * COMBAT.clash_tie_knockback if away.length_squared() > 0.0001 else Vector3.ZERO
			pushed.velocity.x = push.x
			pushed.velocity.z = push.z
			_broadcast_hit([from.peer_id, pushed.peer_id, int(FighterSim.HitResult.BLOCKED), 0, pushed.fight.hp, true, COMBAT.clash_tie_hitstop, -1, 0])
		return
	var won: Player = a if winner > 0 else b
	var lost: Player = b if winner > 0 else a
	var lost_hp: int = lost.fight.hp
	var outcome: Dictionary = FighterSim.apply_clash_loss(lost.fight, COMBAT)
	lost.apply_knockback(won.global_position, COMBAT.clash_finisher, false)
	var result: FighterSim.HitResult = _dummy_rules(won, lost, outcome["result"], COMBAT.clash_finisher.hitstun)
	_dummy_after_damage(won, lost, maxi(0, lost_hp - lost.fight.hp))
	var args: Array = [won.peer_id, lost.peer_id, int(result), int(outcome["damage"]), lost.fight.hp, true, COMBAT.clash_finisher.hitstop, -1, \
			MoveData.ZONES.find(COMBAT.clash_finisher.zone_for_hit(0))]
	print("[fight] %s won the clash: %d damage, %d hp left" % [won.display_name, outcome["damage"], lost.fight.hp])
	_broadcast_hit(args)
	if result == FighterSim.HitResult.KO and not lost.is_dummy():
		_on_knockout(won.peer_id)


## Host: shows a hit here and sends it to every client.
func _broadcast_hit(args: Array) -> void:
	Lobby.netlog.hit(args, false)
	_show_hit(args)
	for peer: int in ready_peers:
		if peer != 1:
			Lobby.send(self, peer, &"_hit_event", [args])


## The impact frame for `seconds` (big Hamon hits): a flat two-tone field with speed
## lines from `at`, and every fighter as a solid silhouette.
func impact_frame(seconds: float, at: Vector3 = Vector3.INF) -> void:
	if _impact_frame == null:
		_impact_frame = ImpactFrame.new()
		add_child(_impact_frame)
	var bodies: Array[Node3D] = []
	for p: Player in get_players():
		bodies.append(p.body())
	_impact_frame.flash(seconds, bodies, at)


## Where a blow from `attacker` lands on `target`: its chest, on the attacker's side.
static func contact_point(attacker: Player, target: Player) -> Vector3:
	var chest: Vector3 = target.global_position + Vector3.UP * 1.3
	if attacker == null:
		return chest
	var to := Vector3(attacker.global_position.x - chest.x, 0.0, attacker.global_position.z - chest.z)
	return chest + (to.normalized() * 0.35 if to.length_squared() > 0.0001 else Vector3.ZERO)


## One number per fighter that adds up a string of hits (it pops on each), instead of a
## stack of numbers. Blocks and guard breaks get a short word above it.
func _show_damage(target: Player, damage: int, result: FighterSim.HitResult) -> void:
	match result:
		FighterSim.HitResult.BLOCKED:
			_show_tag(target, "BLOCK", Color(0.6, 0.8, 1.0))
		FighterSim.HitResult.GUARD_BROKEN:
			_show_tag(target, "GUARD BREAK", Color(1.0, 0.83, 0.3))
	if damage <= 0:
		return
	var t: HitFxTuning = HitFx.tuning()
	var now: float = clock
	var combo: Dictionary = _combos.get(target.peer_id, {})
	var label_ref: Variant = combo.get("label")
	var label: Label3D = null
	if is_instance_valid(label_ref) and now - float(combo.get("last", -INF)) <= t.combo_window:
		label = label_ref as Label3D
	else:
		if is_instance_valid(label_ref):
			(label_ref as Node).queue_free()
		label = _make_label(60, Color.WHITE)
		label.offset = Vector2(0, t.number_lift_px)
		add_child(label)
		combo = {"label": label, "total": 0, "hits": 0}
	combo["total"] = int(combo["total"]) + damage
	combo["hits"] = int(combo["hits"]) + 1
	combo["last"] = now
	combo["target"] = target
	_combos[target.peer_id] = combo
	label.text = str(combo["total"])
	label.modulate = Color(1.0, 0.95, 0.75) if int(combo["hits"]) > 1 else Color.WHITE
	label.scale = Vector3.ONE * t.number_pop
	var pop := label.create_tween()
	pop.tween_property(label, "scale", Vector3.ONE, 0.12).set_ease(Tween.EASE_OUT).set_trans(Tween.TRANS_BACK)


## A short word (BLOCK, DODGE...) just above a fighter's number. One at a time each.
func _show_tag(target: Player, text: String, color: Color) -> void:
	var old: Variant = _tags.get(target.peer_id)
	if is_instance_valid(old):
		(old as Node).queue_free()
	var label: Label3D = _make_label(40, color)
	label.text = text
	label.position = target.global_position + Vector3.UP * HitFx.tuning().number_height
	label.offset = Vector2(0, HitFx.tuning().number_lift_px * 2.0)
	add_child(label)
	_tags[target.peer_id] = label
	var tween := label.create_tween()
	tween.tween_property(label, "modulate:a", 0.0, 0.4).set_delay(0.45)
	tween.tween_callback(label.queue_free)


## Debug view: a dot on `target` at the height of the zone the hit landed on, on the
## side facing the attacker, with the zone's name. Blocked hits show it too, greyed.
func _mark_hit_spot(attacker: Player, target: Player, zone: StringName, result: FighterSim.HitResult) -> void:
	var t: HitFxTuning = HitFx.tuning()
	var at: Vector3 = target.global_position + Vector3.UP * float(t.zone_heights.get(zone, 1.3))
	if attacker != null:
		var to := Vector3(attacker.global_position.x - at.x, 0.0, attacker.global_position.z - at.z)
		if to.length_squared() > 0.0001:
			at += to.normalized() * 0.3
	var blocked: bool = result == FighterSim.HitResult.BLOCKED or result == FighterSim.HitResult.PERFECT_BLOCK
	var color: Color = Color(0.6, 0.6, 0.6) if blocked else HIT_SPOT_COLORS.get(zone, Color.WHITE)
	var dot := MeshInstance3D.new()
	var ball := SphereMesh.new()
	ball.radius = 0.05
	ball.height = 0.1
	var mat := StandardMaterial3D.new()
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mat.no_depth_test = true
	mat.albedo_color = color
	mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	ball.material = mat
	dot.mesh = ball
	dot.position = at
	add_child(dot)
	var label: Label3D = _make_label(26, color)
	label.text = String(zone).to_upper()
	label.position = at
	label.offset = Vector2(0, 28)
	add_child(label)
	var tween := create_tween().set_parallel()
	tween.tween_property(mat, "albedo_color:a", 0.0, 0.3).set_delay(maxf(t.hit_spot_time - 0.3, 0.0))
	tween.tween_property(label, "modulate:a", 0.0, 0.3).set_delay(maxf(t.hit_spot_time - 0.3, 0.0))
	tween.chain().tween_callback(func() -> void:
		dot.queue_free()
		label.queue_free())


const HIT_SPOT_COLORS: Dictionary = {&"head": Color(1.0, 0.35, 0.3), &"chest": Color(1.0, 0.85, 0.3), &"gut": Color(0.4, 0.85, 1.0)}


func _make_label(size: int, color: Color) -> Label3D:
	var label := Label3D.new()
	label.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	label.no_depth_test = true
	label.fixed_size = true
	label.pixel_size = 0.0008
	label.font_size = size
	label.outline_size = 14
	label.modulate = color
	return label


## Keeps each combo number over its fighter, then fades it once the combo ends.
func _update_combos() -> void:
	var t: HitFxTuning = HitFx.tuning()
	var now: float = clock
	for id: int in _combos.keys():
		var combo: Dictionary = _combos[id]
		# Check validity before casting: casting a freed object is an error.
		var label_ref: Variant = combo.get("label")
		var target_ref: Variant = combo.get("target")
		var age: float = now - float(combo.get("last", now))
		if not is_instance_valid(label_ref) or not is_instance_valid(target_ref) or age > t.number_hold + t.number_fade:
			if is_instance_valid(label_ref):
				(label_ref as Node).queue_free()
			_combos.erase(id)
			continue
		var label: Label3D = label_ref as Label3D
		var target: Player = target_ref as Player
		label.position = target.global_position + Vector3.UP * t.number_height
		label.modulate.a = 1.0 - clampf((age - t.number_hold) / maxf(t.number_fade, 0.01), 0.0, 1.0)
	for id: int in _tags.keys():
		if not is_instance_valid(_tags[id]):
			_tags.erase(id)


## A new round starts every damage number from zero.
func _clear_combos() -> void:
	for combo: Dictionary in _combos.values():
		if is_instance_valid(combo.get("label")):
			(combo["label"] as Node).queue_free()
	_combos.clear()


func _on_knockout(winner: int) -> void:
	if _round_over:
		return
	_round_over = true
	round_winner = winner
	Lobby.netlog.event("ko winner %d" % winner)
	scores[winner] = scores.get(winner, 0) + 1
	reset_left = COMBAT.round_reset_delay
	_broadcast_round()


func _process(delta: float) -> void:
	clock += delta
	_update_combos()
	_update_combat_fx()


## Every peer: draws slow time and the barrage clash from the synced fight states.
func _update_combat_fx() -> void:
	if _slow_fx == null:
		_slow_fx = SlowTimeFx.new()
		add_child(_slow_fx)
		_clash_fx = ClashFx.new()
		add_child(_clash_fx)
	var players: Array[Player] = get_players()
	var slow: bool = false
	var bodies: Array[Node3D] = []
	for p: Player in players:
		slow = slow or p.fight.slow > 0
		bodies.append(p.body())
	_slow_fx.set_active(slow, bodies, _slow_focus)
	# The clash: two fighters locked in CLASH.
	var pair: Array = []
	for p: Player in players:
		if p.fight.action == FighterState.Action.CLASH:
			pair.append(p)
	if pair.size() >= 2:
		var a: Player = pair[0]
		var b: Player = pair[1]
		var a_pt: Vector3 = a.global_position + Vector3.UP * 1.3
		var b_pt: Vector3 = b.global_position + Vector3.UP * 1.3
		if not _clash_fx.active:
			_clash_pair = [a, b]
			_clash_taps = Vector2i(a.fight.clash_taps, b.fight.clash_taps)
			_clash_fx.color_a = FIGHTER_COLORS[0] if a.peer_id == 1 else FIGHTER_COLORS[1]
			_clash_fx.color_b = FIGHTER_COLORS[1] if a.peer_id == 1 else FIGHTER_COLORS[0]
			_clash_fx.start(a_pt, b_pt)
		_clash_fx.set_points(a_pt, b_pt)
		if a.fight.clash_taps > _clash_taps.x:
			_clash_fx.tap(1)
		if b.fight.clash_taps > _clash_taps.y:
			_clash_fx.tap(-1)
		_clash_taps = Vector2i(a.fight.clash_taps, b.fight.clash_taps)
		# Full push at the margin that wins the clash, plus a little.
		var margin: float = maxf(1.0, float(COMBAT.clash_win_margin) * 2.0)
		_clash_fx.balance = clampf(float(_clash_taps.x - _clash_taps.y) / margin, -1.0, 1.0)
	elif _clash_fx.active:
		# Ruled: whoever was ahead breaks through (even: a tie burst).
		var diff: int = _clash_taps.x - _clash_taps.y
		var winner: int = 0 if absi(diff) < COMBAT.clash_win_margin else signi(diff)
		var at: Vector3 = _clash_fx.contact()
		_clash_fx.finish(winner)
		if winner != 0:
			impact_frame(0.12, at)  # clash break: kept as it was before the Hamon flash went back to 0.1 s
		_clash_pair = []


func _physics_process(delta: float) -> void:
	if multiplayer.is_server() and not _round_over:
		_update_clashes()
	if multiplayer.is_server():
		_update_dummy()
	if reset_left > 0.0:
		reset_left = maxf(0.0, reset_left - delta)
	if not multiplayer.is_server() or not _round_over or reset_left > 0.0:
		return
	_round_over = false
	round_winner = 0
	round_number += 1
	_holds.clear()
	for p: Player in get_players():
		p.reset_for_round()
		p.clear_donut_hole()
	_face_local_player()
	_clear_combos()
	print("[fight] round %d" % round_number)
	Lobby.netlog.event("round %d" % round_number)
	_broadcast_round()


func _broadcast_round() -> void:
	for peer: int in ready_peers:
		if peer != 1:
			Lobby.send(self, peer, &"_round_state", [scores, round_number, round_winner, reset_left])
	round_changed.emit()


@rpc("authority", "call_remote", "reliable")
func _round_state(score_list: Dictionary, number: int, winner: int, left: float) -> void:
	scores.assign(score_list)
	var new_round: bool = number != round_number
	round_number = number
	round_winner = winner
	reset_left = left
	if new_round:
		Lobby.netlog.event("round %d" % number)
		_face_local_player()
		_clear_combos()
		for p: Player in get_players():
			p.clear_donut_hole()
	round_changed.emit()


func _face_local_player() -> void:
	var me: Player = get_player(multiplayer.get_unique_id())
	if me != null:
		me.face_spawn_direction()


# --- CPU opponent (host decides; every peer sees it as a player) ----------------

func get_cpu() -> Player:
	return get_player(Player.CPU_ID)


## Host: puts the CPU opponent on the next free spawn point, facing the centre. Unlike the
## dummy it fights for real: its knockouts end rounds and score.
func spawn_cpu() -> void:
	if not multiplayer.is_server() or get_cpu() != null:
		return
	var points: Array[Node] = _spawn_points.get_children()
	var point := points[ready_peers.size() % points.size()] as Node3D
	var me: Player = get_player(1)
	var model: String = _dummy_model(me.model_id if me != null else "")
	var face: float = _face_centre(point.global_position)
	var label: String = "CPU (%s)" % CpuBrain.DIFFICULTY_NAMES[_cpu_brain.difficulty]
	_spawn_local(Player.CPU_ID, label, point.global_position, model, face)
	get_cpu().brain = _cpu_brain
	for peer: int in ready_peers:
		if peer != 1:
			Lobby.send(self, peer, &"_spawn_player", [Player.CPU_ID, label, point.global_position, model, face])
	if _menu != null:
		_menu.dummy_page.set_cpu_spawned(true)
	print("[arena] CPU opponent spawned (%s)" % CpuBrain.DIFFICULTY_NAMES[_cpu_brain.difficulty])


func remove_cpu() -> void:
	if not multiplayer.is_server() or get_cpu() == null:
		return
	_despawn_local(Player.CPU_ID)
	scores.erase(Player.CPU_ID)
	for peer: int in ready_peers:
		if peer != 1:
			Lobby.send(self, peer, &"_despawn_player", [Player.CPU_ID])
	_broadcast_round()
	if _menu != null:
		_menu.dummy_page.set_cpu_spawned(false)


## Host: a new difficulty applies right away, and the CPU's name tag follows on its next spawn.
func set_cpu_difficulty(level: int) -> void:
	if multiplayer.is_server():
		_cpu_brain.set_difficulty(level)


# --- Training dummy (host decides; every peer sees it as a player) --------------

func get_dummy() -> Player:
	return get_player(Player.DUMMY_ID)


## Host: puts the training dummy 3 m in front of the host's fighter, facing it.
func spawn_dummy() -> void:
	if not multiplayer.is_server() or get_dummy() != null:
		return
	var me: Player = get_player(1)
	var pos := Vector3(0, 1, 0)
	if me != null:
		pos = me.global_position + Basis(Vector3.UP, me.facing_yaw()) * Vector3(0, 0, -3.0)
		pos.y = me.global_position.y
	var model: String = _dummy_character
	if model.is_empty():
		model = _dummy_model(me.model_id if me != null else "")
	var face: float = me.facing_yaw() + PI if me != null else 0.0
	_spawn_local(Player.DUMMY_ID, "Dummy", pos, model, wrapf(face, -PI, PI))
	get_dummy().brain = _dummy_brain
	for peer: int in ready_peers:
		if peer != 1:
			Lobby.send(self, peer, &"_spawn_player", [Player.DUMMY_ID, "Dummy", pos, model, wrapf(face, -PI, PI)])
	_dummy_revive_at = -1.0
	_menu.dummy_page.set_spawned(true)
	_menu.dummy_page.set_characters(CharacterModel.animated_models(), model)
	print("[arena] training dummy spawned")


func remove_dummy() -> void:
	if not multiplayer.is_server() or get_dummy() == null:
		return
	_despawn_local(Player.DUMMY_ID)
	for peer: int in ready_peers:
		if peer != 1:
			Lobby.send(self, peer, &"_despawn_player", [Player.DUMMY_ID])
	_late_watch.clear()
	_menu.dummy_page.set_spawned(false)


## Host: gives the dummy another look, right away if it's in the arena.
func set_dummy_character(id: String) -> void:
	if not multiplayer.is_server() or not CharacterModel.list_models().has(id):
		return
	_dummy_character = id
	var dummy: Player = get_dummy()
	if dummy == null or dummy.model_id == id:
		return
	dummy.set_model(id)
	for peer: int in ready_peers:
		if peer != 1:
			Lobby.send(self, peer, &"_character_changed", [Player.DUMMY_ID, id])
	print("[arena] training dummy is now %s" % id)


## A look for the dummy when none was picked: animated, and not the host's own fighter
## when there's a choice.
static func _dummy_model(host_model: String) -> String:
	var ids: PackedStringArray = CharacterModel.animated_models()
	for id: String in ids:
		if id != host_model:
			return id
	return ids[0] if not ids.is_empty() else Player.CLIENT_MODEL_ID


## Host: dummy fights never end a round. The dummy gets back up after a knockout, and a
## blow from the dummy that would knock a player out leaves them on 1 hp. Returns the
## result to show.
func _dummy_rules(attacker: Player, target: Player, result: FighterSim.HitResult, hitstun: int) -> FighterSim.HitResult:
	var lands: bool = result == FighterSim.HitResult.HIT or result == FighterSim.HitResult.KO \
		or result == FighterSim.HitResult.BLOCKED or result == FighterSim.HitResult.GUARD_BROKEN
	if target.is_dummy() and lands:
		_dummy_hurt_at = clock
		if result == FighterSim.HitResult.KO:
			_dummy_revive_at = clock + DummyBrain.TUNING.revive_s
	elif attacker.is_dummy() and lands:
		if result == FighterSim.HitResult.KO:
			FighterSim.survive_ko(target.fight, hitstun)
			return FighterSim.HitResult.HIT
	return result


## Host, after a hit: Infinite health keeps the dummy full, and damage the dummy deals is
## noted so it can be given back.
func _dummy_after_damage(attacker: Player, target: Player, lost: int) -> void:
	if target.is_dummy() and _dummy_brain.get_setting(&"health") == DummyBrain.Health.INFINITE \
			and target.fight.action != FighterState.Action.KO:
		target.fight.hp = COMBAT.max_hp
	elif attacker.is_dummy() and not target.is_dummy():
		var entry: Dictionary = _dummy_victims.get(target.peer_id, {"dealt": 0})
		entry["dealt"] = int(entry["dealt"]) + lost
		entry["at"] = clock
		_dummy_victims[target.peer_id] = entry


## Host, every tick: dummy health refills, getting back up, and late-press readouts.
## Respawn has no refill: it only gets back up (full health, same spot) after a knockout.
func _update_dummy() -> void:
	var dummy: Player = get_dummy()
	if dummy != null:
		if _dummy_revive_at >= 0.0 and clock >= _dummy_revive_at:
			_dummy_revive_at = -1.0
			FighterSim.reset(dummy.fight, COMBAT)
			print("[arena] training dummy back up at full health")
		elif _dummy_brain.get_setting(&"health") == DummyBrain.Health.REFILL and dummy.fight.action != FighterState.Action.KO \
				and dummy.fight.hp < COMBAT.max_hp and clock - _dummy_hurt_at > DummyBrain.TUNING.refill_s:
			dummy.fight.hp = COMBAT.max_hp
		# The dummy never runs dry, so its pattern stays the same all session.
		dummy.fight.stamina = CombatTuning.stamina_units(COMBAT.max_stamina)
	for peer: int in _dummy_victims.keys():
		var entry: Dictionary = _dummy_victims[peer]
		var p: Player = get_player(peer)
		if p == null:
			_dummy_victims.erase(peer)
		elif p.fight.action == FighterState.Action.KO or _round_over:
			_dummy_victims.erase(peer)  # knocked out by someone else: nothing to give back
		elif clock - float(entry["at"]) > DummyBrain.TUNING.refill_s and not p.fight.is_stunned():
			p.fight.hp = mini(COMBAT.max_hp, p.fight.hp + int(entry["dealt"]))
			_dummy_victims.erase(peer)
	for peer: int in _late_watch.keys():
		var p: Player = get_player(peer)
		var tick: int = _late_watch[peer]
		if p == null or p.sim_ticks - tick > DummyBrain.TUNING.late_window:
			_late_watch.erase(peer)
			continue
		var press: int = maxi(p.last_guard_press, p.last_dash_press)
		if press > tick:
			_late_watch.erase(peer)
			_send_readout(p, ["HIT", false, press - tick, 0, true])


## Host: when the dummy's attack meets a player, tells that player how their timing was.
## `before`: the player's state just before the hit.
func _dummy_readout(attacker: Player, target: Player, result: FighterSim.HitResult, before: FighterState, front: bool) -> void:
	if not attacker.is_dummy() or target.is_dummy():
		return
	# The dash's perfect frames are its i-frames before perfect_dash_frames; count them from 1.
	var dash_first: int = COMBAT.dash_iframe_start
	var dash_window: int = COMBAT.perfect_dash_frames - dash_first
	var args: Array = []
	match result:
		FighterSim.HitResult.PERFECT_BLOCK:
			args = ["PERFECT BLOCK", true, before.guard_age, before.parry_window]
		FighterSim.HitResult.BLOCKED, FighterSim.HitResult.GUARD_BROKEN:
			var word: String = "BLOCK" if result == FighterSim.HitResult.BLOCKED else "GUARD BROKEN"
			if before.is_guarding() and front and before.guard_age > 0:
				args = [word, false, -(before.guard_age - before.parry_window), 0]
			else:
				args = [word, false, 0, 0]
		FighterSim.HitResult.PERFECT_DODGE:
			args = ["PERFECT DASH", true, before.frame - dash_first + 1, dash_window]
		FighterSim.HitResult.DODGED:
			args = ["DASH", false, -(before.frame - COMBAT.perfect_dash_frames + 1), 0]
		FighterSim.HitResult.HIT, FighterSim.HitResult.KO:
			args = ["HIT", false, 0, 0]
			if not before.is_guarding():
				_late_watch[target.peer_id] = target.sim_ticks
	if args.is_empty():
		return
	args.append(false)
	_send_readout(target, args)


func _send_readout(target: Player, args: Array) -> void:
	print("[dummy] t=%.2f readout for peer %d: %s" % [clock, target.peer_id, str(args)])
	if target.peer_id == 1:
		_timing_readout(args)
	else:
		Lobby.send(self, target.peer_id, &"_timing_readout", [args])


## The local player's timing against the dummy: [word, perfect, frames, window, replaces_last].
@rpc("authority", "call_remote", "reliable")
func _timing_readout(args: Array) -> void:
	if args.size() != 5:
		return
	if _readout == null:
		var layer := CanvasLayer.new()
		layer.layer = 5
		add_child(layer)
		_readout = TimingReadout.new()
		layer.add_child(_readout)
	_readout.show_result(str(args[0]).left(24), bool(args[1]), clampi(int(args[2]), -999, 999), clampi(int(args[3]), 0, 99), bool(args[4]))
