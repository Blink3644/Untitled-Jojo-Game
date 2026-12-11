class_name VoxelTestSettings
extends Resource
## Every tunable of the voxel tech test. Edit data/voxel_test_settings.tres, not code.

@export_group("World")
@export var voxel_size: float = 0.1            ## metres per world voxel (Teardown uses 0.1)
@export var chunk_size: int = 16               ## voxels per chunk edge
@export var room_size_m: Vector3 = Vector3(8.0, 4.0, 8.0)  ## interior of the test room
@export var wall_thickness_m: float = 0.3     ## walls and floor
@export var shades_per_material: int = 3       ## per-voxel colour noise; more shades = less greedy merging
@export var build_collision: bool = true

@export_group("Destruction")
@export var carve_radius_m: float = 0.5
@export var remesh_on_threads: bool = true

@export_group("Characters")
@export var character_voxel_size: float = 0.05 ## finer voxels for the animated hero
@export var zombie_voxel_size: float = 0.1
@export var zombie_speed: float = 1.2
@export var barrage_hits_per_second: float = 14.0

@export_group("Network")
@export var port: int = 7000
@export var snapshot_hz: float = 20.0
