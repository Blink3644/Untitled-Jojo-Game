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

## Attack and dash presses are remembered this long (seconds), so a press during the
## previous move's recovery comes out the moment it can. Longer flows better.
@export var attack_buffer_time: float = 0.2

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
## Movement speed in the dash's recovery, as a fraction of walk speed.
@export var dash_recovery_speed_scale: float = 0.3
## Whether a dash can cut an attack's recovery short (after its hit frames).
@export var dash_cancels_recovery: bool = true

@export_group("Spacing")
## Fighters can't walk closer than this (metres between centres); they never collide.
@export var personal_space: float = 0.9
## The body hits are checked against: a capsule this wide (radius) and tall, in metres.
@export var body_radius: float = 0.4
@export var body_height: float = 1.8

@export_group("Reactions")
## How fast knockback slides to a stop, in m/s per second.
@export var knockback_friction: float = 18.0
## Knockback on a blocked hit, as a fraction of the move's knockback.
@export var block_knockback_scale: float = 0.4
## Seconds between a knockout and the next round.
@export var round_reset_delay: float = 3.0

@export_group("Hamon")
## Hold breathe to fill the Hamon meter. Breathe + light spends it on the Hamon strike,
## breathe + heavy on the Hamon special.
@export var max_hamon: float = 100.0
## Points per second while breathing.
@export var hamon_charge_per_second: float = 50.0
## Points per second the meter fades while not breathing.
@export var hamon_fade_per_second: float = 3.0
## Breathing longer than this many frames runs you out of breath: it stops, and you
## can't breathe again for winded_frames.
@export var breath_max_frames: int = 150
@export var winded_frames: int = 60
## Movement speed while breathing, as a fraction of walk speed.
@export var breathe_move_scale: float = 0.25
@export var hamon_strike: MoveData
@export var hamon_strike_cost: float = 35.0
@export var hamon_special: MoveData
@export var hamon_special_cost: float = 70.0

@export_group("Netcode")
## Host hit checks rewind the target to where the attacker saw it: the attacker's round
## trip (its view was half a trip old, and its input took the other half to arrive),
## capped here (CLAUDE.md: ~150 ms), plus the interpolation delay.
@export var lag_comp_max: float = 0.15


## Tenths of a stamina point (FighterState.STAMINA_SCALE) for `points`.
## Hamon points in the fighter state's units (see FighterState.HAMON_SCALE).
static func hamon_units(points: float) -> int:
	return roundi(points * FighterState.HAMON_SCALE)


static func stamina_units(points: float) -> int:
	return roundi(points * FighterState.STAMINA_SCALE)
