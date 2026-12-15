class_name DummyTuning
extends Resource
## Training dummy behaviour (DummyBrain) and its health rules (Arena). Tune in
## data/dummy_tuning.tres.

@export_group("Reactions")
## Ticks between seeing an attack and reacting, for Reaction = Instant / Fast / Human.
@export var reaction_ticks: Array[int] = [0, 7, 15]
## Perfect block: press guard this many ticks before the hit (inside perfect_block_frames).
@export var perfect_guard_lead: int = 5
## Perfect dash: press dash this many ticks before the hit (inside perfect_dash_frames).
@export var perfect_dash_lead: int = 4
## Dash (not perfect): press this early, so the hit meets the dash's later i-frames.
@export var late_dash_lead: int = 7
## "After 1st hit" defends for this many ticks after it was last hit.
@export var string_ticks: int = 45

@export_group("Attacks and movement")
## Attacks start within this distance (m); the dash attack from further out.
@export var attack_range: float = 1.9
@export var dash_attack_range: float = 4.5
## Ticks between its attacks.
@export var offense_gap: int = 80
## In Block mode the guard stays up while you're this near (m).
@export var guard_range: float = 4.0
## Chase stops this far away (m); Strafe circles between these distances.
@export var chase_stop: float = 1.6
@export var strafe_near: float = 2.2
@export var strafe_far: float = 3.2
## Strafe switches direction every this many ticks.
@export var strafe_flip_ticks: int = 150
## Barrage clash: it presses barrage this many ticks out of every 8 (taps per second = 60/8).
@export var clash_mash_period: int = 8

@export_group("Health")
## Refill: back to full health this long after its last hit (s). Also how long until
## damage the dummy dealt you is given back.
@export var refill_s: float = 1.5
## Knocked out: back up after this long (s).
@export var revive_s: float = 1.6
## A guard or dash pressed within this many ticks after a hit counts as late (readout).
@export var late_window: int = 20
