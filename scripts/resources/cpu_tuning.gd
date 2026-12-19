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
## Easy never punishes; Normal punishes only big openings (see punish_min_recovery).
@export var punish_chance: Array[float] = [0.0, 0.6, 0.9]
## It punishes a move's recovery only when the move recovers at least this many frames
## (heavies, specials, grabs, the barrage finisher: 24+). Staggers, broken guards and
## breathing always count. 0: any recovery.
@export var punish_min_recovery: Array[int] = [999, 24, 0]
## Knockdowns: its wake-up jab or grab lands this many ticks after you're back up, so a
## guard pressed a little late still blocks (a guard held while down blocks it anyway).
@export var wakeup_delay: Array[int] = [14, 8, 5]
## Barrage clash: it presses barrage this many ticks out of every period (60/period taps per s).
@export var clash_mash_period: Array[int] = [11, 8, 6]

@export_group("Attacking")
## Ticks it waits in neutral between its own attacks (a random amount up to this is added).
@export var attack_gap: Array[int] = [170, 75, 22]
@export var attack_gap_spread: Array[int] = [60, 35, 25]
## Tell: once in reach, it plants its feet this many ticks before it swings, so you can
## see the attack coming (punishes and wake-up attacks skip it).
@export var tell_ticks: Array[int] = [24, 9, 0]
## Pick weights for the moves a level may use in neutral (0: never). Easy only jabs and heavies.
@export var barrage_weight: Array[float] = [0.0, 1.0, 1.2]
@export var grab_weight: Array[float] = [0.0, 0.8, 0.8]
@export var dash_attack_weight: Array[float] = [0.0, 2.0, 2.5]
## Ticks it holds a barrage before letting go.
@export var barrage_hold: Array[int] = [25, 40, 55]
## Mistakes: chance it drops a jab string after any jab, and chance it swings from too far
## away (whiff_extra metres past its reach).
@export var drop_string_chance: Array[float] = [0.5, 0.15, 0.0]
@export var whiff_chance: Array[float] = [0.2, 0.08, 0.0]
@export var whiff_extra: float = 0.8
## Each plan just used is this much less likely next time (Hard mixes up; 1 = no change).
@export var repeat_factor: Array[float] = [1.0, 0.7, 0.25]
## Hits of a jab string it throws (it stops early when the first is blocked, on Hard more often).
@export var string_length: Array[int] = [2, 3, 3]
## Chance it stops a jab string once a jab was blocked, staying safe.
@export var string_stop_chance: Array[float] = [0.0, 0.4, 0.7]
## 1: it reads your habits (blocking, mashing after you block, attacking as you get up,
## dashing away) and counters them. 0: it doesn't.
@export var reads_habits: Array[int] = [0, 0, 1]
## A habit counts once you do it this often (share of the chances you had, 0..1).
@export var habit_share: float = 0.4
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
@export var breathe_chance: Array[float] = [0.1, 0.15, 0.15]
## Ticks after a breath before it will breathe again.
@export var breathe_cooldown: Array[int] = [600, 480, 360]
## Chance it starts breathing right away when it has knocked you back out of reach.
@export var breathe_on_opening: Array[float] = [0.0, 0.2, 0.5]
## Chance it back-dashes to make room before breathing, instead of walking back.
@export var breathe_back_dash: Array[float] = [0.0, 0.1, 0.3]
## Meter it breathes up to before stopping: 0 the Hamon strike's cost, 1 the special's.
@export var breathe_for_special: Array[int] = [0, 0, 1]
## Meter it breathes past that cost (points), since Hamon fades while it walks back in.
@export var breathe_margin: float = 18.0
## Extra pick weight for the heavy (the Hamon special) when it has the meter for it.
@export var special_weight: Array[float] = [1.0, 2.0, 5.0]
## Below this stamina share it stops attacking to recover, until it is back to recovered_stamina.
@export var low_stamina: float = 0.25
@export var recovered_stamina: float = 0.45
