class_name CpuTuning
extends Resource
## How the CPU opponent (CpuBrain) fights. Arrays hold one value per difficulty:
## [Easy, Normal, Hard]. Chances are 0..1. Tune in data/cpu_tuning.tres.

@export_group("Reactions")
## Ticks (1/60 s) between something happening and the CPU seeing it.
@export var reaction_ticks: Array[int] = [20, 13, 9]
## Perfect block: press guard this many ticks before the hit (inside perfect_block_frames).
@export var perfect_guard_lead: int = 5
## Perfect dash: press dash this many ticks before the hit (inside perfect_dash_frames).
@export var perfect_dash_lead: int = 4
## Plain dodge: press dash this early, so the hit meets the dash's later i-frames.
@export var dash_lead: int = 7
## Chance it answers an attack it sees coming at all (else it gets hit or keeps doing its thing).
@export var defend_chance: Array[float] = [0.35, 0.6, 0.8]
## Of the attacks it answers, the share it tries a perfect block or perfect dash on.
@export var perfect_chance: Array[float] = [0.05, 0.25, 0.45]
## Perfect presses land this many ticks off target, either way, at random (0 = exact).
@export var perfect_jitter: Array[int] = [5, 3, 2]
## Chance it jabs a slow attack (heavy, Hamon special) before it lands instead of defending.
@export var interrupt_chance: Array[float] = [0.1, 0.3, 0.55]
## Chance it tries to break a grab it's caught in.
@export var break_chance: Array[float] = [0.2, 0.5, 0.75]
## Chance it punishes an opening it sees (your whiff, recovery or stagger).
@export var punish_chance: Array[float] = [0.3, 0.65, 0.9]
## Barrage clash: it presses barrage this many ticks out of every period (60/period taps per s).
@export var clash_mash_period: Array[int] = [11, 8, 6]

@export_group("Attacking")
## Ticks it waits in neutral between its own attacks (a random amount up to this is added).
@export var attack_gap: Array[int] = [70, 40, 22]
@export var attack_gap_spread: Array[int] = [50, 35, 25]
## Hits of a jab string it throws (it stops early when the first is blocked, on Hard more often).
@export var string_length: Array[int] = [2, 3, 3]
## Chance it stops a jab string once a jab was blocked, staying safe.
@export var string_stop_chance: Array[float] = [0.0, 0.4, 0.7]
## How much your blocking habit counts: past this share of time guarding, it grabs and heavies more.
@export var turtle_share: float = 0.35
## Strikes start within this distance (m); dash attacks from further out; grabs from close.
@export var attack_range: float = 1.9
@export var dash_attack_range: float = 4.5
@export var grab_range: float = 1.2
## It keeps this much stamina back (points) before starting an attack.
@export var stamina_reserve: float = 20.0

## How often each difficulty picks a kick in neutral, next to jabs (4) and the heavy (1).
@export var front_kick_weight: Array[float] = [0.6, 1.0, 1.2]
@export var low_kick_weight: Array[float] = [0.4, 1.0, 1.4]
## The heavy round kick (breaks guard); picked more against a turtling target.
@export var round_kick_weight: Array[float] = [0.3, 0.6, 0.8]

@export_group("Spacing and Hamon")
## Neutral distance (m) it circles at, just outside your jab.
@export var neutral_distance: float = 2.6
## Strafing switches direction after this many ticks, plus a random spread.
@export var strafe_flip_ticks: int = 80
@export var strafe_flip_spread: int = 80
## Breathes for Hamon when you're further than this (m), and stops when you come closer than breathe_stop.
@export var breathe_start: float = 4.5
@export var breathe_stop: float = 3.2
## Chance per neutral pause that it backs off to breathe when it has little Hamon.
@export var breathe_chance: Array[float] = [0.15, 0.3, 0.7]
## Chance it starts breathing right away when it has knocked you back out of reach.
@export var breathe_on_opening: Array[float] = [0.0, 0.25, 0.85]
## Chance it back-dashes to make room before breathing, instead of walking back.
@export var breathe_back_dash: Array[float] = [0.0, 0.2, 0.7]
## Meter it breathes up to before stopping: 0 the Hamon strike's cost, 1 the special's.
@export var breathe_for_special: Array[int] = [0, 0, 1]
## Meter it breathes past that cost (points), since Hamon fades while it walks back in.
@export var breathe_margin: float = 18.0
## Extra pick weight for the heavy (the Hamon special) when it has the meter for it.
@export var special_weight: Array[float] = [1.0, 2.0, 5.0]
## Below this stamina share it backs off to recover.
@export var low_stamina: float = 0.25
