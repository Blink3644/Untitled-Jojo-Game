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

@export_group("Lock-on")
## Locked on, the camera aims at this height on the opponent (metres above their feet).
@export var lock_aim_height: float = 1.1
## Extra downward tilt while locked, in degrees, so you look over your shoulder at them.
@export var lock_pitch_bias_deg: float = -10.0
@export var lock_pitch_min_deg: float = -40.0
@export var lock_pitch_max_deg: float = -4.0
## How fast the camera tilts to frame the opponent (higher is snappier).
@export var lock_pitch_rate: float = 6.0
## Closer than this (metres), the camera turns more slowly, so an opponent dashing past
## you doesn't whip the view round.
@export var lock_near_distance: float = 3.0
## Slowest turn rate at point-blank range, as a fraction of lock_turn_rate.
@export var lock_near_turn_scale: float = 0.35
## You can only lock on to someone within this range (metres).
@export var lock_acquire_distance: float = 18.0
## The lock breaks when they get further than this (metres).
@export var lock_break_distance: float = 24.0
## The lock breaks when a wall hides them for this long (seconds).
@export var lock_lost_sight_seconds: float = 1.5
## Pressing lock-on with nobody in range swings the camera behind you this fast.
@export var recenter_rate: float = 12.0
