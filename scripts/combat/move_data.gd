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
## The limbs that land the blow (CharacterModel part names). The one nearest the victim
## when the hit is confirmed is where it lands (HitSpot), which picks the flinch.
@export var strike_parts: PackedStringArray = PackedStringArray(["hand_l", "hand_r"])
## Height of the blow above the attacker's feet (metres), for models without parts.
@export var aim_height: float = 1.35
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
