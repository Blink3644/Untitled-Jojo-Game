class_name VoxelModel
extends RefCounted
## Procedural voxel humanoids built from rigid parts (head, torso, arms, legs).
##
## Each part is its own small voxel grid, greedy-meshed once and then only moved by transforms.
## That is how Teardown-style games animate voxel characters: no per-frame remeshing, so
## animation costs the same as any other rigid-part model.

enum Kind { HERO, ZOMBIE }
const PART_NAMES: Array[StringName] = [&"torso", &"head", &"arm_l", &"arm_r", &"leg_l", &"leg_r"]

## Part layout in metres: size, and the joint (pivot) position relative to the hips.
const LAYOUT := {
	&"torso": {"size": Vector3(0.44, 0.62, 0.26), "joint": Vector3(0, 0.0, 0), "pivot": Vector3(0.5, 0.0, 0.5)},
	&"head": {"size": Vector3(0.26, 0.28, 0.26), "joint": Vector3(0, 0.62, 0), "pivot": Vector3(0.5, 0.0, 0.5)},
	&"arm_l": {"size": Vector3(0.13, 0.62, 0.13), "joint": Vector3(-0.29, 0.58, 0), "pivot": Vector3(0.5, 1.0, 0.5)},
	&"arm_r": {"size": Vector3(0.13, 0.62, 0.13), "joint": Vector3(0.29, 0.58, 0), "pivot": Vector3(0.5, 1.0, 0.5)},
	&"leg_l": {"size": Vector3(0.17, 0.86, 0.17), "joint": Vector3(-0.11, 0.0, 0), "pivot": Vector3(0.5, 1.0, 0.5)},
	&"leg_r": {"size": Vector3(0.17, 0.86, 0.17), "joint": Vector3(0.11, 0.0, 0), "pivot": Vector3(0.5, 1.0, 0.5)},
}
const HIP_HEIGHT: float = 0.86

const COLORS: Array[Color] = [
	Color.BLACK,                    # 0 air (unused)
	Color(0.93, 0.76, 0.62),        # 1 skin
	Color(0.12, 0.14, 0.30),        # 2 navy coat
	Color(0.85, 0.68, 0.20),        # 3 gold trim
	Color(0.08, 0.08, 0.09),        # 4 black hair / boots
	Color(0.95, 0.95, 0.95),        # 5 white eyes
	Color(0.48, 0.62, 0.40),        # 6 zombie skin
	Color(0.38, 0.30, 0.22),        # 7 torn brown clothes
	Color(0.55, 0.08, 0.08),        # 8 blood / red eyes
	Color(0.22, 0.22, 0.26),        # 9 trousers
]


## Returns {part_name: ArrayMesh} for one kind of character, plus voxel counts.
static func build(kind: Kind, voxel_size: float, material: Material) -> Dictionary:
	var palette := PackedColorArray()
	palette.resize(256)
	for i: int in COLORS.size():
		palette[i] = COLORS[i]
	# Shade variants 16+ for per-voxel noise.
	for i: int in COLORS.size():
		palette[16 + i] = COLORS[i].darkened(0.08)
	var meshes := {}
	var voxel_count: int = 0
	var tris: int = 0
	for part: StringName in PART_NAMES:
		var spec: Dictionary = LAYOUT[part]
		var sm: Vector3 = spec.size
		var dims := Vector3i(maxi(roundi(sm.x / voxel_size), 1), maxi(roundi(sm.y / voxel_size), 1), maxi(roundi(sm.z / voxel_size), 1))
		var grid := PackedByteArray()
		grid.resize(dims.x * dims.y * dims.z)
		for z: int in dims.z:
			for y: int in dims.y:
				for x: int in dims.x:
					var id: int = _paint(kind, part, Vector3(x + 0.5, y + 0.5, z + 0.5) / Vector3(dims), x, y, z)
					if id != 0:
						voxel_count += 1
					grid[x + y * dims.x + z * dims.x * dims.y] = id
		var pivot: Vector3 = spec.pivot
		var origin := -Vector3(dims) * voxel_size * pivot
		var arrays: Array = GreedyMesher.mesh_padded(GreedyMesher.pad_grid(grid, dims), dims, palette, voxel_size, origin)
		tris += (arrays[3] as PackedInt32Array).size() / 3
		meshes[part] = GreedyMesher.arrays_to_mesh(arrays, material)
	return {"meshes": meshes, "voxels": voxel_count, "triangles": tris}


## Rest transform of a part relative to the character root (feet on the ground).
static func rest_transform(part: StringName) -> Transform3D:
	var joint: Vector3 = LAYOUT[part].joint
	return Transform3D(Basis.IDENTITY, joint + Vector3(0, HIP_HEIGHT, 0))


## Chooses the voxel id at normalised coords t (0..1 inside the part). +z is the character's front.
static func _paint(kind: Kind, part: StringName, t: Vector3, x: int, y: int, z: int) -> int:
	var noise: int = 16 if ((x * 7 + y * 13 + z * 5) % 5) == 0 else 0
	var zombie: bool = kind == Kind.ZOMBIE
	var skin: int = 6 if zombie else 1
	var cloth: int = 7 if zombie else 2
	match part:
		&"head":
			var front: bool = t.z > 0.8
			if t.y > 0.78 or (t.z < 0.3 and t.y > 0.35):
				return 4 + noise if not zombie else skin + noise
			if front and t.y > 0.45 and t.y < 0.62 and (absf(t.x - 0.3) < 0.1 or absf(t.x - 0.7) < 0.1):
				return 8 if zombie else 5
			return skin + noise
		&"torso":
			if zombie and ((x * 3 + y * 5) % 11) == 0:
				return 0 if t.z > 0.7 else 8
			if not zombie and t.y > 0.82 and absf(t.x - 0.5) < 0.18 and t.z > 0.6:
				return skin
			if not zombie and absf(t.y - 0.08) < 0.06:
				return 3
			if not zombie and t.z > 0.7 and absf(t.x - 0.5) < 0.04:
				return 3
			return cloth + noise
		&"arm_l", &"arm_r":
			if t.y < 0.2:
				return skin + noise
			if not zombie and absf(t.y - 0.25) < 0.04:
				return 3
			if zombie and t.y < 0.55:
				return skin + noise
			return cloth + noise
		&"leg_l", &"leg_r":
			if t.y < 0.12:
				return 4
			return 9 + noise if not zombie else (7 if t.y > 0.5 else skin) + noise
	return 0
