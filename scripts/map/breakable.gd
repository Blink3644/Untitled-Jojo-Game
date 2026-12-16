class_name Breakable
extends Node3D
## A breakable map piece made of chunks (boxes). The host decides what breaks
## (damage_sphere) and tells every peer which chunk ids broke; every peer then runs
## apply_breaks with the same ids and gets the same result, because everything after
## that is worked out from the chunk layout alone:
##  - broken chunks vanish and throw cosmetic debris (local only, never synced),
##  - chunks that lost their support fall: a piece still held on one side swings down
##    on a hinge, a piece held on two sides cracks in the middle and folds into a V,
##    a piece with nothing holding it drops and, if it is tall, topples over,
##  - fallen pieces stay as rubble you can stand on.
## Support: anchors stand on the ground or are built into walls. A chunk resting on a
## supported chunk is supported. A chunk only held from the side stays up for
## tuning.max_span chunks (0 = nothing hangs off its neighbours).

signal broke(ids: PackedInt32Array)

const DEFAULT_TUNING: DestructionTuning = preload("res://data/destruction_tuning.tres")

@export var tuning: DestructionTuning = DEFAULT_TUNING
## Local height of the floor that falling pieces land on.
@export var floor_y: float = 0.0

var _defs: Array[Dictionary] = []      # {box: AABB, key, anchor, group, hp_scale}
var _chunks: Array[Dictionary] = []    # runtime: def fields + hp, alive, falling, node
var _neighbours: Array[PackedInt32Array] = []
var _materials: Dictionary = {}
var _broken: PackedInt32Array = []
var _falls: Array[Dictionary] = []
var _debris: Array[Node3D] = []
var _built: bool = false
## How many chunks the last damage_sphere call reached (broken or not).
var last_hit_count: int = 0


## Material for a chunk key (MapKit materials work as is).
func set_material(key: StringName, m: Material) -> void:
	_materials[key] = m


## Adds one chunk. box is in this node's local space. Chunks only fall together with
## chunks of the same group (a column and the slab it holds are separate pieces).
func add_chunk(box: AABB, key: StringName, anchor: bool = false, group: StringName = &"", hp_scale: float = 1.0) -> int:
	_defs.append({"box": box, "key": key, "anchor": anchor, "group": group, "hp_scale": hp_scale})
	return _defs.size() - 1


## Splits a box into cells.x * cells.y * cells.z chunks. anchor_row: chunks in this
## y row (0 = bottom) are anchors, -1 for none. anchor_ends_axis: 0/2 anchors the
## first and last chunks along x/z, -1 for none.
func add_grid(box: AABB, cells: Vector3i, key: StringName, group: StringName, anchor_row: int = -1, anchor_ends_axis: int = -1, hp_scale: float = 1.0) -> void:
	var step := box.size / Vector3(cells)
	for ix: int in cells.x:
		for iy: int in cells.y:
			for iz: int in cells.z:
				var pos := box.position + step * Vector3(ix, iy, iz)
				var anchor: bool = iy == anchor_row
				if anchor_ends_axis == 0:
					anchor = anchor or ix == 0 or ix == cells.x - 1
				elif anchor_ends_axis == 2:
					anchor = anchor or iz == 0 or iz == cells.z - 1
				add_chunk(AABB(pos, step), key, anchor, group, hp_scale)


## Creates the chunk nodes. Call once after adding chunks, and again to repair.
func build() -> void:
	_clear()
	_chunks.clear()
	for d: Dictionary in _defs:
		var c: Dictionary = d.duplicate()
		c["hp"] = tuning.chunk_hp * float(d["hp_scale"])
		c["alive"] = true
		c["falling"] = false
		c["node"] = _make_chunk_node(d["box"], d["key"])
		_chunks.append(c)
	_neighbours.clear()
	for i: int in _chunks.size():
		var list := PackedInt32Array()
		for j: int in _chunks.size():
			if i != j and _touching(_chunks[i]["box"], _chunks[j]["box"]):
				list.append(j)
		_neighbours.append(list)
	_broken.clear()
	_built = true


## Puts the piece back as new (between rounds).
func repair() -> void:
	build()


func chunk_count() -> int:
	return _chunks.size()


## Where a chunk is now (local space): moves when it falls and lands.
func chunk_box(id: int) -> AABB:
	return _chunks[id]["box"]


func broken_ids() -> PackedInt32Array:
	return _broken


func is_alive(id: int) -> bool:
	return id >= 0 and id < _chunks.size() and bool(_chunks[id]["alive"])


## Host: damages every standing chunk within radius of a world point and returns the
## ids that broke (sorted). Does not change anything visible: send the ids to every
## peer (and yourself) through apply_breaks.
func damage_sphere(world_center: Vector3, radius: float, amount: float) -> PackedInt32Array:
	var out := PackedInt32Array()
	last_hit_count = 0
	var c := to_local(world_center)
	for i: int in _chunks.size():
		var ch: Dictionary = _chunks[i]
		if not ch["alive"] or ch["falling"]:
			continue
		var box: AABB = ch["box"]
		var nearest := c.clamp(box.position, box.end)
		var dist: float = nearest.distance_to(c)
		if dist > radius:
			continue
		last_hit_count += 1
		ch["hp"] = float(ch["hp"]) - amount * lerpf(1.0, 0.5, dist / maxf(radius, 0.001))
		if float(ch["hp"]) <= 0.0:
			out.append(i)
	out.sort()
	return out


## Every peer: these chunks broke. push = horizontal direction the blow came from
## (tall falling pieces topple that way). quiet = jump straight to the end result
## with no debris (late joiners catching up).
func apply_breaks(ids: PackedInt32Array, push: Vector3 = Vector3.ZERO, quiet: bool = false) -> void:
	if not _built:
		build()
	var removed := PackedInt32Array()
	for id: int in ids:
		if not is_alive(id):
			continue
		var ch: Dictionary = _chunks[id]
		ch["alive"] = false
		_broken.append(id)
		removed.append(id)
		if not quiet:
			_spawn_debris(ch["box"], ch["key"], push)
		(ch["node"] as Node3D).queue_free()
		ch["node"] = null
	if removed.is_empty():
		return
	_settle(push, quiet)
	broke.emit(removed)


# ---------------------------------------------------------------- support

func _settle(push: Vector3, quiet: bool) -> void:
	var span := _support_spans()
	var loose: Array[int] = []
	for i: int in _chunks.size():
		var ch: Dictionary = _chunks[i]
		if ch["alive"] and not ch["falling"] and span[i] < 0:
			loose.append(i)
	if loose.is_empty():
		return
	for island: Array[int] in _islands(loose):
		for i: int in island:
			_chunks[i]["falling"] = true
		_start_fall(island, push, quiet)


## For every chunk, how many sideways steps it is from something standing on the
## ground (-1 = not held up at all).
func _support_spans() -> PackedInt32Array:
	var span := PackedInt32Array()
	span.resize(_chunks.size())
	span.fill(-1)
	var queue: Array[int] = []
	for i: int in _chunks.size():
		var ch: Dictionary = _chunks[i]
		if ch["alive"] and not ch["falling"] and ch["anchor"]:
			span[i] = 0
			queue.append(i)
	# Relax until stable; chunk counts are small (tens), so this is cheap.
	var guard: int = 0
	while not queue.is_empty() and guard < 100000:
		guard += 1
		var a: int = queue.pop_front()
		var ba: AABB = _chunks[a]["box"]
		for b: int in _neighbours[a]:
			var cb: Dictionary = _chunks[b]
			if not cb["alive"] or cb["falling"]:
				continue
			var bb: AABB = cb["box"]
			var s: int
			if bb.position.y >= ba.end.y - 0.01:
				s = 0                       # b rests on a
			elif bb.end.y <= ba.position.y + 0.01:
				continue                    # b is under a: hanging doesn't hold
			else:
				s = span[a] + 1             # side by side
				if s > tuning.max_span:
					continue
			if span[b] < 0 or s < span[b]:
				span[b] = s
				queue.append(b)
	return span


## Connected groups among the loose chunks (same group tag only), each sorted.
func _islands(loose: Array[int]) -> Array:
	var left := {}
	for i: int in loose:
		left[i] = true
	var out: Array = []
	for start: int in loose:
		if not left.has(start):
			continue
		var island: Array[int] = []
		var stack: Array[int] = [start]
		left.erase(start)
		while not stack.is_empty():
			var i: int = stack.pop_back()
			island.append(i)
			for j: int in _neighbours[i]:
				if left.has(j) and _chunks[j]["group"] == _chunks[i]["group"]:
					left.erase(j)
					stack.append(j)
		island.sort()
		out.append(island)
	return out


# ---------------------------------------------------------------- falling

func _start_fall(island: Array[int], push: Vector3, quiet: bool) -> void:
	var bounds := _bounds(island)
	# Standing chunks touching the island from the side: what it hangs from.
	var holds: Array[Vector3] = []
	for i: int in island:
		var bi: AABB = _chunks[i]["box"]
		for j: int in _neighbours[i]:
			var cj: Dictionary = _chunks[j]
			if not cj["alive"] or cj["falling"] or island.has(j):
				continue
			var bj: AABB = cj["box"]
			if bj.end.y <= bi.position.y + 0.01 or bj.position.y >= bi.end.y - 0.01:
				continue
			holds.append(_contact_point(bi, bj))
	if holds.is_empty():
		_fall_drop(island, bounds, push, quiet)
		return
	# Held from two opposite sides: crack along the middle and fold into a V.
	var centre := bounds.get_center()
	var d0 := _flat(holds[0] - centre)
	for h: Vector3 in holds:
		var d := _flat(h - centre)
		if d.length() > 0.01 and d0.length() > 0.01 and d.normalized().dot(d0.normalized()) < -0.5:
			var axis := d0.normalized()
			var a: Array[int] = []
			var b: Array[int] = []
			for i: int in island:
				var p: Vector3 = (_chunks[i]["box"] as AABB).get_center()
				if (p - centre).dot(axis) >= 0.0:
					a.append(i)
				else:
					b.append(i)
			if not a.is_empty() and not b.is_empty():
				_fall_hinge(a, _bounds(a), holds, quiet)
				_fall_hinge(b, _bounds(b), holds, quiet)
				return
	_fall_hinge(island, bounds, holds, quiet)


## Swing down around the edge it hangs from, until its far end reaches the floor.
func _fall_hinge(part: Array[int], bounds: AABB, holds: Array[Vector3], quiet: bool) -> void:
	var centre := bounds.get_center()
	# The nearest hold on this part's side.
	var best := holds[0]
	for h: Vector3 in holds:
		if _flat(h - centre).length() < _flat(best - centre).length():
			best = h
	var d := _flat(centre - best)
	if d.length() < 0.01:
		_fall_drop(part, bounds, Vector3.ZERO, quiet)
		return
	d = d.normalized()
	# Pivot on the bottom edge of the part, at the side facing the hold.
	var near_extent: float = INF
	var far_extent: float = 0.0
	for corner: Vector3 in _corners(bounds):
		var along: float = (corner - best).dot(d)
		near_extent = minf(near_extent, along)
		far_extent = maxf(far_extent, along)
	var pivot := best + d * near_extent
	pivot.y = bounds.position.y
	var length: float = maxf(far_extent - near_extent, 0.1)
	var height: float = pivot.y - floor_y
	var max_angle: float = minf(asin(clampf(height / length, 0.0, 1.0)), 1.35)
	var axis := Vector3.UP.cross(d).normalized()
	_falls.append({"part": part, "kind": "hinge", "pivot": pivot, "axis": axis, "max": max_angle,
		"t": 0.0, "done": false})
	_freeze_collision(part, true)
	if quiet:
		_finish_fall(_falls.back(), true)


## Nothing holds it: drop onto whatever stands below (or the floor), then topple if tall.
func _fall_drop(part: Array[int], bounds: AABB, push: Vector3, quiet: bool) -> void:
	var drop: float = INF
	for i: int in part:
		var b: AABB = _chunks[i]["box"]
		var land: float = floor_y
		for j: int in _chunks.size():
			var cj: Dictionary = _chunks[j]
			if not cj["alive"] or cj["falling"] or part.has(j):
				continue
			var bj: AABB = cj["box"]
			if bj.end.y <= b.position.y + 0.01 and _overlap_xz(b, bj):
				land = maxf(land, bj.end.y)
		drop = minf(drop, b.position.y - land)
	drop = maxf(drop, 0.0)
	var topple_dir := _flat(push)
	if topple_dir.length() < 0.01:
		topple_dir = Vector3(1, 0, 0)
	topple_dir = topple_dir.normalized()
	var tall: bool = bounds.size.y > maxf(bounds.size.x, bounds.size.z) * 1.8
	var pivot := Vector3.ZERO
	var axis := Vector3.ZERO
	if tall:
		# Pivot on the bottom edge on the far side, after the drop.
		var far: float = -INF
		for corner: Vector3 in _corners(bounds):
			far = maxf(far, corner.dot(topple_dir))
		var c := bounds.get_center()
		pivot = c + topple_dir * (far - c.dot(topple_dir))
		pivot.y = bounds.position.y - drop
		axis = Vector3.UP.cross(topple_dir).normalized()
	_falls.append({"part": part, "kind": "drop", "drop": drop, "tall": tall, "pivot": pivot, "axis": axis,
		"max": PI * 0.5 - 0.08, "t": 0.0, "done": false})
	_freeze_collision(part, true)
	if quiet:
		_finish_fall(_falls.back(), true)


func _process(delta: float) -> void:
	for f: Dictionary in _falls:
		if f["done"]:
			continue
		f["t"] = float(f["t"]) + delta
		var xf := _fall_transform(f)
		_place(f["part"], xf)
		if _fall_finished(f):
			_finish_fall(f, false)
	var still: Array[Dictionary] = []
	for f: Dictionary in _falls:
		if not f["done"]:
			still.append(f)
	_falls = still


func _fall_transform(f: Dictionary) -> Transform3D:
	var t: float = f["t"]
	if f["kind"] == "hinge":
		var angle: float = minf(0.5 * tuning.hinge_accel * t * t, f["max"])
		return _rotate_about(f["pivot"], f["axis"], angle)
	var p := _drop_phases(f)
	var y: float = -minf(0.5 * tuning.gravity * t * t, f["drop"])
	var xf := Transform3D(Basis(), Vector3(0, y, 0))
	if f["tall"] and t > p.x:
		var tt: float = t - p.x
		var angle: float = minf(0.5 * _topple_accel() * tt * tt, f["max"])
		xf = _rotate_about(f["pivot"], f["axis"], angle) * xf
		# Lying on its side on top of the stump: slide off onto the floor.
		if t > p.y:
			var t3: float = t - p.y
			var drop2: float = maxf((f["pivot"] as Vector3).y - floor_y, 0.0)
			xf = Transform3D(Basis(), Vector3(0, -minf(0.5 * tuning.gravity * t3 * t3, drop2), 0)) * xf
	return xf


## Drop: [time the straight drop ends, time the topple ends, time everything ends].
func _drop_phases(f: Dictionary) -> Vector3:
	var fall_t: float = sqrt(2.0 * float(f["drop"]) / tuning.gravity)
	if not f["tall"]:
		return Vector3(fall_t, fall_t, fall_t)
	var topple_t: float = fall_t + sqrt(2.0 * float(f["max"]) / _topple_accel())
	var drop2: float = maxf((f["pivot"] as Vector3).y - floor_y, 0.0)
	return Vector3(fall_t, topple_t, topple_t + sqrt(2.0 * drop2 / tuning.gravity))


func _topple_accel() -> float:
	return tuning.hinge_accel * 0.6


func _fall_finished(f: Dictionary) -> bool:
	var t: float = f["t"]
	if f["kind"] == "hinge":
		return 0.5 * tuning.hinge_accel * t * t >= float(f["max"])
	return t >= _drop_phases(f).z


func _finish_fall(f: Dictionary, quiet: bool) -> void:
	f["t"] = 1000.0
	_place(f["part"], _fall_transform(f))
	f["done"] = true
	_freeze_collision(f["part"], false)
	for i: int in f["part"]:
		_chunks[i]["falling"] = false
		_chunks[i]["anchor"] = true   # rubble rests on the floor now
		# Rubble keeps its new place for later support checks.
		var node: Node3D = _chunks[i]["node"]
		if node:
			_chunks[i]["box"] = _world_box(node)
	if not quiet:
		var b := _bounds(f["part"])
		var low := AABB(Vector3(b.position.x, b.position.y, b.position.z), Vector3(b.size.x, minf(b.size.y, 0.4), b.size.z))
		_spawn_debris(low, _chunks[f["part"][0]]["key"], Vector3.ZERO, 0.6)
		_spawn_dust(b)
	# Moved chunks have new neighbours.
	_rebuild_neighbours()


func _place(part: Array, xf: Transform3D) -> void:
	for i: int in part:
		var node: Node3D = _chunks[i]["node"]
		if node:
			node.transform = xf * Transform3D(Basis(), (_defs[i]["box"] as AABB).get_center())


func _rotate_about(pivot: Vector3, axis: Vector3, angle: float) -> Transform3D:
	return Transform3D(Basis(), pivot) * Transform3D(Basis(axis, angle), Vector3.ZERO) * Transform3D(Basis(), -pivot)


func _freeze_collision(part: Array, frozen: bool) -> void:
	for i: int in part:
		var body := _chunks[i]["node"] as StaticBody3D
		if body:
			body.collision_layer = 0 if frozen else 1


# ---------------------------------------------------------------- effects

func _spawn_debris(box: AABB, key: StringName, push: Vector3, amount_scale: float = 1.0) -> void:
	var cloud := DebrisCloud.new()
	cloud.setup(box, _base_color(key), tuning, push, floor_y, amount_scale)
	add_child(cloud)


func _spawn_dust(box: AABB) -> void:
	var dust := FogVolume.new()
	dust.size = Vector3(box.size.x + 2.0, 1.6, box.size.z + 2.0)
	dust.position = Vector3(box.get_center().x, floor_y + 0.6, box.get_center().z)
	var fm := FogMaterial.new()
	fm.density = 0.8
	fm.albedo = Color(0.55, 0.48, 0.4)
	fm.edge_fade = 0.6
	dust.material = fm
	add_child(dust)
	var tw := dust.create_tween()
	tw.tween_property(fm, "density", 0.0, 3.0).set_ease(Tween.EASE_IN)
	tw.tween_callback(dust.queue_free)


func _base_color(key: StringName) -> Color:
	var m: Material = _materials.get(key)
	if m is ShaderMaterial:
		var c: Variant = (m as ShaderMaterial).get_shader_parameter("color_a")
		if c is Color:
			return c
	return Color(0.5, 0.45, 0.4)


# ---------------------------------------------------------------- helpers

func _make_chunk_node(box: AABB, key: StringName) -> StaticBody3D:
	var body := StaticBody3D.new()
	body.position = box.get_center()
	var mi := MeshInstance3D.new()
	var mesh := BoxMesh.new()
	mesh.size = box.size
	mi.mesh = mesh
	var m: Material = _materials.get(key)
	if m:
		mi.material_override = m
	body.add_child(mi)
	var cs := CollisionShape3D.new()
	var shape := BoxShape3D.new()
	shape.size = box.size
	cs.shape = shape
	body.add_child(cs)
	add_child(body)
	return body


func _clear() -> void:
	for ch: Dictionary in _chunks:
		var n: Node = ch.get("node")
		if is_instance_valid(n):
			n.queue_free()
	for c: Node in get_children():
		if c is DebrisCloud or c is FogVolume:
			c.queue_free()
	_falls.clear()


func _rebuild_neighbours() -> void:
	for i: int in _chunks.size():
		var list := PackedInt32Array()
		for j: int in _chunks.size():
			if i != j and _chunks[i]["alive"] and _chunks[j]["alive"] and _touching(_chunks[i]["box"], _chunks[j]["box"]):
				list.append(j)
		_neighbours[i] = list


## Axis-aligned box around a chunk node after it moved (rubble is close enough to boxes).
func _world_box(node: Node3D) -> AABB:
	var mi := node.get_child(0) as MeshInstance3D
	return node.transform * mi.get_aabb()


static func _touching(a: AABB, b: AABB) -> bool:
	var eps: float = 0.02
	var gaps: int = 0
	for axis: int in 3:
		var lo: float = maxf(a.position[axis], b.position[axis])
		var hi: float = minf(a.end[axis], b.end[axis])
		if hi < lo - eps:
			return false
		if hi < lo + eps:
			gaps += 1
	return gaps == 1


static func _overlap_xz(a: AABB, b: AABB) -> bool:
	return a.position.x < b.end.x - 0.01 and b.position.x < a.end.x - 0.01 and a.position.z < b.end.z - 0.01 and b.position.z < a.end.z - 0.01


static func _contact_point(a: AABB, b: AABB) -> Vector3:
	var lo := a.position.max(b.position)
	var hi := a.end.min(b.end)
	return (lo + hi) * 0.5


static func _flat(v: Vector3) -> Vector3:
	return Vector3(v.x, 0, v.z)


static func _corners(b: AABB) -> Array[Vector3]:
	var out: Array[Vector3] = []
	for i: int in 8:
		out.append(b.get_endpoint(i))
	return out


func _bounds(part: Array) -> AABB:
	var b: AABB = _chunks[part[0]]["box"]
	for i: int in part:
		b = b.merge(_chunks[i]["box"])
	return b


## Cosmetic debris: one MultiMesh of small cubes thrown out of a broken chunk, falling,
## bouncing on the floor and shrinking away. Each PC makes its own; never synced.
class DebrisCloud extends MultiMeshInstance3D:
	var _pos: PackedVector3Array
	var _vel: PackedVector3Array
	var _spin: PackedVector3Array
	var _rot: PackedVector3Array
	var _size: PackedFloat32Array
	var _age: float = 0.0
	var _life: float = 4.0
	var _floor: float = 0.0

	func setup(box: AABB, color: Color, t: DestructionTuning, push: Vector3, floor_y: float, amount_scale: float) -> void:
		_life = t.debris_life
		_floor = floor_y
		var n: int = maxi(4, int(t.debris_per_chunk * amount_scale))
		var mm := MultiMesh.new()
		mm.transform_format = MultiMesh.TRANSFORM_3D
		mm.use_colors = true
		var cube := BoxMesh.new()
		cube.size = Vector3.ONE
		mm.mesh = cube
		mm.instance_count = n
		multimesh = mm
		var mat := StandardMaterial3D.new()
		mat.vertex_color_use_as_albedo = true
		mat.roughness = 0.9
		material_override = mat
		cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		var rng := RandomNumberGenerator.new()
		var away := Vector3(push.x, 0, push.z)
		if away.length() > 0.01:
			away = away.normalized()
		_pos.resize(n)
		_vel.resize(n)
		_spin.resize(n)
		_rot.resize(n)
		_size.resize(n)
		for i: int in n:
			_pos[i] = box.position + box.size * Vector3(rng.randf(), rng.randf(), rng.randf())
			var dir := (_pos[i] - box.get_center()).normalized() + away * 0.8 + Vector3(0, rng.randf_range(0.2, 0.9), 0)
			_vel[i] = dir.normalized() * t.debris_speed * rng.randf_range(0.3, 1.0)
			_spin[i] = Vector3(rng.randf_range(-9, 9), rng.randf_range(-9, 9), rng.randf_range(-9, 9))
			_size[i] = rng.randf_range(t.debris_size_min, t.debris_size_max)
			var shade: float = rng.randf_range(0.75, 1.1)
			mm.set_instance_color(i, Color(color.r * shade, color.g * shade, color.b * shade))

	func _process(delta: float) -> void:
		_age += delta
		if _age > _life:
			queue_free()
			return
		var fade: float = clampf((_life - _age) / 0.8, 0.0, 1.0)
		for i: int in _pos.size():
			var v := _vel[i]
			v.y -= 14.0 * delta
			var p := _pos[i] + v * delta
			var half: float = _size[i] * 0.5
			if p.y < _floor + half:
				p.y = _floor + half
				v = Vector3(v.x * 0.45, -v.y * 0.3, v.z * 0.45)
				_spin[i] *= 0.5
			_vel[i] = v
			_pos[i] = p
			_rot[i] += _spin[i] * delta
			var b := Basis.from_euler(_rot[i]).scaled(Vector3.ONE * _size[i] * fade)
			multimesh.set_instance_transform(i, Transform3D(b, p))
