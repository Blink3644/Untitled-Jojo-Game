class_name AwakeningTuning
extends Resource
## Stand matching tunables. Edit data/traits/awakening_tuning.tres, not here.

## Score multiplier for Stands from the current era. Later-part Stands never get it.
@export var era_bonus: float = 1.10
## Share of each branch weight added to both of its parent roots when matching.
@export var implied_root_share: float = 0.5
@export_group("Calibration tool")
## Calibration factors are clamped to this range.
@export var calibration_min: float = 0.80
@export var calibration_max: float = 1.20
## Each pass multiplies a factor by (fair share / actual share) ^ this.
@export var calibration_step_exponent: float = 0.04
## Shares below this count as this when nudging, so unreachable Stands don't blow up.
@export var calibration_min_share: float = 0.0001
