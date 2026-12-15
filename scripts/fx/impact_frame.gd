class_name ImpactFrame
extends CanvasLayer
## The JoJo impact frame (docs/art-direction.md, section 7): for a few frames the whole
## screen is redrawn in a 3-tone ramp by brightness. Big hits only.

const SHADER: String = """
shader_type canvas_item;
uniform sampler2D screen_tex : hint_screen_texture, filter_linear;
uniform vec4 ink : source_color = vec4(0.102, 0.071, 0.125, 1.0);
uniform vec4 mid : source_color = vec4(1.0, 0.23, 0.42, 1.0);
uniform vec4 hot : source_color = vec4(1.0, 0.92, 0.35, 1.0);
uniform float low = 0.22;
uniform float high = 0.5;
void fragment() {
	vec3 c = texture(screen_tex, SCREEN_UV).rgb;
	float l = dot(c, vec3(0.299, 0.587, 0.114));
	vec3 o = l < low ? ink.rgb : (l < high ? mid.rgb : hot.rgb);
	COLOR = vec4(o, 1.0);
}
"""

var _rect: ColorRect
var _left: float = 0.0


func _ready() -> void:
	layer = 50
	_rect = ColorRect.new()
	_rect.set_anchors_preset(Control.PRESET_FULL_RECT)
	_rect.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var sh := Shader.new()
	sh.code = SHADER
	var mat := ShaderMaterial.new()
	mat.shader = sh
	_rect.material = mat
	_rect.visible = false
	add_child(_rect)


## Shows the impact frame for `seconds` (2 to 4 frames reads best).
func flash(seconds: float) -> void:
	_left = seconds
	_rect.visible = true


func _process(delta: float) -> void:
	if _left > 0.0:
		_left -= delta
		if _left <= 0.0:
			_rect.visible = false
