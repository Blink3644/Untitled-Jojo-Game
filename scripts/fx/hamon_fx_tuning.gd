class_name HamonFxTuning
extends Resource
## Look of the Hamon effect (HamonFx). Sizes in metres, times in seconds.

## Smooth: soft ribbons and glows. Voxel: bolts, sparks, ripples and debris made of
## small glowing cubes on one grid, to match the voxel characters. Mix: smooth bolts
## and ripples with cube sparks and debris (Elijah's pick, 2026-12-15).
@export_enum("Smooth", "Voxel", "Mix") var style: int = 2
## How far past white the glowing parts go, so they bloom (needs glow in the
## WorldEnvironment). Voxel cubes are opaque, so they need less.
@export var glow_energy: float = 1.3
@export var voxel_energy: float = 1.25
## Cube size for the voxel look (the characters' voxels are 0.015-0.03 m).
@export var voxel_size: float = 0.025
## Most cubes drawn at once per set (bolts, and rings + trail).
@export var voxel_max_cubes: int = 3000
@export var voxel_fist_cubes: int = 10

@export_group("Stages")
## Charge (0..1) at which the strike is ready; below it the fists glow faintly in
## proportion, up to pre_glow.
@export var stage1_at: float = 0.35
@export var pre_glow: float = 0.35
## Seconds a stage takes to swell in or fade out.
@export var swell_time: float = 0.25

@export_group("Breathing")
@export var breath_period: float = 0.55
## Ground ripples from the feet each breath: start radius, end radius.
@export var breath_ring_start: float = 0.25
@export var breath_ring_radius: float = 1.3
## Bolts flickering over the body while breathing, from empty to full charge.
@export var body_arcs_min: int = 2
@export var body_arcs_max: int = 9
@export var breath_ring_time: float = 0.9
@export var breath_motes: int = 40

@export_group("Fists")
## Where the fist's centre is, in the hand part's space (from the wrist pivot).
@export var fist_offset: Vector3 = Vector3(0.0, -0.06, 0.0)
@export var fist_core_size: float = 0.14
@export var fist_halo_size: float = 0.42
@export var fist_sparks: int = 18
@export var fist_spark_speed: float = 1.6
@export var spark_size: float = 0.06
## Gold light from each charged fist onto the body (no shadows).
@export var fist_light_energy: float = 1.0
@export var fist_light_range: float = 1.3
@export var chest_light_energy: float = 0.5
@export var fist_arcs: int = 5
## Chance a bolt forks.
@export var arc_fork_chance: float = 0.45
@export var arc_width: float = 0.014
## Midpoint-displacement passes per bolt: 3 gives 9 points, 4 gives 17.
@export var arc_detail: int = 4
@export var arc_redraw_time: float = 0.05

@export_group("Full charge")
@export var embers: int = 30
@export var ground_ring_period: float = 0.8
@export var ground_ring_radius: float = 1.3
@export var ground_ring_time: float = 1.0

@export_group("Strike")
@export var trail_time: float = 0.18
@export var trail_width: float = 0.06
@export var impact_flash_size: float = 0.9
@export var impact_flash_time: float = 0.16
@export var impact_ring_radius: float = 0.5
@export var impact_ring_time: float = 0.35
@export var impact_sparks: int = 60
## Ripples spreading over the target from the hit, and the gap between them (s).
@export var impact_ripples: int = 4
@export var impact_ripple_gap: float = 0.06
## Seconds bolts keep crawling out from where a hit landed.
@export var impact_shock_time: float = 0.45
## How far toward the attacker the burst sits from the hit point (on the body's surface).
@export var impact_surface_offset: float = 0.25
@export var impact_spark_speed: float = 5.0
## Light burst on the hit.
@export var impact_light_energy: float = 4.0
@export var impact_light_range: float = 3.0
@export var impact_light_time: float = 0.3
## Heat-haze ring that bends the picture behind the hit.
@export var shockwave_radius: float = 1.1
@export var shockwave_time: float = 0.4
@export var shockwave_strength: float = 0.04
## The special's burst is this much bigger.
@export var impact_scale_special: float = 1.6
