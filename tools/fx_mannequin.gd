class_name FxMannequin
extends Node3D
## A blocky stand-in fighter for effect mockups: original, built from boxes in the
## Inked Voxel look (toon shading, ink outline), with the same jointed parts a converted
## character has, so RigAnimator poses it like the real models. Mockups only.

const INK: Color = Color(0.102, 0.071, 0.125)

const OUTLINE_SHADER: String = """
shader_type spatial;
render_mode unshaded, cull_front, shadows_disabled;
uniform vec4 ink : source_color = vec4(0.102, 0.071, 0.125, 1.0);
uniform float width = 0.018;
void vertex() {
	VERTEX += NORMAL * width;
}
void fragment() {
	ALBEDO = ink.rgb;
}
"""

## Palette: main (coat / suit), second (trim / under), skin, accent (glowing bits).
@export var main: Color = Color(0.72, 0.1, 0.14)
@export var second: Color = Color(0.16, 0.12, 0.2)
@export var skin: Color = Color(0.93, 0.74, 0.6)
@export var accent: Color = Color(1.0, 0.8, 0.3)
@export var hair: Color = Color(0.15, 0.1, 0.12)

var parts: Dictionary = {}
static var _outline: Shader = null


func build() -> Dictionary:
	if parts.has("hips"):
		(parts["hips"] as Node).queue_free()
	parts.clear()
	var hips := _joint("hips", self, Vector3(0, 1.06, 0))
	_box(hips, Vector3(0.38, 0.24, 0.24), Vector3(0, 0.0, 0), second)
	_box(hips, Vector3(0.4, 0.06, 0.26), Vector3(0, 0.1, 0), accent)  # belt
	var torso := _joint("torso", hips, Vector3(0, 0.12, 0))
	_box(torso, Vector3(0.5, 0.52, 0.28), Vector3(0, 0.27, 0), main)
	_box(torso, Vector3(0.18, 0.4, 0.02), Vector3(0, 0.3, -0.145), second)  # shirt front
	_box(torso, Vector3(0.56, 0.1, 0.3), Vector3(0, 0.52, 0), main.darkened(0.15))  # shoulder line
	var head := _joint("head", torso, Vector3(0, 0.58, 0))
	_box(head, Vector3(0.12, 0.1, 0.12), Vector3(0, 0.03, 0), skin)  # neck
	_box(head, Vector3(0.25, 0.28, 0.26), Vector3(0, 0.2, 0), skin)
	_box(head, Vector3(0.27, 0.1, 0.28), Vector3(0, 0.33, 0.01), hair)
	_box(head, Vector3(0.27, 0.16, 0.06), Vector3(0, 0.25, 0.13), hair)
	_box(head, Vector3(0.18, 0.03, 0.02), Vector3(0, 0.22, -0.13), INK)  # brow band (eyes)
	for side: String in ["l", "r"]:
		var sx: float = -1.0 if side == "l" else 1.0
		var arm := _joint("arm_" + side, torso, Vector3(0.31 * sx, 0.5, 0))
		_box(arm, Vector3(0.15, 0.38, 0.15), Vector3(0, -0.18, 0), main)
		var fore := _joint("forearm_" + side, arm, Vector3(0, -0.37, 0))
		_box(fore, Vector3(0.13, 0.3, 0.13), Vector3(0, -0.14, 0), main)
		_box(fore, Vector3(0.145, 0.05, 0.145), Vector3(0, -0.27, 0), accent)  # cuff
		var hand := _joint("hand_" + side, fore, Vector3(0, -0.3, 0))
		var open := _box(hand, Vector3(0.1, 0.17, 0.07), Vector3(0, -0.08, 0), skin)
		open.name = "Mesh"
		var fist := _box(hand, Vector3(0.13, 0.13, 0.13), Vector3(0, -0.07, -0.01), skin)
		fist.name = "Fist"
		fist.visible = false
		var leg := _joint("leg_" + side, hips, Vector3(0.11 * sx, -0.04, 0))
		_box(leg, Vector3(0.18, 0.46, 0.19), Vector3(0, -0.22, 0), second)
		var shin := _joint("shin_" + side, leg, Vector3(0, -0.45, 0))
		_box(shin, Vector3(0.15, 0.48, 0.16), Vector3(0, -0.24, 0), second)
		var foot := _joint("foot_" + side, shin, Vector3(0, -0.49, 0))
		_box(foot, Vector3(0.14, 0.09, 0.28), Vector3(0, -0.035, -0.06), INK.lightened(0.15))
	return parts


func _joint(key: String, parent: Node3D, at: Vector3) -> Node3D:
	var n := Node3D.new()
	n.name = key
	n.position = at
	parent.add_child(n)
	parts[key] = n
	return n


func _box(parent: Node3D, size: Vector3, at: Vector3, color: Color) -> MeshInstance3D:
	var m := MeshInstance3D.new()
	var b := BoxMesh.new()
	b.size = size
	m.mesh = b
	var mat := StandardMaterial3D.new()
	mat.albedo_color = color
	mat.diffuse_mode = BaseMaterial3D.DIFFUSE_TOON
	mat.specular_mode = BaseMaterial3D.SPECULAR_TOON
	mat.roughness = 0.8
	if _outline == null:
		_outline = Shader.new()
		_outline.code = OUTLINE_SHADER
	var ol := ShaderMaterial.new()
	ol.shader = _outline
	mat.next_pass = ol
	m.material_override = mat
	m.position = at
	parent.add_child(m)
	return m
