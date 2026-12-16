class_name ClashFx
extends Node3D
## Barrage clash: where the two barrages meet, a white-hot knot of light split into the
## two fighters' colours, sprays of sparks fanning out sideways, a pressure ring snapping
## out every few frames, and dust and floor chips kicked up by ground shockwaves.
##
## The tug-of-war on the fighters (option A): `balance` (-1..1, + = fighter A winning)
## pushes the meeting point toward the loser, grows the winner's colour and spray and
## shrinks the loser's, so who is ahead reads without a HUD. finish() is the break:
## the winner's colour bursts through.

const HOT: Color = Color(1.0, 0.97, 0.88)

@export var color_a: Color = Color(1.0, 0.32, 0.22)  # The Heir: crimson-orange
@export var color_b: Color = Color(0.68, 0.36, 1.0)  # The Usurper: violet
## How far (m) the meeting point slides toward the loser at full balance.
@export var push_range: float = 0.35
## Seconds between pressure rings.
@export var pulse_every: float = 0.13
@export var ground_every: float = 0.32
## Show the tug-of-war on the fighters (false: neutral look, for the HUD-bar option).
@export var show_balance: bool = true

var active: bool = false
var balance: float = 0.0
var _shown_balance: float = 0.0
var _a: Vector3 = Vector3.ZERO
var _b: Vector3 = Vector3.ZERO
var _contact: Vector3 = Vector3.ZERO
var _pulse_t: float = 0.0
var _ground_t: float = 0.0
var _pulse_n: int = 0
var _time: float = 0.0
var _core: MeshInstance3D
var _glow_a: MeshInstance3D
var _glow_b: MeshInstance3D
var _spray_a: CPUParticles3D
var _spray_b: CPUParticles3D
var _chips: CPUParticles3D
var _light: OmniLight3D
var _hum: AudioStreamPlayer3D
static var _crack: AudioStreamWAV = null
static var _hum_stream: AudioStreamWAV = null
static var _break: AudioStreamWAV = null


func _ready() -> void:
	top_level = true
	_core = FxKit.billboard(0.32, HOT, 3.0)
	_glow_a = FxKit.billboard(0.7, color_a, 1.4)
	_glow_b = FxKit.billboard(0.7, color_b, 1.4)
	for n: Node3D in [_glow_a, _glow_b, _core]:
		n.top_level = false
		add_child(n)
	_spray_a = _make_spray(color_a)
	_spray_b = _make_spray(color_b)
	_chips = _make_chips()
	_light = OmniLight3D.new()
	_light.light_color = HOT
	_light.omni_range = 4.0
	_light.omni_attenuation = 1.4
	add_child(_light)
	_hum = AudioStreamPlayer3D.new()
	_hum.stream = _hum_sound()
	_hum.unit_size = 10.0
	_hum.volume_db = -6.0
	add_child(_hum)
	_set_visible(false)


## Starts the clash between two fists (world positions of each fighter's lead fist area,
## or chest height in front of each).
func start(a: Vector3, b: Vector3) -> void:
	active = true
	balance = 0.0
	_shown_balance = 0.0
	set_points(a, b)
	_set_visible(true)
	_spray_a.emitting = true
	_spray_b.emitting = true
	_chips.emitting = true
	_hum.play()
	_burst(1.0)


func set_points(a: Vector3, b: Vector3) -> void:
	_a = a
	_b = b


## One counted tap from a side (+1 = A, -1 = B): a small kick of sparks from that side,
## so mashing reads on screen.
func tap(side: int) -> void:
	if not active:
		return
	var line: Vector3 = (_b - _a).normalized()
	var dir: Vector3 = line * float(side)
	var col: Color = color_a if side > 0 else color_b
	FxKit.streak_burst(self, _contact, (dir + Vector3.UP * 0.3).normalized(), 55.0, 5, 6.0, 0.22, FxKit.ramp([Color(HOT, 1.0), Color(col, 1.0), Color(col, 0.0)], [0.0, 0.3, 1.0]), 0.2)


## The break: the winner (+1 = A, -1 = B) drives through. A big burst in the winner's
## colour, a screen warp and floor shockwave, then the clash effect stops.
func finish(winner: int) -> void:
	if not active:
		return
	active = false
	# A tie (0) bursts white-hot and straight up.
	var col: Color = HOT if winner == 0 else (color_a if winner > 0 else color_b)
	var line: Vector3 = (_b - _a).normalized() * float(winner) if winner != 0 else Vector3.UP
	_spray_a.emitting = false
	_spray_b.emitting = false
	_chips.emitting = false
	_hum.stop()
	FxKit.spawn_flash(self, _contact, 1.3, HOT, 3.0, 0.2)
	FxKit.spawn_flash(self, _contact + line * 0.35, 1.8, col, 2.0, 0.3)
	FxKit.spawn_light(self, _contact, col, 3.0, 5.0, 0.45)
	FxKit.spawn_shockwave(self, _contact, 3.5, 0.45, 0.06, col)
	FxKit.spawn_shockwave(self, Vector3(_contact.x, 0.03, _contact.z), 5.0, 0.6, 0.05, col, true)
	FxKit.spawn_ring(self, Vector3(_contact.x, 0.04, _contact.z), Basis(), 0.3, 4.0, 0.5, col, 2.5)
	var plane: Basis = FxKit.facing_camera(self, _contact)
	for k: int in 3:
		FxKit.spawn_ring(self, _contact + line * (0.2 * k), plane, 0.2, 0.8 + k * 0.4, 0.3 + k * 0.08, col if k > 0 else HOT, 2.2)
	var cols: Gradient = FxKit.ramp([Color(HOT, 1.0), Color(col, 1.0), Color(col, 0.0)], [0.0, 0.25, 1.0])
	FxKit.streak_burst(self, _contact, line, 40.0, 40, 14.0, 0.5, cols, 0.4)
	FxKit.cube_burst(self, _contact, (line + Vector3.UP * 0.4).normalized(), 45.0, 30, 7.0, 0.06, cols, 0.8)
	FxKit.cube_burst(self, Vector3(_contact.x, 0.05, _contact.z), Vector3.UP, 70.0, 24, 5.0, 0.07,
		FxKit.ramp([Color(0.55, 0.5, 0.5, 1.0), Color(0.35, 0.3, 0.32, 1.0)], [0.0, 1.0]), 0.9)
	FxKit.play(self, _contact, _break_sound(), 2.0)
	var tw := create_tween()
	tw.tween_interval(0.05)
	tw.tween_callback(func() -> void: _set_visible(false))


## The meeting point now (for cameras and HUD).
func contact() -> Vector3:
	return _contact


func _process(delta: float) -> void:
	if not active:
		return
	_time += delta
	_shown_balance = lerpf(_shown_balance, balance if show_balance else 0.0, 1.0 - exp(-delta * 8.0))
	var line: Vector3 = (_b - _a)
	var mid: Vector3 = (_a + _b) * 0.5
	_contact = mid + line.normalized() * _shown_balance * push_range
	global_position = _contact
	var lead_a: float = clampf(0.5 + _shown_balance * 0.5, 0.0, 1.0)
	var lead_b: float = 1.0 - lead_a
	var flicker: float = 0.85 + 0.15 * sin(_time * 63.0) + 0.1 * sin(_time * 151.0)
	_core.scale = Vector3.ONE * (0.9 + 0.25 * flicker)
	# Each side's colour glows on its own side, the winner's bigger.
	var to_a: Vector3 = (_a - _contact).normalized()
	_glow_a.global_position = _contact + to_a * 0.12
	_glow_b.global_position = _contact - to_a * 0.12
	_glow_a.scale = Vector3.ONE * lerpf(0.45, 1.15, lead_a) * flicker
	_glow_b.scale = Vector3.ONE * lerpf(0.45, 1.15, lead_b) * flicker
	# The leader's spray is longer and faster (CPU particles can't thin their count live).
	_spray_a.scale_amount_max = lerpf(0.5, 1.6, lead_a)
	_spray_b.scale_amount_max = lerpf(0.5, 1.6, lead_b)
	_spray_a.initial_velocity_max = lerpf(5.0, 13.0, lead_a)
	_spray_b.initial_velocity_max = lerpf(5.0, 13.0, lead_b)
	# Sprays fan out sideways and toward the side being pushed back.
	_aim(_spray_a, (-to_a * 0.9 + Vector3.UP * 0.25).normalized())
	_aim(_spray_b, (to_a * 0.9 + Vector3.UP * 0.25).normalized())
	_light.light_energy = 1.1 * flicker
	_light.light_color = HOT.lerp(color_a if _shown_balance > 0.0 else color_b, absf(_shown_balance) * 0.7)
	_pulse_t -= delta
	if _pulse_t <= 0.0:
		_pulse_t = pulse_every
		_pulse_n += 1
		_burst(0.45)
	_ground_t -= delta
	if _ground_t <= 0.0:
		_ground_t = ground_every
		var floor_at := Vector3(_contact.x, 0.03, _contact.z)
		FxKit.spawn_shockwave(self, floor_at, 2.6, 0.4, 0.035, HOT, true)
		FxKit.spawn_ring(self, floor_at, Basis(), 0.2, 2.2, 0.4, Color(0.85, 0.8, 0.75), 0.9)
		FxKit.play(self, _contact, _crack_sound(), -8.0)


## A pressure ring at the meeting point, in the leader's colour.
func _burst(k: float) -> void:
	var lead: Color = color_a if _shown_balance > 0.05 else (color_b if _shown_balance < -0.05 else HOT)
	var col: Color = HOT if _pulse_n % 2 == 0 else lead
	# Camera facing: a ring in the plane between the fighters is edge-on from the side.
	FxKit.spawn_ring(self, _contact, FxKit.facing_camera(self, _contact), 0.08, 0.55 + 0.5 * k, 0.16, col, 2.2)
	FxKit.spawn_shockwave(self, _contact, 1.1 + k, 0.18, 0.03 * k, col)



func _aim(p: CPUParticles3D, dir: Vector3) -> void:
	p.direction = dir


func _set_visible(on: bool) -> void:
	for n: Node3D in [_core, _glow_a, _glow_b, _light]:
		n.visible = on


func _make_spray(col: Color) -> CPUParticles3D:
	var p := CPUParticles3D.new()
	p.amount = 70
	p.lifetime = 0.32
	p.explosiveness = 0.0
	p.local_coords = false
	p.spread = 70.0
	p.initial_velocity_min = 4.0
	p.initial_velocity_max = 10.0
	p.gravity = Vector3(0, -5.0, 0)
	p.damping_min = 3.0
	p.damping_max = 6.0
	p.particle_flag_align_y = true
	p.color_ramp = FxKit.ramp([Color(HOT, 1.0), Color(col, 1.0), Color(col, 0.0)], [0.0, 0.3, 1.0])
	p.mesh = FxKit.streak_mesh(0.025, 0.3)
	p.emitting = false
	add_child(p)
	return p


## Little glowing chips knocked out of the fists' meeting point.
func _make_chips() -> CPUParticles3D:
	var p := CPUParticles3D.new()
	p.amount = 24
	p.lifetime = 0.6
	p.local_coords = false
	p.direction = Vector3.UP
	p.spread = 80.0
	p.initial_velocity_min = 1.5
	p.initial_velocity_max = 4.5
	p.gravity = Vector3(0, -8.0, 0)
	p.angular_velocity_min = -400.0
	p.angular_velocity_max = 400.0
	var curve := Curve.new()
	curve.add_point(Vector2(0, 1))
	curve.add_point(Vector2(1, 0))
	p.scale_amount_curve = curve
	p.color_ramp = FxKit.ramp([Color(HOT, 1.0), Color(1.0, 0.7, 0.4, 1.0)], [0.0, 1.0])
	var b := BoxMesh.new()
	b.size = Vector3.ONE * 0.035
	var mat := StandardMaterial3D.new()
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mat.vertex_color_use_as_albedo = true
	mat.albedo_color = FxKit.hdr(Color.WHITE, 2.0)
	b.material = mat
	p.mesh = b
	p.emitting = false
	add_child(p)
	return p


## A low grinding roar with a fast flutter (fists striking many times a second).
static func _hum_sound() -> AudioStreamWAV:
	if _hum_stream == null:
		var rng := RandomNumberGenerator.new()
		rng.seed = 23
		var low: Array[float] = [0.0]
		var length: float = 2.0
		_hum_stream = FxKit.synth(length, func(t: float) -> float:
			low[0] = lerpf(low[0], rng.randf_range(-1.0, 1.0), 0.18)
			var flutter: float = 0.55 + 0.45 * absf(sin(TAU * 11.0 * t))
			var tone: float = sin(TAU * 82.0 * t) * 0.5 + sin(TAU * 123.0 * t) * 0.3
			var edge: float = minf(1.0, minf(t, length - t) * 40.0)
			return (tone + low[0] * 1.6) * flutter * 0.55 * edge)
		_hum_stream.loop_mode = AudioStreamWAV.LOOP_FORWARD
		_hum_stream.loop_end = int(length * 22050) - 1
	return _hum_stream


static func _crack_sound() -> AudioStreamWAV:
	if _crack == null:
		var rng := RandomNumberGenerator.new()
		rng.seed = 31
		_crack = FxKit.synth(0.18, func(t: float) -> float:
			return (rng.randf_range(-1.0, 1.0) * exp(-t * 45.0) + sin(TAU * 60.0 * t) * exp(-t * 20.0)) * 0.8)
	return _crack


static func _break_sound() -> AudioStreamWAV:
	if _break == null:
		var rng := RandomNumberGenerator.new()
		rng.seed = 37
		var low: Array[float] = [0.0]
		_break = FxKit.synth(0.9, func(t: float) -> float:
			low[0] = lerpf(low[0], rng.randf_range(-1.0, 1.0), 0.3)
			var boom: float = sin(TAU * (48.0 + 90.0 * exp(-t * 12.0)) * t) * exp(-t * 4.5)
			var crack: float = rng.randf_range(-1.0, 1.0) * exp(-t * 30.0)
			var ring: float = sin(TAU * 1480.0 * t) * exp(-t * 9.0) * 0.25
			return boom * 0.9 + crack * 0.6 + low[0] * exp(-t * 5.0) * 0.8 + ring)
	return _break
