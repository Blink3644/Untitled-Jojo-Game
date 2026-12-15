class_name RigAnimationTuning
extends Resource
## Every number RigAnimator uses. The values live in
## res://data/animation/rig_animation_default.tres (not here), so feel can be tuned in
## the inspector without touching code. Angles are degrees, frames are 60 fps frames,
## distances are metres.
##
## Rotation signs on the voxel rig: +X swings a hanging limb forward; +X on a forearm
## bends the elbow; -X on a shin bends the knee; -X on a foot points the toe down;
## +X on the torso leans it back; +Y on hips or torso turns the right shoulder forward.

@export_group("Smoothing")
## How fast parts move toward their target pose, per second (Veloren uses 15).
@export var smooth_rate: float = 0.0
## Slower rate for the head and hands, so they trail the body a little.
@export var trail_rate: float = 0.0
## Faster rate for the legs, so smoothing doesn't shrink the stride and slide the feet.
@export var leg_rate: float = 60.0

@export_group("Locomotion")
## Speed (m/s) of a full walk; slower speeds shrink the stride toward a stand.
@export var walk_speed: float = 0.0
## Speed (m/s) where the gait is fully a run.
@export var run_speed: float = 0.0
## Fallback for rigs without legs: cycles per second = cadence * speed ^ cadence_exponent
## (Veloren: exponent 0.65). Rigs with legs get the cycle speed from their leg length.
@export var cadence: float = 0.0
@export var cadence_exponent: float = 0.0
## Fastest locomotion cycle (cycles per second, two steps each). Below it the cycle speed
## comes from the legs so feet stay planted; above it the stride grows instead.
@export var max_cadence: float = 3.4
## Largest leg-swing growth when sprinting past max_cadence (1 = keyed size).
@export var max_stride_boost: float = 1.4
## Leg keys, eight per cycle (u = 0, 1/8 ... 7/8), u = 0 is this leg's contact.
## Thigh pitch (+ forward), knee (- bent), foot (- toe down).
@export var walk_thigh: PackedFloat32Array
@export var walk_knee: PackedFloat32Array
@export var walk_foot: PackedFloat32Array
@export var run_thigh: PackedFloat32Array
@export var run_knee: PackedFloat32Array
@export var run_foot: PackedFloat32Array
## Arm swing amplitude and elbow bend (rest + swing-forward extra), walk and run.
@export var walk_arm_swing: float = 0.0
@export var run_arm_swing: float = 0.0
@export var walk_elbow: float = 0.0
@export var run_elbow: float = 0.0
@export var elbow_swing: float = 0.0
## The arms trail the legs by this fraction of a cycle.
@export var arm_lag: float = 0.0
## Hips bob (half the up-down range, m), twice per cycle; lowest just after contact.
@export var walk_bob: float = 0.0
@export var run_bob: float = 0.0
## Pelvis yaw, chest counter-twist (world), and how much of the chest's turn the head undoes.
@export var walk_pelvis_yaw: float = 0.0
@export var run_pelvis_yaw: float = 0.0
@export var walk_chest_twist: float = 0.0
@export var run_chest_twist: float = 0.0
@export var head_steady: float = 0.0
## Forward lean of the chest (positive leans forward).
@export var walk_lean: float = 0.0
@export var run_lean: float = 0.0

@export_group("Idle")
@export var breath_period: float = 0.0
@export var breath_degrees: float = 0.0
## Arms hang this far out from the body.
@export var arm_hang_out: float = 0.0

@export_group("Guard")
## Fighting stance, part -> Euler degrees, left side leading. Parts left out stay at rest.
@export var guard_pose: Dictionary = {}
## Crouch in the stance (hips drop, m).
@export var guard_drop: float = 0.0

@export_group("Punch")
## Frame data at 60 fps: startup, active, recovery.
@export var jab_startup: int = 0
@export var jab_active: int = 0
@export var jab_recovery: int = 0
@export var heavy_startup: int = 0
@export var heavy_active: int = 0
@export var heavy_recovery: int = 0
## The last startup frames, where the arm snaps from chamber to full extension.
@export var snap_frames: int = 0
## Right-hand poses laid over the guard (a left punch mirrors them).
@export var chamber_pose: Dictionary = {}
@export var jab_pose: Dictionary = {}
@export var heavy_pose: Dictionary = {}

@export_group("Barrage")
## Frames per punch; arms alternate each punch.
@export var barrage_period: int = 0
## Frames each punch stays out before it pulls back.
@export var barrage_out_frames: int = 0
@export var barrage_pose: Dictionary = {}
## Random aim per fist (degrees up/down, in/out), so the fists and afterimages fan out.
@export var barrage_spread: Vector2 = Vector2.ZERO
## Torso jitter (degrees) so the lean doesn't look frozen.
@export var barrage_jitter: float = 0.0
## Afterimages of the forearm and fist: life in frames, the most alive at once, and
## the opacity of a fresh one.
@export var afterimage_life: int = 0
@export var afterimage_max: int = 0
@export var afterimage_alpha: float = 0.0

@export_group("Hit")
## Recoil laid over the pose when hit from the front (from behind flips the pitch).
@export var hit_pose: Dictionary = {}
## Frames to ease back from the recoil.
@export var hit_frames: int = 0
