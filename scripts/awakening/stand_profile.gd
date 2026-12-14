class_name StandProfile
extends Resource
## One Stand's personality profile: trait weights (1 to 3) on roots and branches.
## Lives at data/stands/<stand_id>/profile.tres.

@export var stand_id: StringName = &""
@export var display_name: String = ""
## Part number the Stand comes from (3, 4, ...). Stands from the current era get the era bonus.
@export var era: int = 3
## Trait id -> weight, in authoring order (order matters for exact float parity).
@export var weights: Dictionary[StringName, int] = {}
## Keeps win rates even (0.80 to 1.20). Written by tools/calibrate_stands.gd.
@export var calibration: float = 1.0
