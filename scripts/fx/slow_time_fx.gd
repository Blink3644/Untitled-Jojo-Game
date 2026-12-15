class_name SlowTimeFx
extends Node3D
## The slow-time look (perfect block / perfect dash): for the slowdown the world drains to
## a cold ink-violet wash while the two fighters keep full colour, screentone dots creep
## in from the corners, faint speed lines hang around the moment, thin ink bars close in
## at top and bottom, and the sound drops under water (low-pass + a dragged whoosh),
## then everything snaps back with a rising whoosh. Our own Inked Voxel treatment.
##
## Like ImpactFrame, a full-screen quad on the camera reads the depth buffer to tell the
## fighters (a body-sized cylinder over each one's feet) from everything else.

const SHADER: String = """
shader_type spatial;
render_mode unshaded, cull_disabled, depth_test_disabled, depth_draw_never, shadows_disabled, fog_disabled;
uniform sampler2D screen_tex : hint_screen_texture, filter_linear;
uniform sampler2D depth_tex : hint_depth_texture, filter_nearest;
uniform float strength = 0.0;
uniform vec4 ink : source_color = vec4(0.102, 0.071, 0.125, 1.0);
uniform vec4 shadow_tint : source_color = vec4(0.16, 0.12, 0.3, 1.0);
uniform vec4 light_tint : source_color = vec4(0.82, 0.8, 0.95, 1.0);
uniform vec4 accent : source_color = vec4(1.0, 0.84, 0.3, 1.0);
uniform vec3 body_a = vec3(0.0, -1000.0, 0.0);
uniform vec3 body_b = vec3(0.0, -1000.0, 0.0);
uniform float body_radius = 0.75;
uniform float body_height = 2.3;
uniform vec2 focus_uv = vec2(0.5, 0.5);
uniform float dot_cells = 90.0;

void vertex() {
	POSITION = vec4(VERTEX.xy, 1.0, 1.0);
}

bool in_body(vec3 p, vec3 feet) {
	return p.y > feet.y - 0.05 && p.y < feet.y + body_height && length(p.xz - feet.xz) < body_radius;
}

void fragment() {
	float depth = texture(depth_tex, SCREEN_UV).r;
#if CURRENT_RENDERER == RENDERER_COMPATIBILITY
	vec3 ndc = vec3(SCREEN_UV, depth) * 2.0 - 1.0;
#else
	vec3 ndc = vec3(SCREEN_UV * 2.0 - 1.0, depth);
#endif
	vec4 view = INV_PROJECTION_MATRIX * vec4(ndc, 1.0);
	view.xyz /= view.w;
	vec3 world = (INV_VIEW_MATRIX * vec4(view.xyz, 1.0)).xyz;
	vec3 c = texture(screen_tex, SCREEN_UV).rgb;
	float l = dot(c, vec3(0.299, 0.587, 0.114));
	bool body = in_body(world, body_a) || in_body(world, body_b);
	float s = strength;
	// The world: drained to a two-tone violet wash (bright glows survive as pale light).
	vec3 wash = mix(shadow_tint.rgb, light_tint.rgb, smoothstep(0.05, 0.75, l));
	wash = mix(wash, min(c, vec3(1.0)), smoothstep(1.2, 2.5, l) * 0.6);
	// Fighters keep their colour; nothing here adds light, so the glow pass doesn't
	// bloom what the overlay draws.
	vec3 col = body ? c : mix(c, wash, s * 0.88);

	vec2 aspect = vec2(VIEWPORT_SIZE.x / VIEWPORT_SIZE.y, 1.0);
	vec2 d = (SCREEN_UV - focus_uv) * aspect;
	float r = length(d);
	// Screentone: rotated dot grid, dots grow toward the corners.
	vec2 cuv = (SCREEN_UV * aspect) * dot_cells;
	cuv = mat2(vec2(0.7071, 0.7071), vec2(-0.7071, 0.7071)) * cuv;
	float cell_d = length(fract(cuv) - 0.5);
	vec2 vc = (SCREEN_UV - 0.5) * aspect;
	float edge = smoothstep(0.45, 0.95, length(vc));
	float dot_r = edge * 0.48 * s;
	float dots = 1.0 - smoothstep(dot_r - 0.06, dot_r, cell_d);
	if (!body) {
		col = mix(col, ink.rgb, dots * 0.85);
	}
	// Speed lines hanging around the moment: thin, faint, clear near the focus.
	float a = atan(d.y, d.x) / 6.28318 + 0.5;
	float lines = 110.0;
	float cell = floor(a * lines);
	float pick = fract(sin(cell * 78.233) * 43758.5);
	float lw = abs(fract(a * lines) - 0.5) * 2.0;
	float line = step(0.78, pick) * step(lw, 0.25) * smoothstep(0.32, 0.6, r);
	if (!body) {
		col = mix(col, light_tint.rgb, line * 0.14 * s);
	}
	// Ink bars closing in at top and bottom, with a thin gold inner edge.
	float bar = 0.075 * s;
	float y = min(SCREEN_UV.y, 1.0 - SCREEN_UV.y);
	if (y < bar) {
		col = ink.rgb;
	} else if (y < bar + 0.004 * s) {
		col = accent.rgb;
	}
	// Overlay output is clamped below the glow threshold where it changed the image.
	ALBEDO = body ? col : min(col, vec3(0.98));
	ALPHA = 1.0;
}
"""

## Seconds to ease in and out (game time, before the slowdown itself).
@export var fade_in: float = 0.06
@export var fade_out: float = 0.14

var _quad: MeshInstance3D
var _mat: ShaderMaterial
var _bodies: Array[Node3D] = []
var _strength: float = 0.0
var _target: float = 0.0
var _hold: float = 0.0
var _focus: Vector3 = Vector3.INF
var _lowpass_idx: int = -1
static var _drag_in: AudioStreamWAV = null
static var _drag_out: AudioStreamWAV = null


func _ready() -> void:
	_mat = ShaderMaterial.new()
	var sh := Shader.new()
	sh.code = SHADER
	_mat.shader = sh
	# First of the see-through pass: the screen copy it reads holds only the solid world,
	# so anything drawn before it would be painted over. Effects (sparks, flashes) then
	# draw on top in full colour and pop against the washed-out world. The impact frame
	# (100) still covers everything.
	_mat.render_priority = -100
	var q := QuadMesh.new()
	q.size = Vector2(2.0, 2.0)
	q.material = _mat
	_quad = MeshInstance3D.new()
	_quad.mesh = q
	_quad.extra_cull_margin = 16384.0
	_quad.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_quad.visible = false
	add_child(_quad)


## Starts the look for `seconds` of real time (the slowed span). `bodies` are the two
## fighters' feet-origin body nodes, kept in colour; `focus` is where it happened.
func start(seconds: float, bodies: Array[Node3D], focus: Vector3) -> void:
	_bodies = bodies
	_focus = focus
	_target = 1.0
	_hold = seconds
	_set_lowpass(true)
	_play(_drag_sound(false), -2.0)
	_quad.visible = true


## Follows slow time as the fight runs it (the arena calls this every frame): on while
## any fighter's slow-time clock runs. Starts and ends the sound dip on the edges.
func set_active(on: bool, bodies: Array[Node3D], focus: Vector3) -> void:
	_bodies = bodies
	if on and focus != Vector3.INF:
		_focus = focus
	if on == (_target > 0.5):
		return
	_hold = 0.0
	_target = 1.0 if on else 0.0
	_set_lowpass(on)
	_play(_drag_sound(not on), -4.0 if not on else -2.0)


func _process(delta: float) -> void:
	var cam: Camera3D = get_viewport().get_camera_3d()
	if cam != null:
		_quad.global_transform = cam.global_transform.translated_local(Vector3(0, 0, -cam.near * 2.0))
		if _focus != Vector3.INF and not cam.is_position_behind(_focus):
			_mat.set_shader_parameter(&"focus_uv", cam.unproject_position(_focus) / get_viewport().get_visible_rect().size)
	if _hold > 0.0:
		_hold -= delta
		if _hold <= 0.0:
			_target = 0.0
			_set_lowpass(false)
			_play(_drag_sound(true), -4.0)
	var rate: float = (1.0 / fade_in) if _target > _strength else (1.0 / fade_out)
	_strength = move_toward(_strength, _target, delta * rate)
	_mat.set_shader_parameter(&"strength", _strength)
	var names: Array[StringName] = [&"body_a", &"body_b"]
	for i: int in names.size():
		var b: Variant = _bodies[i] if i < _bodies.size() else null
		_mat.set_shader_parameter(names[i], (b as Node3D).global_position if is_instance_valid(b) else Vector3(0, -1000, 0))
	_quad.visible = _strength > 0.001


## Muffles the master bus while time is slow (a low-pass that sweeps down and back).
func _set_lowpass(on: bool) -> void:
	var bus: int = AudioServer.get_bus_index(&"Master")
	if _lowpass_idx < 0:
		var lp := AudioEffectLowPassFilter.new()
		lp.cutoff_hz = 20000.0
		AudioServer.add_bus_effect(bus, lp)
		_lowpass_idx = AudioServer.get_bus_effect_count(bus) - 1
	var effect: AudioEffectLowPassFilter = AudioServer.get_bus_effect(bus, _lowpass_idx) as AudioEffectLowPassFilter
	var tw := create_tween()
	tw.tween_method(func(v: float) -> void: effect.cutoff_hz = v, effect.cutoff_hz, 900.0 if on else 20000.0, 0.08 if on else 0.2)


func _exit_tree() -> void:
	if _lowpass_idx >= 0:
		AudioServer.remove_bus_effect(AudioServer.get_bus_index(&"Master"), _lowpass_idx)
		_lowpass_idx = -1


func _play(stream: AudioStream, db: float) -> void:
	var p := AudioStreamPlayer.new()
	p.stream = stream
	p.volume_db = db
	p.bus = &"Master"
	add_child(p)
	p.play()
	p.finished.connect(p.queue_free)


## A dragged whoosh: filtered noise under a tone that sweeps down (into slow time) or up
## (back out).
static func _drag_sound(rising: bool) -> AudioStreamWAV:
	if rising and _drag_out != null:
		return _drag_out
	if not rising and _drag_in != null:
		return _drag_in
	var rng := RandomNumberGenerator.new()
	rng.seed = 9 if rising else 5
	var low: Array[float] = [0.0]
	var phase: Array[float] = [0.0]
	var length: float = 0.35 if rising else 0.55
	var s: AudioStreamWAV = FxKit.synth(length, func(t: float) -> float:
		var k: float = t / length
		var hz: float = lerpf(180.0, 520.0, k) if rising else lerpf(420.0, 70.0, sqrt(k))
		phase[0] += TAU * hz / 22050.0
		low[0] = lerpf(low[0], rng.randf_range(-1.0, 1.0), 0.08 if rising else 0.05)
		var env: float = sin(k * PI) if rising else minf(1.0, t * 30.0) * pow(1.0 - k, 1.4)
		return (sin(phase[0]) * 0.45 + low[0] * 2.2) * env * 0.7)
	if rising:
		_drag_out = s
	else:
		_drag_in = s
	return s
