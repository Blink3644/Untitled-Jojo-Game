class_name MoveData
extends Resource
## One attack's frame data and effect. Tune values in data/combat/*.tres, not here.
## Frames are physics ticks (60 per second).

## Frames before the hit can land.
@export var startup: int = 5
## Frames the hit can land (once, or every hit_interval frames).
@export var active: int = 3
## Frames after active before the attacker can act again.
@export var recovery: int = 12
## 0: hits once. Otherwise hits again every this many frames while active (barrage).
@export var hit_interval: int = 0
@export var damage: int = 6
## Stamina the move costs to start (for a barrage: per hit).
@export var stamina_cost: float = 12.0
## Frames from the start during which the attacker still turns to face its target.
## After that the swing is committed.
@export var tracking_frames: int = 4
## Damage taken through a guard, as a fraction of damage.
@export var chip: float = 0.0
## Frames the target can't act after being hit.
@export var hitstun: int = 18
## Frames the target can't act after blocking it.
@export var blockstun: int = 10
## Breaks a guard instead of being blocked.
@export var guard_break: bool = false
## An unblocked hit knocks the target down (CombatTuning.knockdown_frames) instead of hitstun.
@export var knockdown: bool = false
## Push on the target, in m/s, away from the attacker.
@export var knockback: float = 3.0
@export var knockback_up: float = 0.0
## Above 0: an unblocked hit slides the target to this distance from the attacker (metres)
## instead of pushing it away, so a multi-hit move like a barrage keeps its victim in reach.
@export var hold_distance: float = 0.0
## Where the hit is checked: this far in front of the attacker, in metres.
@export var reach: float = 1.0
## Radius of the hit check around that point, in metres.
@export var radius: float = 0.9
## Step forward over the startup frames, in metres, so the swing closes the gap and the
## fist visibly lands. Stops at the other fighter's body (personal space).
@export var lunge: float = 0.0
## Frames the lunge is spread over, from the start. 0: the startup (the step lands with the
## hit). Longer, for a move that keeps driving forward while it hits (dash barrage).
@export var lunge_frames: int = 0
## Where the hit lands on the victim, which picks its flinch: &"head" (snaps back),
## &"chest" (rocks back), &"gut" (folds over) or &"legs" (the lead knee buckles). A move that hits more than once (a
## barrage) goes through the list hit by hit and starts over.
@export var hit_zones: Array[StringName] = [&"head"]
## Movement speed while doing the move, as a fraction of walk speed.
@export var move_speed_scale: float = 0.2
## Seconds the hit freezes both fighters' animations (hitstop).
@export var hitstop: float = 0.06


## Frames the lunge lasts (see lunge_frames).
func lunge_length() -> int:
	return lunge_frames if lunge_frames > 0 else startup


func total_frames() -> int:
	return startup + active + recovery


## Whether a hit is checked on this frame of the move (frame 0 = first frame).
func hits_on_frame(frame: int) -> bool:
	if frame < startup or frame >= startup + active:
		return false
	if hit_interval <= 0:
		return frame == startup
	return (frame - startup) % hit_interval == 0


## Zones a hit can be tagged with, in the order hit messages send them (index).
## New zones go on the end, so older indices keep their meaning.
const ZONES: Array[StringName] = [&"head", &"chest", &"gut", &"legs"]


## Which hit of the move lands on this frame (0 = the first; see hits_on_frame).
func hit_index(frame: int) -> int:
	if hit_interval <= 0:
		return 0
	return maxi(0, frame - startup) / hit_interval


## Where hit number `index` lands (see hit_zones); the head if the list is empty or holds
## something other than a zone.
func zone_for_hit(index: int) -> StringName:
	if hit_zones.is_empty():
		return &"head"
	var z: StringName = hit_zones[posmod(index, hit_zones.size())]
	return z if ZONES.has(z) else &"head"


## The zone a hit message sends as `index` (see ZONES); the head if it's malformed, and
## clamped into range.
static func zone_from_index(index: Variant) -> StringName:
	var i: int = int(index) if (index is int or index is float) else 0
	return ZONES[clampi(i, 0, ZONES.size() - 1)]
