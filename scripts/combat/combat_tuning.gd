class_name CombatTuning
extends Resource
## Fight rules and numbers. Tune values in data/combat/combat_tuning.tres, not here.
## Frames are physics ticks (60 per second).

@export var max_hp: int = 100

@export_group("Moves")
## Light combo, in order: each press during the previous jab's combo window chains the next.
@export var jabs: Array[MoveData] = []
## Frames into a jab from which the next press chains the next jab (cancels its recovery).
@export var combo_cancel_frame: int = 8
@export var heavy: MoveData
@export var barrage: MoveData
## Barrage stops after this many frames even if still held.
@export var barrage_max_frames: int = 90
## Frames before another barrage, counted from when it ends.
@export var barrage_cooldown: int = 120

@export_group("Guard")
## Movement speed while guarding, as a fraction of walk speed.
@export var guard_move_scale: float = 0.4
## A guard blocks hits from within this angle either side of where you face.
@export var guard_angle_deg: float = 100.0
## Frames a broken guard leaves you open.
@export var guard_broken_frames: int = 45

@export_group("Dash")
@export var dash_speed: float = 14.0
@export var dash_frames: int = 12
@export var dash_cooldown: int = 60

@export_group("Reactions")
## How fast knockback slides to a stop, in m/s per second.
@export var knockback_friction: float = 18.0
## Seconds between a knockout and the next round.
@export var round_reset_delay: float = 3.0

@export_group("Netcode")
## Host hit checks rewind the target by the attacker's one-way latency plus the
## interpolation delay, capped here (CLAUDE.md: ~150 ms).
@export var lag_comp_max: float = 0.15
