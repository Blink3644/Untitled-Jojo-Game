class_name MapKit
extends RefCounted
## Builds map geometry from code, piece by piece, so a level can be laid out, rendered
## and changed in seconds. Every box added under one material key is merged into a
## single mesh (one draw call per material), and collidable boxes get a box shape on one
## shared StaticBody3D. Boxes are snapped to the 5 cm voxel grid so the voxel shader's
## cells line up across pieces.
##
##   var kit := MapKit.new(self)
##   kit.material(&"stone", {"color_a": Color(...), "pattern": 2})
##   kit.box(&"stone", Vector3(0, 1, 0), Vector3(2, 2, 2))
##   kit.commit()

const CELL: float = 0.05
const VOXEL_SHADER: Shader = preload("res://scripts/map/voxel_surface.gdshader")

var root: Node3D
var body: StaticBody3D
var _tools: Dictionary = {}       # StringName -> SurfaceTool
var _materials: Dictionary = {}   # StringName -> Material
var _counts: Dictionary = {}      # StringName -> boxes added
## Every box added: [key, Transform3D, size]. Voxel destruction rebuilds map parts from it.
var boxes: Array = []
## Boxes whose centre falls in one of these regions are not drawn or collided here; they
## go to `excluded` instead, for a VoxelStructure to build as breakable voxels.
var exclude: Array[AABB] = []
var excluded: Array = []


func _init(parent: Node3D, collision_layer: int = 1) -> void:
	root = parent
	body = StaticBody3D.new()
	body.name = "Collision"
	body.collision_layer = collision_layer
	root.add_child(body)


## A voxel-surface material. params are voxel_surface.gdshader uniforms.
func material(key: StringName, params: Dictionary) -> ShaderMaterial:
	var m := ShaderMaterial.new()
	m.shader = VOXEL_SHADER
	m.set_shader_parameter("cell", CELL)
	for k: String in params:
		m.set_shader_parameter(k, params[k])
	_materials[key] = m
	return m


func get_material(key: StringName) -> Material:
	return _materials.get(key)


## Any other material (glass, flames) under a key.
func custom_material(key: StringName, m: Material) -> void:
	_materials[key] = m


## Adds a box. Axis-aligned boxes snap to the voxel grid; rotated ones keep their shape.
func box(key: StringName, center: Vector3, size: Vector3, collide: bool = true, basis: Basis = Basis()) -> void:
	if basis.is_equal_approx(Basis()):
		var lo := ((center - size * 0.5) / CELL).round() * CELL
		var hi := ((center + size * 0.5) / CELL).round() * CELL
		hi = hi.max(lo + Vector3.ONE * CELL)
		center = (lo + hi) * 0.5
		size = hi - lo
	var xf := Transform3D(basis, center)
	for r: AABB in exclude:
		if r.has_point(center):
			excluded.append([key, xf, size])
			return
	boxes.append([key, xf, size])
	_add_box_faces(key, xf, size)
	if collide:
		var cs := CollisionShape3D.new()
		var shape := BoxShape3D.new()
		shape.size = size
		cs.shape = shape
		cs.transform = xf
		body.add_child(cs)


## Box from two corners (any order).
func span(key: StringName, a: Vector3, b: Vector3, collide: bool = true) -> void:
	box(key, (a + b) * 0.5, (b - a).abs(), collide)


func _add_box_faces(key: StringName, xf: Transform3D, size: Vector3) -> void:
	var st: SurfaceTool = _tools.get(key)
	if st == null:
		st = SurfaceTool.new()
		st.begin(Mesh.PRIMITIVE_TRIANGLES)
		_tools[key] = st
	_counts[key] = int(_counts.get(key, 0)) + 1
	var h := size * 0.5
	# Each face: normal, then two in-plane axes (u, v) so that u x v = normal.
	var faces: Array = [
		[Vector3.RIGHT, Vector3.BACK, Vector3.UP],
		[Vector3.LEFT, Vector3.UP, Vector3.BACK],
		[Vector3.UP, Vector3.BACK, Vector3.RIGHT],
		[Vector3.DOWN, Vector3.RIGHT, Vector3.BACK],
		[Vector3.BACK, Vector3.UP, Vector3.RIGHT],
		[Vector3.FORWARD, Vector3.RIGHT, Vector3.UP],
	]
	for f: Array in faces:
		var n: Vector3 = f[0]
		var u: Vector3 = f[1]
		var v: Vector3 = f[2]
		if u.cross(v).dot(n) < 0.0:
			v = -v
		var c := n * h
		var du := u * h
		var dv := v * h
		var p0 := xf * (c - du - dv)
		var p1 := xf * (c + du - dv)
		var p2 := xf * (c + du + dv)
		var p3 := xf * (c - du + dv)
		var wn := (xf.basis * n).normalized()
		# Godot front faces wind clockwise, seen from the front.
		for p: Vector3 in [p0, p2, p1, p0, p3, p2]:
			st.set_normal(wn)
			st.add_vertex(p)


## Turns everything added so far into one MeshInstance3D per material.
func commit() -> void:
	for key: StringName in _tools:
		var st: SurfaceTool = _tools[key]
		var mi := MeshInstance3D.new()
		mi.name = "Mesh_" + String(key)
		mi.mesh = st.commit()
		var m: Material = _materials.get(key)
		if m:
			mi.material_override = m
		root.add_child(mi)
	_tools.clear()


func box_count() -> int:
	var total: int = 0
	for k: StringName in _counts:
		total += int(_counts[k])
	return total


# ---------------------------------------------------------------- pieces

## A square column with a plinth and a capital. base = floor centre of the column.
func column(key: StringName, trim_key: StringName, base: Vector3, height: float, width: float) -> void:
	var plinth: float = 0.45
	var cap: float = 0.5
	box(trim_key, base + Vector3(0, plinth * 0.5, 0), Vector3(width + 0.3, plinth, width + 0.3))
	box(trim_key, base + Vector3(0, plinth + 0.08, 0), Vector3(width + 0.15, 0.15, width + 0.15))
	var shaft: float = height - plinth - cap
	box(key, base + Vector3(0, plinth + shaft * 0.5, 0), Vector3(width, shaft, width))
	# Fluting: shallow vertical ribs on each face.
	for s: float in [-0.25, 0.0, 0.25]:
		for axis: Vector3 in [Vector3(1, 0, 0), Vector3(0, 0, 1)]:
			for sign: float in [-1.0, 1.0]:
				var side := Vector3(axis.z, 0, axis.x) * s * width
				var out := axis * sign * (width * 0.5 + 0.025)
				var sz := Vector3(0.05, shaft - 0.3, 0.05)
				box(key, base + Vector3(0, plinth + shaft * 0.5, 0) + out + side, sz, false)
	box(trim_key, base + Vector3(0, height - cap + 0.12, 0), Vector3(width + 0.15, 0.25, width + 0.15))
	box(trim_key, base + Vector3(0, height - cap * 0.5 + 0.12, 0), Vector3(width + 0.4, 0.25, width + 0.4))


## A straight flight of steps. start = centre of the bottom edge of the first step at its
## floor level; dir = horizontal run direction.
func stairs(key: StringName, start: Vector3, dir: Vector3, width: float, steps: int, rise: float, tread: float, nosing_key: StringName = &"") -> void:
	dir = dir.normalized()
	for i: int in steps:
		var top: float = rise * (i + 1)
		var mid := start + dir * (tread * (i + 0.5))
		var size := Vector3(width, top, tread) if absf(dir.z) > 0.5 else Vector3(tread, top, width)
		box(key, mid + Vector3(0, top * 0.5, 0), size)
		if nosing_key != &"":
			var lip := mid - dir * (tread * 0.5 - 0.05) + Vector3(0, top - 0.025, 0)
			var lip_size := Vector3(width + 0.05, 0.05, 0.1) if absf(dir.z) > 0.5 else Vector3(0.1, 0.05, width + 0.05)
			box(nosing_key, lip, lip_size, false)


## A railing of posts and a top rail between two points at floor level a and b.
## The rail collides, so fighters can't fall off galleries or stairs.
func balustrade(key: StringName, a: Vector3, b: Vector3, height: float = 1.0, spacing: float = 0.3) -> void:
	var run := b - a
	var length := run.length()
	var dir := run / length
	var n: int = maxi(1, int(length / spacing))
	for i: int in n + 1:
		var p := a + run * (float(i) / n)
		var thick: float = 0.2 if (i % 8 == 0 or i == n) else 0.1
		box(key, p + Vector3(0, height * 0.5, 0), Vector3(thick, height, thick), false)
	var mid := (a + b) * 0.5
	if absf(run.y) < 0.01:
		var sz := Vector3(length + 0.2, 0.12, 0.22) if absf(dir.x) > 0.5 else Vector3(0.22, 0.12, length + 0.2)
		box(key, mid + Vector3(0, height, 0), sz, false)
		box(key, mid + Vector3(0, 0.06, 0), sz, false)
		var wall := Vector3(sz.x, height + 0.6, sz.z)
		_invisible_wall(mid + Vector3(0, wall.y * 0.5, 0), wall, Basis())
	else:
		var basis := Basis.looking_at(dir, Vector3.UP)
		box(key, mid + Vector3(0, height, 0), Vector3(0.22, 0.12, length + 0.1), false, basis)
		_invisible_wall(mid + Vector3(0, (height + 0.6) * 0.5, 0), Vector3(0.22, height + 0.6, length), basis)


func _invisible_wall(center: Vector3, size: Vector3, basis: Basis) -> void:
	for r: AABB in exclude:
		if r.has_point(center):
			return   # breakable railings get no invisible wall (it would outlive them)
	var cs := CollisionShape3D.new()
	var shape := BoxShape3D.new()
	shape.size = size
	cs.shape = shape
	cs.transform = Transform3D(basis, center)
	body.add_child(cs)


## Stepped (voxel) round arch filling a rectangle opening's top: the solid part of a wall
## above a semicircle. centre = middle of the arch's springing line, facing along normal.
func arch_fill(key: StringName, centre: Vector3, radius: float, thickness: float, normal: Vector3, step: float = 0.1) -> void:
	var along := Vector3(normal.z, 0, -normal.x).abs()
	var rows: int = int(ceil(radius / step))
	for r: int in rows:
		var y0: float = r * step
		var y1: float = y0 + step
		var y_mid: float = (y0 + y1) * 0.5
		var half_open: float = sqrt(maxf(radius * radius - y_mid * y_mid, 0.0))
		var solid: float = radius - half_open
		if solid < 0.01:
			continue
		for s: float in [-1.0, 1.0]:
			var c := centre + along * s * (radius - solid * 0.5) + Vector3(0, y_mid, 0)
			var size := along * solid + Vector3(0, step, 0) + normal.abs() * thickness
			box(key, c, size, false)
