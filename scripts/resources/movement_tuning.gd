class_name MovementTuning
extends Resource
## Movement feel. Tune values in data/movement_tuning.tres, not here.

@export var walk_speed: float = 5.0
@export var sprint_speed: float = 8.5
## How fast horizontal speed reaches its target on the ground, in m/s per second.
@export var ground_accel: float = 60.0
@export var air_accel: float = 15.0
@export var jump_velocity: float = 6.5
@export var gravity: float = 20.0
## How quickly the capsule turns to face its movement direction (higher is snappier).
@export var turn_speed: float = 14.0
## Inputs pressed this many seconds early still count (CLAUDE.md: ~100 ms buffer).
@export var input_buffer_time: float = 0.1
## Falling below this height respawns the player.
@export var fall_respawn_y: float = -20.0
