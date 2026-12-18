class_name AnimLintLimits
extends Resource
## Limits for the animation lint (tools/anim_lint.gd), which films a move with the clip
## tool and flags poses that look broken. Tune in data/animation/anim_lint_limits.tres.
## Angles in degrees, lengths in metres. A finding is a "warn" past the limit and "bad"
## past the limit times bad_scale.

## How far past a limit a finding counts as bad (red) instead of warn (amber).
@export var bad_scale: float = 1.6

@export_group("Elbows and knees")
## Bend past straight the wrong way (hyperextension). Elbows carry a few degrees.
@export var elbow_hyperextend: float = 8.0
@export var knee_hyperextend: float = 5.0
## Tightest fold the joint can reach.
@export var elbow_max_flex: float = 150.0
@export var knee_max_flex: float = 155.0
## Hinge joints bend in one plane: sideways bend out of it.
@export var elbow_sideways: float = 25.0
@export var knee_sideways: float = 20.0

@export_group("Spring overshoot")
## A part's spring swinging past the pose it is heading for (after reaching it).
@export var overshoot: float = 15.0
## A target that moves faster than this per frame is a new key, not a settle.
@export var overshoot_target_jump: float = 4.0

@export_group("Feet")
## The sole counts as on the ground below this height.
@export var foot_contact_height: float = 0.03
## A planted foot sliding along the ground further than this in one contact (not a skid).
@export var foot_slide: float = 0.05
## The sole going below the floor.
@export var foot_sink: float = 0.025
## A foot lifting higher than this when it should be holding the body up.
@export var support_lift: float = 0.07
## Feet closer side to side than this while both are down and level (or crossed over).
@export var feet_min_width: float = 0.05
## Feet further apart front to back than this count as a stagger, not crossed.
@export var feet_cross_depth: float = 0.30

@export_group("Body")
## Chest lean from upright, relative to the body (a knockdown's own tilt is excluded).
@export var lean_forward: float = 45.0
@export var lean_back: float = 30.0
@export var lean_side: float = 25.0
## Head turned against the chest.
@export var neck_bend: float = 55.0

@export_group("Clipping")
## Voxels of one fighter inside the other (about 3 cm each) before it counts.
@export var clip_voxels: int = 12
## Voxels of a hand, forearm, shin or foot inside its own body.
@export var self_clip_voxels: int = 16
## Hidden joint filler voxels showing outside the parent (the ankle bug).
@export var filler_voxels: int = 6

@export_group("Contact height")
## Head hits land at the chin or higher: within this much below the neck joint.
@export var head_below_neck: float = 0.10
## Gut hits reach this far below the waist; lower is a legs hit.
@export var gut_below_waist: float = 0.15
## A hit landing within this of its tag's band is borderline (warn), not a mismatch.
@export var contact_margin: float = 0.05
