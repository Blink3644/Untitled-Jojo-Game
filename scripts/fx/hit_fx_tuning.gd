class_name HitFxTuning
extends Resource
## How a connecting hit looks. Tune in data/fx/hit_fx_default.tres.

## Hits with at least this much hitstop (s) count as heavy: bigger spark, bigger recoil.
@export var heavy_hitstop: float = 0.13

@export_group("Spark")
## The bright core at the contact point (metres across, light / heavy). Depth tested,
## so it never covers a body that's in front of it.
@export var core_size: float = 0.16
@export var core_size_heavy: float = 0.26
@export var core_time: float = 0.07
## Sparks thrown out the far side, along the punch.
@export var sparks: int = 8
@export var sparks_heavy: int = 14
## Cone around the punch direction, in degrees.
@export var spark_spread: float = 35.0
@export var spark_speed: float = 5.0
@export var spark_speed_heavy: float = 8.0
@export var spark_life: float = 0.18
@export var spark_length: float = 0.16

@export_group("Victim")
## A quick white tint over the body that was hit (alpha, then seconds to fade).
@export var tint_alpha: float = 0.45
@export var tint_time: float = 0.05
## During hitstop the victim shakes side to side by this much (m), dying away.
@export var shake: float = 0.035
## Both fighters hold where they are drawn for the hitstop, then catch up.
@export var hold_position: bool = true

@export_group("Numbers")
## Hits on the same fighter this close together (s) add into one number.
@export var combo_window: float = 0.7
## How long the number stays after the last hit, then how long it fades (s).
@export var number_hold: float = 0.5
@export var number_fade: float = 0.4
## Height above the fighter's feet (m): the same as the name tag.
@export var number_height: float = 2.2
## Screen pixels the number sits above the name tag (tags go twice as high).
@export var number_lift_px: float = 50.0
## Size pop on each new hit (1 = none).
@export var number_pop: float = 1.35

@export_group("Impact frame")
## How long the two-tone impact frame shows on big Hamon hits (s). 0.1 = about 6 frames.
@export var impact_frame_time: float = 0.1

@export_group("Knockout")
## The knockout blow holds this long (s), longer than any normal hit.
@export var ko_hold: float = 0.35
## The loser is thrown up and back down: peak height (m), flight time (s), and a
## smaller bounce after landing.
@export var ko_hop_height: float = 0.55
@export var ko_hop_time: float = 0.45
@export var ko_bounce: float = 0.15
## The K.O. banner waits this long so you see the body land first (s).
@export var ko_banner_delay: float = 0.7

@export_group("Blood (Donut)")
## Drops thrown on the impale and the rip, how fast (m/s) and how big (m).
@export var blood_drops: int = 70
@export var blood_drops_rip: int = 45
@export var blood_speed: float = 4.5
@export var blood_drop_size: float = 0.035
@export var blood_life: float = 0.9
## Wide spread (degrees) so it bursts rather than streaks.
@export var blood_spread: float = 38.0
## Drips from the hole for the rest of the round: drops per second.
@export var drip_rate: float = 7.0
@export_group("Hit spots")
## Debug view (Esc > Dummy > HIT SPOTS): a dot where each hit landed, labelled with its
## zone. Height of each zone above the victim's feet (metres), and how long a dot shows.
@export var zone_heights: Dictionary = {&"head": 1.62, &"chest": 1.32, &"gut": 1.04}
@export var hit_spot_time: float = 1.5
