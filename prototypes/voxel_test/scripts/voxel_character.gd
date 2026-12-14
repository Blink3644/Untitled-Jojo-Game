class_name VoxelCharacter
extends Node3D
## A fine-voxel humanoid animated by moving rigid parts. Code-driven poses keep the prototype
## small; the real game would key these in an AnimationPlayer, at the same runtime cost.

enum Anim { IDLE, WALK, POSE, BARRAGE }

const AFTERIMAGES: int = 6

var anim: Anim = Anim.IDLE
var move_speed: float = 0.0
var barrage_rate: float = 14.0

var _parts: Dictionary = {}        # StringName -> MeshInstance3D
var _ghost_arms: Array[MeshInstance3D] = []
var _t: float = 0.0
var _anim_t: float = 0.0


func setup(meshes: Dictionary, tint: Color = Color.WHITE) -> void:
	for part: StringName in VoxelModel.PART_NAMES:
		var mi := MeshInstance3D.new()
		mi.name = String(part)
		mi.mesh = meshes[part]
		mi.transform = VoxelModel.rest_transform(part)
		add_child(mi)
		_parts[part] = mi
	if tint != Color.WHITE:
		var mat := GreedyMesher.make_material()
		mat.albedo_color = tint
		for mi: MeshInstance3D in _parts.values():
			mi.material_override = mat
	var ghost_mat := GreedyMesher.make_material()
	ghost_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	ghost_mat.albedo_color = Color(1, 1, 1, 0.35)
	ghost_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	for i: int in AFTERIMAGES:
		var g := MeshInstance3D.new()
		g.mesh = meshes[&"arm_r" if i % 2 == 0 else &"arm_l"]
		g.material_override = ghost_mat
		g.visible = false
		add_child(g)
		_ghost_arms.push_back(g)


func play(new_anim: Anim) -> void:
	if new_anim != anim:
		anim = new_anim
		_anim_t = 0.0


func _process(delta: float) -> void:
	_t += delta
	_anim_t += delta
	var show_ghosts: bool = anim == Anim.BARRAGE
	for g: MeshInstance3D in _ghost_arms:
		g.visible = show_ghosts
	match anim:
		Anim.IDLE, Anim.WALK:
			_pose_walk()
		Anim.POSE:
			_pose_menacing()
		Anim.BARRAGE:
			_pose_barrage()


func _set_part(part: StringName, rot: Vector3, offset: Vector3 = Vector3.ZERO) -> void:
	var rest: Transform3D = VoxelModel.rest_transform(part)
	(_parts[part] as MeshInstance3D).transform = Transform3D(Basis.from_euler(rot), rest.origin + offset)


func _pose_walk() -> void:
	var amount: float = clampf(move_speed / 4.0, 0.0, 1.0)
	var s: float = sin(_t * (4.0 + 6.0 * amount)) * 0.8 * amount
	var breathe: float = sin(_t * 2.0) * 0.02
	_set_part(&"torso", Vector3(0.1 * amount, 0, 0), Vector3(0, breathe, 0))
	_set_part(&"head", Vector3.ZERO, Vector3(0, breathe, 0))
	_set_part(&"leg_l", Vector3(s, 0, 0))
	_set_part(&"leg_r", Vector3(-s, 0, 0))
	_set_part(&"arm_l", Vector3(-s * 0.8, 0, -0.08))
	_set_part(&"arm_r", Vector3(s * 0.8, 0, 0.08))


## A twisted, pointing pose that eases in over 0.3 s.
func _pose_menacing() -> void:
	var k: float = smoothstep(0.0, 0.3, _anim_t)
	var sway: float = sin(_t * 1.5) * 0.03
	_set_part(&"torso", Vector3(-0.15, 0.6, 0.12 + sway) * k)
	_set_part(&"head", Vector3(0.25, -0.5, -0.2) * k, Vector3(0.05, -0.02, 0) * k)
	_set_part(&"arm_r", Vector3(-1.4, 0.3, 0.5) * k, Vector3(0.05, 0.05, 0.08) * k)
	_set_part(&"arm_l", Vector3(-2.6, -0.2, -0.3) * k, Vector3(0.0, 0.06, 0.0) * k)
	_set_part(&"leg_l", Vector3(0.25, 0, -0.25) * k)
	_set_part(&"leg_r", Vector3(-0.35, 0, 0.18) * k)


## Alternating straight punches with afterimage arms fanned around the real ones.
func _pose_barrage() -> void:
	var phase: float = _anim_t * barrage_rate * PI
	var l: float = absf(sin(phase))
	var r: float = absf(cos(phase))
	_set_part(&"torso", Vector3(0.12, sin(phase) * 0.12, 0))
	_set_part(&"head", Vector3(0.05, 0, 0))
	_set_part(&"leg_l", Vector3(0.35, 0, -0.1))
	_set_part(&"leg_r", Vector3(-0.3, 0, 0.1))
	_set_part(&"arm_l", Vector3(-PI * 0.5 * (0.6 + 0.4 * l), 0, 0), Vector3(0, 0, 0.25 * l))
	_set_part(&"arm_r", Vector3(-PI * 0.5 * (0.6 + 0.4 * r), 0, 0), Vector3(0, 0, 0.25 * r))
	for i: int in _ghost_arms.size():
		var side: float = -1.0 if i % 2 == 1 else 1.0
		var ph: float = phase + float(i) * 1.3
		var reach: float = absf(sin(ph))
		var spread := Vector3(side * (0.15 + 0.08 * float(i / 2)), 0.58 + VoxelModel.HIP_HEIGHT + 0.1 * sin(ph * 0.7), 0.15 + 0.35 * reach)
		var basis := Basis.from_euler(Vector3(-PI * 0.5, side * 0.15 * float(i / 2), 0))
		_ghost_arms[i].transform = Transform3D(basis, spread)

