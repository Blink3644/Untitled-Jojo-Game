class_name DestructionTuning
extends Resource
## Numbers for breakable map pieces (scripts/map/breakable.gd). Tune in the inspector.

## Health of one stone chunk. A jab does its move damage times damage_scale.
@export var chunk_hp: float = 60.0
## Move damage -> chunk damage.
@export var damage_scale: float = 1.5
## Radius of an attack's damage sphere is the move radius times this.
@export var reach_scale: float = 0.8
## The same attacker can damage breakables at most once per this many physics frames
## (a move is active for several frames; a barrage still chews through steadily).
@export var hit_cooldown_frames: int = 6
## A chunk held up only sideways (no support below it) stays up for this many chunks
## away from something that stands on the ground. Beyond it, it falls. 0 = a piece
## needs support from below or an anchor of its own.
@export var max_span: int = 0
## Falling: gravity, and how fast a hinged piece swings down (rad/s^2).
@export var gravity: float = 14.0
@export var hinge_accel: float = 9.0
## Cosmetic debris: cubes per broken chunk, their size range and life.
@export var debris_per_chunk: int = 22
@export var debris_size_min: float = 0.05
@export var debris_size_max: float = 0.16
@export var debris_life: float = 4.0
@export var debris_speed: float = 4.5
