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
## The last, harder punch that ends a barrage released (or held to its maximum length).
## A barrage that runs out of stamina, or is cut short by a dash or a hit, has none.
@export var barrage_finisher: MoveData
## Knocked down (a move with knockdown): frames on the ground, getting up included. Hits
## pass over a fighter who is down, and it can't be grabbed.
@export var knockdown_frames: int = 60
## The last frames of the knockdown, spent getting back up (drawing only).
@export var knockdown_rise_frames: int = 20
## Knocked down, the body flies back first (the move's knockback_up), barely slowing in
## the air, then lands and stops quickly on its back. Slowdowns in m/s per second.
@export var knockdown_air_friction: float = 3.0
@export var knockdown_land_friction: float = 40.0

## Attack and dash presses are remembered this long (seconds), so a press during the
## previous move's recovery comes out the moment it can. Longer flows better.
@export var attack_buffer_time: float = 0.2

@export_group("Kicks")
## The kick button: a front kick to the gut, or with the stick held back a low kick to the legs.
@export var front_kick: MoveData
@export var low_kick: MoveData
## Stick forward + kick: a slow, heavy round kick that breaks guard (from CMU mocap 135_07).
@export var round_kick: MoveData
## How far back (toward the camera) the stick must be pulled for the low kick, 0..1
## (0.5: S alone, or the stick past halfway down).
@export var kick_back_threshold: float = 0.5
## How far forward the stick must be pushed for the round kick, 0..1.
@export var kick_forward_threshold: float = 0.5

@export_group("Dash attacks")
## An attack pressed late in a dash, or just after one, comes out as its dash version.
@export var dash_jab: MoveData
@export var dash_heavy: MoveData
@export var dash_barrage: MoveData
## Frame of the dash from which an attack may cut it short (buffered presses come out here).
@export var dash_attack_from: int = 8
## Frames after the dash ends during which attacks are still dash versions.
@export var dash_attack_grace: int = 8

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

@export_group("Perfect block")
## A guard pressed this many frames or fewer before a hit lands blocks it perfectly: no
## damage, no stamina, and the attacker staggers. Beats guard breaks too.
@export var perfect_block_frames: int = 9
## The window when guard was let go of less than guard_spam_frames before (mashing guard).
@export var perfect_block_spam_frames: int = 3
@export var guard_spam_frames: int = 30
## Stamina given back on a perfect block.
@export var perfect_block_stamina_refund: float = 10.0
## Frames the attacker is left open after being perfectly blocked.
@export var parry_stagger_frames: int = 20

@export_group("Slow time")
## A perfect block or perfect dash slows both fighters for this many physics ticks
## (real time), to slow_rate_percent of normal speed.
@export var slow_ticks: int = 18
@export_range(10, 100) var slow_rate_percent: int = 40
## Online, slow time starts this long after the perfect moment: the round trip to the
## slowest client (so its prediction knows in time and nobody gets pulled back), capped
## at slow_max_delay seconds. The perfect flash and hitstop cover the gap.
@export var slow_max_delay: float = 0.2

@export_group("Barrage clash")
## Blocking a barrage, you may answer it with your own barrage out of blockstun; the two
## then meet in a clash.
@export var barrage_answer_from_block: bool = true
## Two barrages within this distance (metres), each aimed at the other within
## clash_angle_deg, lock into a clash.
@export var clash_distance: float = 2.2
@export var clash_angle_deg: float = 50.0
## Frames the clash lasts; both tap barrage, more taps wins.
@export var clash_frames: int = 90
## Taps count at most once every this many physics ticks (a fast human is ~12 per second).
@export var clash_tap_min_ticks: int = 4
## If the host's ruling hasn't arrived this many frames after the clash ends, let go.
@export var clash_ruling_timeout: int = 30
## Taps ahead needed to win; closer than this is a tie and both are pushed apart.
@export var clash_win_margin: int = 2
## The winner's blow on the loser.
@export var clash_finisher: MoveData
## A tie throws both back, guarding: push in m/s, frames before they can act, hitstop.
@export var clash_tie_knockback: float = 6.0
@export var clash_tie_stun: int = 18
@export var clash_tie_hitstop: float = 0.12

@export_group("Dash")
@export var dash_speed: float = 14.0
## Frames the dash moves you; it then recovers until dash_frames.
@export var dash_move_frames: int = 10
@export var dash_frames: int = 16
## Frames of the dash (from its start) during which hits pass through you.
@export var dash_iframe_start: int = 1
@export var dash_iframe_end: int = 8
## A hit dodged in the dash's first frames (before this one) is a perfect dash: slow time,
## and the attacker's move ends.
@export var perfect_dash_frames: int = 6
## Frames the attacker is left open after a perfect dash ends its move. Longer than the
## perfect block stagger: the dodger first has to finish the dash and come back in (a
## sideways or forward dash punishes with a dash attack; a straight back-dash is too far).
@export var perfect_dodge_stagger_frames: int = 32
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
## Hold breathe to fill the Hamon meter. It banks: the next fresh jab with at least
## hamon_strike_cost becomes the Hamon strike, the next heavy with at least
## hamon_special_cost the Hamon special. No button needs holding to spend it.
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

@export_group("Grab")
## Grab: beats a guard (perfect block too), loses to strikes. The reach is a MoveData
## (startup, active catch frames, whiff recovery, reach, lunge); damage comes from the
## knee and the throw below.
@export var grab: MoveData
@export var grab_stamina: float = 15.0
## Once caught: the knee lands on this frame of the hold and the throw on throw_frame;
## the thrower is free at throw_total_frames.
@export var throw_knee_frame: int = 20
@export var throw_frame: int = 34
@export var throw_total_frames: int = 50
@export var throw_knee: MoveData
@export var throw_finish: MoveData
## The caught fighter presses grab within this many frames of being caught to break free.
@export var throw_break_frames: int = 12
## A break pushes both apart (m/s) and leaves both unable to act this many frames.
@export var throw_break_push: float = 5.0
@export var throw_break_stun: int = 14
## A grab pulls the caught fighter in to this far (metres between centres).
@export var throw_hold_distance: float = 0.95
## Can't catch someone this far above or below you (in the air), metres.
@export var grab_max_height: float = 0.4

@export_group("Donut (experimental special)")
## Donut: a lunging command grab that punches through the victim's gut. Like a grab it
## goes through a guard and loses to strikes; it can't be broken once it lands. Off:
## the special button does nothing.
@export var donut_enabled: bool = true
## The lunge and catch (startup, active catch frames, whiff recovery, reach, lunge).
@export var donut: MoveData
@export var donut_stamina: float = 25.0
## Frames before Donut can be used again, counted from its start (a whiff costs it too).
@export var donut_cooldown: int = 600
## Once caught: the fist goes through on donut_impale_frame, is ripped out on
## donut_rip_frame (the victim flies off), and the attacker is free at donut_total_frames.
## These count drawn frames, the way the review clips were timed: the impale's and the
## rip's hitstop (the drawn bodies freeze while the fight clock runs on) are added on top
## by donut_rip_tick() and donut_end_tick(), so a longer freeze never eats the hang.
@export var donut_impale_frame: int = 1
@export var donut_rip_frame: int = 34
@export var donut_total_frames: int = 63
@export var donut_impale: MoveData
@export var donut_rip: MoveData
## Metres between centres while the victim hangs on the arm (the fist out their back).
@export var donut_hold_distance: float = 0.6
## The hole left in the victim's body: radius in metres, and its centre's height above
## the feet as a fraction of the body's height (0.7: the abs, above the belt).
@export var donut_hole_radius: float = 0.11
@export var donut_hole_height: float = 0.7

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


## Donut: fight frames the impale's hitstop freezes the drawn bodies for.
func donut_impale_freeze() -> int:
	return roundi(donut_impale.hitstop * 60.0) if donut_impale != null else 0


## Donut: fight frames the rip's hitstop freezes the drawn bodies for.
func donut_rip_freeze() -> int:
	return roundi(donut_rip.hitstop * 60.0) if donut_rip != null else 0


## Donut: the hold's fight frame the rip lands on (donut_rip_frame plus the impale freeze).
func donut_rip_tick() -> int:
	return donut_rip_frame + donut_impale_freeze()


## Donut: the hold's fight frame the attacker is free on (both freezes added).
func donut_end_tick() -> int:
	return donut_total_frames + donut_impale_freeze() + donut_rip_freeze()


## Donut: the drawn frame (the one the tracks are keyed on) of hold fight frame `tick`:
## held on the impale through its freeze, and on the rip through its own.
func donut_draw_frame(tick: float) -> float:
	var f: float = tick
	var fi: float = float(donut_impale_freeze())
	if f > float(donut_impale_frame):
		f -= minf(f - float(donut_impale_frame), fi)
	var rip_at: float = float(donut_rip_tick())
	if tick > rip_at:
		f -= minf(tick - rip_at, float(donut_rip_freeze()))
	return f

