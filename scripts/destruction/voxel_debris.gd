class_name VoxelDebris
extends MultiMeshInstance3D
## Cosmetic voxel chips thrown out of a hole (one draw call per cloud, no physics
## bodies). Each peer makes its own; they never affect gameplay.

var _pos: PackedVector3Array
var _vel: PackedVector3Array
var _spin: PackedVector3Array
var _rot: PackedVector3Array
var _size: PackedFloat32Array
var _age: float = 0.0
var _life: float = 4.0
var _floor: float = 0.0
var _rest := PackedByteArray()


## points/colors: where chips start and their colour. push: the hit's direction.
## look: the stone's own material (the map's voxel shader), so chips are lit exactly like
## the wall they came from; null falls back to a plain vertex-colour material.
func setup(points: PackedVector3Array, colors: PackedColorArray, push: Vector3, floor_y: float, t: VoxelDestructionTuning, seed: int, look: Material = null) -> void:
	_life = t.debris_life
	_floor = floor_y
	var n: int = points.size()
	var mm := MultiMesh.new()
	mm.transform_format = MultiMesh.TRANSFORM_3D
	mm.use_colors = true
	var cube := BoxMesh.new()
	cube.size = Vector3.ONE
	mm.mesh = cube
	mm.instance_count = n
	multimesh = mm
	if look:
		material_override = look
	else:
		var mat := StandardMaterial3D.new()
		mat.vertex_color_use_as_albedo = true
		mat.roughness = 0.9
		material_override = mat
	cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	var rng := RandomNumberGenerator.new()
	rng.seed = seed
	var centre := Vector3.ZERO
	for p: Vector3 in points:
		centre += p
	centre /= maxf(n, 1)
	var away := push.normalized() if push.length() > 0.01 else Vector3.ZERO
	_pos = points.duplicate()
	_vel.resize(n)
	_spin.resize(n)
	_rot.resize(n)
	_size.resize(n)
	_rest.resize(n)
	for i: int in n:
		var out: Vector3 = (points[i] - centre)
		out = out.normalized() if out.length() > 0.001 else Vector3.UP
		var dir: Vector3 = out * 0.8 + away * 0.9 + Vector3(0, rng.randf_range(0.1, 0.8), 0)
		_vel[i] = dir.normalized() * t.debris_speed * rng.randf_range(0.25, 1.0)
		_spin[i] = Vector3(rng.randf_range(-12, 12), rng.randf_range(-12, 12), rng.randf_range(-12, 12))
		_size[i] = rng.randf_range(t.debris_size_min, t.debris_size_max)
		var shade: float = rng.randf_range(0.7, 1.05)
		var c: Color = colors[i]
		mm.set_instance_color(i, Color(c.r * shade, c.g * shade, c.b * shade))
	_process(0.0)


func _process(delta: float) -> void:
	_age += delta
	if _age > _life:
		queue_free()
		return
	var fade: float = clampf((_life - _age) / 0.8, 0.0, 1.0)
	for i: int in _pos.size():
		var p: Vector3 = _pos[i]
		if not _rest[i]:
			var v: Vector3 = _vel[i]
			v.y -= 14.0 * delta
			p += v * delta
			var half: float = _size[i] * 0.5
			if p.y < _floor + half:
				p.y = _floor + half
				v = Vector3(v.x * 0.4, -v.y * 0.25, v.z * 0.4)
				_spin[i] *= 0.4
				if v.length() < 0.3:
					_rest[i] = 1
			_vel[i] = v
			_pos[i] = p
			_rot[i] += _spin[i] * delta
		var b := Basis.from_euler(_rot[i]).scaled(Vector3.ONE * _size[i] * fade)
		multimesh.set_instance_transform(i, Transform3D(b, p))
