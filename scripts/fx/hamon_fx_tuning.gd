class_name HamonFxTuning
extends Resource
## Look of the Hamon effect (HamonFx). Sizes in metres, times in seconds.

@export_group("Stages")
## Charge (0..1) at which the strike is ready; below it the fists glow faintly in
## proportion, up to pre_glow.
@export var stage1_at: float = 0.35
@export var pre_glow: float = 0.35
## Seconds a stage takes to swell in or fade out.
@export var swell_time: float = 0.25

@export_group("Breathing")
@export var breath_period: float = 0.55
## Rings start this wide (outside the body) and grow to breath_ring_radius.
@export var breath_ring_start: float = 0.4
@export var breath_ring_radius: float = 0.9
@export var breath_ring_time: float = 0.7
@export var breath_motes: int = 40

@export_group("Fists")
## Where the fist's centre is, in the hand part's space (from the wrist pivot).
@export var fist_offset: Vector3 = Vector3(0.0, -0.06, 0.0)
@export var fist_core_size: float = 0.22
@export var fist_halo_size: float = 0.6
@export var fist_sparks: int = 18
@export var fist_spark_speed: float = 1.6
@export var spark_size: float = 0.06
@export var fist_ring_period: float = 0.35
@export var fist_ring_radius: float = 0.3
@export var fist_ring_time: float = 0.45
@export var fist_arcs: int = 3
@export var arc_width: float = 0.018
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
@export var impact_spark_speed: float = 5.0
## The special's burst is this much bigger.
@export var impact_scale_special: float = 1.6
