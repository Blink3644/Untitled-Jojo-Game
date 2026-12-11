class_name Arena
extends Node3D
## The duel arena. The host spawns one Player per peer once that peer has loaded the arena,
## and tells every loaded peer about it. Spawning by RPC (not MultiplayerSpawner) means a peer
## never gets a spawn before its arena exists.

const PLAYER_SCENE: PackedScene = preload("res://scenes/player/player.tscn")

## Peers (including the host, 1) that have loaded the arena and receive game state.
var ready_peers: Array[int] = []

@onready var _players_root: Node3D = $Players
@onready var _spawn_points: Node3D = $SpawnPoints


func _ready() -> void:
	if not Lobby.is_online():
		get_tree().change_scene_to_file.call_deferred(Lobby.MENU_SCENE)
		return
	if multiplayer.is_server():
		multiplayer.peer_disconnected.connect(_on_peer_disconnected)
		ready_peers.append(1)
		_server_spawn(1)
	else:
		Lobby.send(self, 1, &"_client_ready")


@rpc("any_peer", "call_remote", "reliable")
func _client_ready() -> void:
	if not multiplayer.is_server():
		return
	var sender: int = multiplayer.get_remote_sender_id()
	if not Lobby.players.has(sender) or ready_peers.has(sender):
		return
	for child: Node in _players_root.get_children():
		var existing := child as Player
		Lobby.send(self, sender, &"_spawn_player", [existing.peer_id, existing.display_name, existing.global_position])
	ready_peers.append(sender)
	_server_spawn(sender)


func _server_spawn(id: int) -> void:
	var points: Array[Node] = _spawn_points.get_children()
	var point := points[ready_peers.find(id) % points.size()] as Node3D
	var player_name: String = Lobby.players.get(id, NetCodec.DEFAULT_NAME)
	_spawn_local(id, player_name, point.global_position)
	for peer: int in ready_peers:
		if peer != 1:
			Lobby.send(self, peer, &"_spawn_player", [id, player_name, point.global_position])
	print("[arena] spawned %s (peer %d)" % [player_name, id])


@rpc("authority", "call_remote", "reliable")
func _spawn_player(id: int, player_name: String, pos: Vector3) -> void:
	_spawn_local(id, player_name, pos)


func _spawn_local(id: int, player_name: String, pos: Vector3) -> void:
	if _players_root.has_node(str(id)):
		return
	var player := PLAYER_SCENE.instantiate() as Player
	player.name = str(id)
	player.peer_id = id
	player.display_name = player_name
	player.spawn_position = pos
	player.position = pos
	_players_root.add_child(player)


@rpc("authority", "call_remote", "reliable")
func _despawn_player(id: int) -> void:
	_despawn_local(id)


func _despawn_local(id: int) -> void:
	var node: Node = _players_root.get_node_or_null(str(id))
	if node != null:
		node.queue_free()


func _on_peer_disconnected(id: int) -> void:
	ready_peers.erase(id)
	_despawn_local(id)
	for peer: int in ready_peers:
		if peer != 1:
			Lobby.send(self, peer, &"_despawn_player", [id])
