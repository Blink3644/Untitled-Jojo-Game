class_name CameraTuning
extends Resource
## Third-person camera feel. Tune in data/camera_tuning.tres.

@export var mouse_sensitivity: float = 0.0025
## Radians per second at full stick.
@export var stick_sensitivity: float = 3.0
@export var pitch_min_deg: float = -60.0
@export var pitch_max_deg: float = 30.0
@export var default_pitch_deg: float = -15.0
@export var distance: float = 4.5
@export var height: float = 1.6
## How fast the camera swings round to a lock-on target (higher is snappier).
@export var lock_turn_rate: float = 10.0
## How fast camera shake dies away, in strength per second.
@export var shake_decay: float = 2.0
## Locked on, the camera shifts this many metres to the side so you don't block the view.
@export var lock_side_offset: float = 0.7
