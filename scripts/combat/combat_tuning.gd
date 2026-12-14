class_name CombatTuning
extends Resource
## Fight rules and numbers. Tune values in data/combat/combat_tuning.tres, not here.
## Frames are physics ticks (60 per second). The feel aims Souls-like at JoJo speed:
## every action costs stamina, attacks commit you, and a quick dash slips through hits.

@export var max_hp: int = 100

@export_group("Moves")
## Light combo, in order: each press during the previous jab's chain window starts the next.
@export var jabs: Array[MoveData] = []
## Frames into a jab from which the next press chains the next jab (cuts its recovery).
@export var combo_cancel_frame: int = 14
@export var heavy: MoveData
@export var barrage: MoveData
## Barrage stops after this many frames even if still held.
@export var barrage_max_frames: int = 90
## Frames before another barrage, counted from when it ends.
@export var barrage_cooldown: int = 120

@export_group("Stamina")
@export var max_stamina: float = 100.0
## Points per second coming back while not attacking, dashing or sprinting.
@export var stamina_regen: float = 40.0
## Frames after spending stamina before it starts coming back.
@export var stamina_regen_delay: int = 36
## Regen while guarding, as a fraction of normal.
@export var guard_regen_scale: float = 0.35
@export var sprint_stamina_per_second: float = 12.0
@export var dash_stamina: float = 18.0

@export_group("Guard")
## Movement speed while guarding, as a fraction of walk speed.
@export var guard_move_scale: float = 0.4
## A guard blocks hits from within this angle either side of where you face.
@export var guard_angle_deg: float = 100.0
## Each point of damage blocked costs this much stamina. At 0 the guard breaks.
@export var guard_stamina_per_damage: float = 3.0
## Frames a broken guard leaves you open.
@export var guard_broken_frames: int = 45

@export_group("Dash")
@export var dash_speed: float = 14.0
## Frames the dash moves you; it then recovers until dash_frames.
@export var dash_move_frames: int = 10
@export var dash_frames: int = 16
## Frames of the dash (from its start) during which hits pass through you.
@export var dash_iframe_start: int = 1
@export var dash_iframe_end: int = 8

@export_group("Spacing")
## Fighters can't walk closer than this (metres between centres); they never collide.
@export var personal_space: float = 0.9

@export_group("Reactions")
## How fast knockback slides to a stop, in m/s per second.
@export var knockback_friction: float = 18.0
## Seconds between a knockout and the next round.
@export var round_reset_delay: float = 3.0

@export_group("Netcode")
## Host hit checks rewind the target by the attacker's one-way latency plus the
## interpolation delay, capped here (CLAUDE.md: ~150 ms).
@export var lag_comp_max: float = 0.15


## Tenths of a stamina point (FighterState.STAMINA_SCALE) for `points`.
static func stamina_units(points: float) -> int:
	return roundi(points * FighterState.STAMINA_SCALE)
