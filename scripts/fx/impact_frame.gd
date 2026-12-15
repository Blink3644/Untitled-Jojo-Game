class_name ImpactFrame
extends Node3D
## The JoJo impact frame (docs/art-direction.md, section 7): for a few frames the screen
## turns into a flat two-tone field with speed lines bursting from the hit, and the
## fighters stay big, solid ink silhouettes on top. Big hits only.
##
## A full-screen quad on the camera reads the depth buffer to tell the fighters (inside a
## body-sized cylinder over each one's feet) from everything else.

const SHADER: String = """
shader_type spatial;
render_mode unshaded, cull_disabled, depth_test_disabled, depth_draw_never, shadows_disabled, fog_disabled;
uniform sampler2D screen_tex : hint_screen_texture, filter_linear;
uniform sampler2D depth_tex : hint_depth_texture, filter_nearest;
uniform vec4 ink : source_color = vec4(0.102, 0.071, 0.125, 1.0);
uniform vec4 mid : source_color = vec4(1.0, 0.23, 0.42, 1.0);
uniform vec4 hot : source_color = vec4(1.0, 0.92, 0.35, 1.0);
uniform float high = 0.5;
uniform vec3 body_a = vec3(0.0, -1000.0, 0.0);
uniform vec3 body_b = vec3(0.0, -1000.0, 0.0);
uniform float body_radius = 0.8;
uniform float body_height = 2.3;
uniform vec2 focus_uv = vec2(0.5, 0.5);
uniform float lines = 70.0;
uniform float line_share = 0.2;

void vertex() {
	POSITION = vec4(VERTEX.xy, 1.0, 1.0);
}

bool in_body(vec3 p, vec3 feet) {
	return p.y > feet.y + 0.03 && p.y < feet.y + body_height && length(p.xz - feet.xz) < body_radius;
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
	vec3 bg = l < high ? mid.rgb : hot.rgb;
	// Speed lines: thin wedges bursting out from the hit, clear in the middle.
	vec2 d = SCREEN_UV - focus_uv;
	d.x *= VIEWPORT_SIZE.x / VIEWPORT_SIZE.y;
	float a = atan(d.y, d.x) / 6.28318 + 0.5;
	float cell = floor(a * lines);
	float pick = fract(sin(cell * 91.7) * 43758.5);
	float edge = abs(fract(a * lines) - 0.5) * 2.0;
	float line = step(1.0 - line_share, pick) * step(edge, 0.55) * smoothstep(0.1, 0.3, length(d));
	bg = mix(bg, l < high ? hot.rgb : mid.rgb, line);
	bool body = in_body(world, body_a) || in_body(world, body_b);
	ALBEDO = body ? ink.rgb : bg;
	ALPHA = 1.0;
}
"""

var _quad: MeshInstance3D
var _mat: ShaderMaterial
var _left: float = 0.0
var _bodies: Array[Node3D] = []


func _ready() -> void:
	_mat = ShaderMaterial.new()
	var sh := Shader.new()
	sh.code = SHADER
	_mat.shader = sh
	_mat.render_priority = 100
	var q := QuadMesh.new()
	q.size = Vector2(2.0, 2.0)
	q.material = _mat
	_quad = MeshInstance3D.new()
	_quad.mesh = q
	_quad.extra_cull_margin = 16384.0
	_quad.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_quad.visible = false
	add_child(_quad)


## Shows the impact frame for `seconds` (2 to 4 frames reads best). `bodies` are the
## fighters' drawn bodies (feet origin), kept as silhouettes; `focus` is where the hit
## landed.
func flash(seconds: float, bodies: Array[Node3D] = [], focus: Vector3 = Vector3.INF) -> void:
	_left = seconds
	_bodies = bodies
	_track_bodies()
	var uv := Vector2(0.5, 0.5)
	var cam: Camera3D = get_viewport().get_camera_3d()
	if cam != null and focus != Vector3.INF and not cam.is_position_behind(focus):
		uv = cam.unproject_position(focus) / get_viewport().get_visible_rect().size
	_mat.set_shader_parameter(&"focus_uv", uv)
	_quad.visible = true


## The drawn bodies move during the frame (knockback, hitstop hold), so follow them.
func _track_bodies() -> void:
	var names: Array[StringName] = [&"body_a", &"body_b"]
	for i: int in names.size():
		var b: Variant = _bodies[i] if i < _bodies.size() else null
		_mat.set_shader_parameter(names[i], (b as Node3D).global_position if is_instance_valid(b) else Vector3(0, -1000, 0))


func _process(delta: float) -> void:
	# The quad rides in front of whatever camera is live.
	var cam: Camera3D = get_viewport().get_camera_3d()
	if cam != null:
		_quad.global_transform = cam.global_transform.translated_local(Vector3(0, 0, -cam.near * 2.0))
	if _left > 0.0:
		_track_bodies()
		_left -= delta
		if _left <= 0.0:
			_quad.visible = false
