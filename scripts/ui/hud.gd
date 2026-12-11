extends CanvasLayer
## Arena HUD: each player's ping, plus control hints.

@onready var _ping_label: Label = %PingLabel


func _ready() -> void:
	Lobby.pings_changed.connect(_refresh)
	Lobby.players_changed.connect(_refresh)
	_refresh()


func _refresh() -> void:
	var lines: PackedStringArray = []
	for peer: int in Lobby.players:
		var tag: String = "host" if peer == 1 else "%d ms" % Lobby.pings.get(peer, 0)
		var you: String = " (you)" if peer == multiplayer.get_unique_id() else ""
		lines.append("%s%s: %s" % [Lobby.players[peer], you, tag])
	if Lobby.sim_latency_ms > 0:
		lines.append("Simulated latency: +%d ms" % Lobby.sim_latency_ms)
	_ping_label.text = "\n".join(lines)
