class_name HitFxTuning
extends Resource
## How a connecting hit looks. Tune in data/fx/hit_fx_default.tres.

## Hits with at least this much hitstop (s) count as heavy: bigger spark, bigger recoil.
@export var heavy_hitstop: float = 0.13

@export_group("Spark")
## The bright core at the contact point (metres across, light / heavy). Depth tested,
## so it never covers a body that's in front of it.
@export var core_size: float = 0.16
@export var core_size_heavy: float = 0.26
@export var core_time: float = 0.07
## Sparks thrown out the far side, along the punch.
@export var sparks: int = 8
@export var sparks_heavy: int = 14
## Cone around the punch direction, in degrees.
@export var spark_spread: float = 35.0
@export var spark_speed: float = 5.0
@export var spark_speed_heavy: float = 8.0
@export var spark_life: float = 0.18
@export var spark_length: float = 0.16

@export_group("Victim")
## A quick white tint over the body that was hit (alpha, then seconds to fade).
@export var tint_alpha: float = 0.45
@export var tint_time: float = 0.05
## During hitstop the victim shakes side to side by this much (m), dying away.
@export var shake: float = 0.035
## Both fighters hold where they are drawn for the hitstop, then catch up.
@export var hold_position: bool = true
