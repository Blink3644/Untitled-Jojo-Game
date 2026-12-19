extends CanvasLayer
## Arena HUD: both health bars (you on the left), round score, the knockout banner,
## a small lock-on dot on the opponent, your stamina, pings and control hints.
## Everything is read from the arena and its players each frame; nothing here changes
## the game.

const BAR_WIDTH: float = 470.0
const BAR_HEIGHT: float = 22.0
const GOLD := Color(1.0, 0.76, 0.2)
const TRAIL := Color(0.86, 0.2, 0.2)
const KO_PINK := Color(1.0, 0.23, 0.42)
const STAMINA_GREEN := Color(0.35, 0.8, 0.35)
## The lock-on dot sits this high on the target (chest), in metres above its feet.
const LOCK_HEIGHT: float = 1.25
const FIGHT_BANNER_S: float = 1.0

@onready var _ping_label: Label = %PingLabel
@onready var _controls_label: Label = $ControlsLabel

var _arena: Arena
var _bars: Array[HealthBar] = []
var _names: Array[Label] = []
var _score: Label
var _round: Label
var _banner: Label
var _banner_sub: Label
var _banner_count: Label
var _lock_dot: LockDot
var _stamina_bar: HealthBar
var _fight_left: float = 0.0
## When the current knockout's banner was first due (s), or -1.
var _ko_at: float = -1.0
var _last_round: int = 1


func _ready() -> void:
	_arena = get_parent() as Arena
	Lobby.pings_changed.connect(_refresh_pings)
	Lobby.players_changed.connect(_refresh_pings)
	_build()
	if _arena != null:
		_arena.round_changed.connect(_on_round_changed)
	_refresh_pings()


func _build() -> void:
	_ping_label.position = Vector2(30, 100)
	_controls_label.text = "LMB jab   R heavy   E barrage (hold)   F guard (hold)   Q dash   G grab   V kick (S+V low, W+V round kick)   T Donut   C breathe   Tab lock-on   Space jump   Shift sprint   Esc menu"
	_controls_label.visible = not Lobby.film_donut  # dev film mode: clean frame
	_controls_label.tooltip_text = "Hold breathe to charge Hamon. Once charged, your next jab is a Hamon strike and your next heavy (at a fuller charge) is the Hamon special.\nF8 saves the last 15 seconds as a clip for bug reports.\nController: X jab, Y heavy, RB barrage, LB guard, B dash, RT grab, D-pad down kick (stick back for a low kick, forward for a round kick), D-pad up Donut, LT breathe, R3 lock-on, A jump, L3 sprint, Share save clip"
	for side: int in 2:
		var bar := HealthBar.new()
		bar.size = Vector2(BAR_WIDTH, BAR_HEIGHT)
		bar.slant = -1.0 if side == 0 else 1.0
		bar.anchor_left = 0.0 if side == 0 else 1.0
		bar.anchor_right = bar.anchor_left
		bar.position = Vector2(30, 54) if side == 0 else Vector2(-30 - BAR_WIDTH, 54)
		bar.from_right = side == 1
		add_child(bar)
		_bars.append(bar)
		var label := _outlined(22, 2)
		label.anchor_left = bar.anchor_left
		label.anchor_right = bar.anchor_left
		label.size = Vector2(BAR_WIDTH, 30)
		label.position = Vector2(30, 20) if side == 0 else Vector2(-30 - BAR_WIDTH, 20)
		label.horizontal_alignment = HORIZONTAL_ALIGNMENT_LEFT if side == 0 else HORIZONTAL_ALIGNMENT_RIGHT
		add_child(label)
		_names.append(label)
	_score = _centered(_outlined(34, 3), 14, 44)
	_round = _centered(_outlined(14, 1), 58, 20)
	# High and a little smaller, so a knocked-out body near the middle stays in view.
	_banner = _centered(_outlined(110, 8), 78, 136)
	_banner.add_theme_color_override(&"font_color", KO_PINK)
	_banner.add_theme_color_override(&"font_outline_color", Color(0.1, 0.0, 0.06))
	_banner.pivot_offset = Vector2(640, 68)
	_banner.rotation = deg_to_rad(-6.0)
	_banner_sub = _centered(_outlined(28, 3), 214, 40)
	_banner_count = _centered(_outlined(18, 2), 254, 28)
	_lock_dot = LockDot.new()
	_lock_dot.set_anchors_preset(Control.PRESET_FULL_RECT)
	_lock_dot.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(_lock_dot)
	move_child(_lock_dot, 0)
	# Your stamina, a thin green bar under your health (Elden Ring style).
	_stamina_bar = HealthBar.new()
	_stamina_bar.size = Vector2(BAR_WIDTH * 0.7, 9)
	_stamina_bar.position = Vector2(30, 84)
	_stamina_bar.fill_color = STAMINA_GREEN
	_stamina_bar.show_trail = false
	add_child(_stamina_bar)
	_on_round_changed()


func _outlined(font_size: int, outline: int) -> Label:
	var label := Label.new()
	label.add_theme_font_size_override(&"font_size", font_size)
	label.add_theme_color_override(&"font_outline_color", Color.BLACK)
	label.add_theme_constant_override(&"outline_size", outline * 2 + 2)
	label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	return label


func _centered(label: Label, top: float, height: float) -> Label:
	label.set_anchors_preset(Control.PRESET_TOP_WIDE)
	label.offset_top = top
	label.offset_bottom = top + height
	label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	add_child(label)
	return label


func _process(delta: float) -> void:
	if _arena == null:
		return
	var me: Player = _arena.get_player(multiplayer.get_unique_id())
	var other: Player = null
	# A real opponent first; the training dummy only when there's no one else.
	for p: Player in _arena.get_players():
		if p != me and (other == null or other.is_dummy()):
			other = p
	_show_fighter(0, me)
	_show_fighter(1, other)
	_lock_dot.target_point = Vector2.INF
	if me != null and me.lock_target != null and is_instance_valid(me.lock_target) and not Lobby.film_donut:
		var cam: Camera3D = get_viewport().get_camera_3d()
		var chest: Vector3 = me.lock_target.get_node(^"Visual").global_position + Vector3.UP * LOCK_HEIGHT
		if cam != null and not cam.is_position_behind(chest):
			_lock_dot.target_point = cam.unproject_position(chest)
	_lock_dot.queue_redraw()
	_stamina_bar.visible = me != null
	if me != null:
		_stamina_bar.value = me.fight.stamina_fraction(me.combat.max_stamina)
	_fight_left = maxf(0.0, _fight_left - delta)
	_update_banner()


func _show_fighter(side: int, p: Player) -> void:
	_bars[side].visible = p != null
	_names[side].visible = p != null
	if p == null:
		return
	_names[side].text = p.display_name
	_bars[side].value = float(p.fight.hp) / float(maxi(p.combat.max_hp, 1))


func _on_round_changed() -> void:
	if _arena == null:
		return
	var me: int = multiplayer.get_unique_id()
	var mine: int = _arena.scores.get(me, 0)
	var theirs: int = 0
	for peer: int in _arena.scores:
		if peer != me:
			theirs = _arena.scores[peer]
	_score.text = "%d - %d" % [mine, theirs]
	_round.text = "ROUND %d" % _arena.round_number
	if _arena.round_winner == 0 and _arena.round_number > _last_round:
		_fight_left = FIGHT_BANNER_S
	_last_round = _arena.round_number
	_update_banner()


func _update_banner() -> void:
	# The K.O. banner waits a moment so you see the body land first.
	var now: float = _arena.clock
	if _arena.round_winner == 0:
		_ko_at = -1.0
	elif _ko_at < 0.0:
		_ko_at = now
	if _arena.round_winner != 0 and now - _ko_at < HitFx.tuning().ko_banner_delay:
		_banner.visible = false
		_banner_sub.visible = false
		_banner_count.visible = false
	elif _arena.round_winner != 0:
		_banner.visible = true
		_banner.text = "K.O."
		_banner_sub.visible = true
		var winner_player: Player = _arena.get_player(_arena.round_winner)
		var winner: String = Lobby.players.get(_arena.round_winner, winner_player.display_name if winner_player != null else "Someone")
		_banner_sub.text = "%s wins the round" % winner
		_banner_count.visible = true
		_banner_count.text = "Next round in %d" % ceili(_arena.reset_left)
	elif _fight_left > 0.0:
		_banner.visible = true
		_banner.text = "FIGHT!"
		_banner_sub.visible = false
		_banner_count.visible = false
	else:
		_banner.visible = false
		_banner_sub.visible = false
		_banner_count.visible = false


func _refresh_pings() -> void:
	var lines: PackedStringArray = []
	for peer: int in Lobby.players:
		if peer == 1:
			continue
		lines.append("Ping %d ms" % Lobby.pings.get(peer, 0))
	if multiplayer.is_server():
		var share: String = LocalAddresses.share_ip(IP.get_local_addresses())
		if not share.is_empty() and Lobby.players.size() < 2:
			lines.append("Friends join you at: %s" % share)
	if Lobby.sim_latency_ms > 0:
		lines.append("Simulated latency: +%d ms" % Lobby.sim_latency_ms)
	_ping_label.text = "\n".join(lines)


## A slanted bar that drains from one end, with a red trail that catches up.
class HealthBar extends Control:
	var value: float = 1.0
	var slant: float = -1.0
	var from_right: bool = false
	var fill_color: Color = GOLD
	var show_trail: bool = true
	var _trail: float = 1.0

	func _ready() -> void:
		mouse_filter = Control.MOUSE_FILTER_IGNORE

	func _process(delta: float) -> void:
		value = clampf(value, 0.0, 1.0)
		if _trail < value:
			_trail = value
		else:
			_trail = move_toward(_trail, value, delta * 0.6)
		queue_redraw()

	func _draw() -> void:
		var w: float = size.x
		var h: float = size.y
		var lean: float = h * 0.27 * slant
		_quad(0.0, 1.0, Color(0.13, 0.13, 0.13), lean)
		if show_trail:
			_quad(_lo(_trail), _hi(_trail), TRAIL, lean)
		_quad(_lo(value), _hi(value), fill_color, lean)
		var outline := PackedVector2Array([Vector2(-lean, 0), Vector2(w - lean, 0), Vector2(w + lean, h), Vector2(lean, h), Vector2(-lean, 0)])
		draw_polyline(outline, Color.BLACK, 3.0)

	func _lo(v: float) -> float:
		return 1.0 - v if from_right else 0.0

	func _hi(v: float) -> float:
		return 1.0 if from_right else v

	## Fills the bar from fraction a to b, as a parallelogram.
	func _quad(a: float, b: float, color: Color, lean: float) -> void:
		if b <= a:
			return
		var w: float = size.x
		var h: float = size.y
		draw_colored_polygon(PackedVector2Array([
			Vector2(a * w - lean, 0), Vector2(b * w - lean, 0), Vector2(b * w + lean, h), Vector2(a * w + lean, h)]), color)


## The lock-on marker: a small white dot with a soft glow, drawn where the target's
## chest is on screen.
class LockDot extends Control:
	var target_point: Vector2 = Vector2.INF

	func _draw() -> void:
		if not target_point.is_finite():
			return
		draw_circle(target_point, 9.0, Color(1, 1, 1, 0.12))
		draw_circle(target_point, 6.0, Color(1, 1, 1, 0.25))
		draw_circle(target_point, 3.5, Color(1, 1, 1, 0.95))
