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
## The upper body follows its pose through a spring: frequency (Hz) and damping
## (1 = no overshoot, lower overshoots and settles). Head and hands use a lower
## frequency, so they trail the body a little.
@export var spring_freq: float = 3.2
@export var trail_freq: float = 2.4
@export var spring_damping: float = 0.6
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

@export_group("Direction")
## Strafing and backpedalling: the stride turns toward the direction of travel, up to
## this much by the hips (degrees), the rest by the thighs.
@export var strafe_hips_max: float = 45.0
## How much of the hips' turn the chest undoes (1 = the chest keeps facing the target).
@export var strafe_chest_keep: float = 0.85
## Travel more than back_enter degrees off facing runs the cycle backward (backpedal);
## it turns forward again under back_exit.
@export var back_enter: float = 115.0
@export var back_exit: float = 75.0
## How fast the stride turns to a new direction, per second.
@export var dir_rate: float = 14.0
## Chest lean per m/s² of forward acceleration (degrees) and its limit.
@export var accel_lean: float = 0.35
@export var accel_lean_max: float = 10.0
## Chest roll into turns, degrees per (rad/s of turn x m/s of speed), and its limit.
@export var bank: float = 1.2
@export var bank_max: float = 8.0

@export_group("Look")
## Lock-on look: the head turns to the opponent up to these limits from the chest
## (degrees); the chest adds look_chest_share of the turn, up to look_chest_max.
@export var look_head_yaw: float = 70.0
@export var look_head_pitch: float = 35.0
@export var look_chest_share: float = 0.4
@export var look_chest_max: float = 25.0
## How fast the look follows (per second), fades in and out (per second), and how much
## of it is kept while recoiling from a hit.
@export var look_rate: float = 12.0
@export var look_fade: float = 4.0
@export var look_hit_weight: float = 0.3

@export_group("Feet")
## A walking foot locks when its ankle is this close to the ground (m) and lets go
## above release_height.
@export var plant_height: float = 0.03
@export var release_height: float = 0.05
## How fast a lock blends in and out, per second.
@export var plant_rate: float = 30.0
@export var release_rate: float = 20.0
## A lock lets go if the keyed foot gets this far from it (m).
@export var max_lock_stretch: float = 0.3
## Standing: a foot steps when its keyed spot is this far from where it stands (m) or
## the body has turned this far (degrees). A step takes step_frames and lifts step_height.
@export var step_distance: float = 0.2
@export var step_turn: float = 40.0
@export var step_frames: int = 8
@export var step_height: float = 0.08
## Standing body moving faster than this (m/s, an attack's step-in, a shove): the back
## foot drags and the front foot steps ahead.
## Lowest the hips go (m) to keep planted feet on the ground,
## and how fast they move to it (m per second).
@export var max_pelvis_drop: float = 0.12
@export var pelvis_rate: float = 1.5
@export var drag_speed: float = 1.2

@export_group("Idle")
@export var breath_period: float = 0.0
@export var breath_degrees: float = 0.0
## Arms hang this far out from the body.
@export var arm_hang_out: float = 0.0

@export_group("Fight stance")
## Locked on and not guarding: a side-on stance, left side leading, fists loosely up.
## Part -> Euler degrees, like guard_pose. Walking blends the legs into the stride.
@export var stance_pose: Dictionary = {}
## Crouch in the stance (hips drop, m).
@export var stance_drop: float = 0.0
## How fast the stance fades in and out (weight per second).
@export var stance_fade: float = 4.0
## Share of the walking arm swing kept in the stance (the fists stay up).
@export var stance_arm_swing: float = 0.3
## Standing in the stance, the fighter bounces lightly on the balls of the feet: hips
## dip this far (m) this many times a second; the fists ride the bounce (degrees).
@export var stance_bob: float = 0.0
@export var stance_bob_hz: float = 1.6
@export var stance_bob_arms: float = 0.0
## Sideways lean into strafing: degrees per m/s of sideways speed, and the most.
@export var strafe_lean: float = 0.0
@export var strafe_lean_max: float = 0.0

@export_group("Guard")
## Fighting stance, part -> Euler degrees, left side leading. Parts left out stay at rest.
@export var guard_pose: Dictionary = {}
## The other block: forearms crossed in front of the face (characters whose
## block_style is "cross").
@export var guard_cross_pose: Dictionary = {}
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
## The heavy's own wind-up: a deeper coil, body turned away, rear fist cocked.
@export var heavy_chamber_pose: Dictionary = {}
## Frames each body group runs ahead of the arm (hips, torso, head, arm), so the hips
## start the punch and the arm finishes it.
@export var punch_lead: Dictionary = {}
## Frames the fist stays out after the active frames before it eases back (jab, heavy).
@export var follow_frames: int = 3
@export var heavy_follow_frames: int = 3
## Share of the time before the snap spent moving into the wind-up; the rest holds it
## (a held wind-up is what makes the heavy read as heavy).
@export var jab_wind_share: float = 0.5
@export var heavy_wind_share: float = 0.5
## Weight goes back before it goes forward: (back, down) in metres at the full wind-up.
@export var jab_wind_shift: Vector2 = Vector2.ZERO
@export var heavy_wind_shift: Vector2 = Vector2.ZERO
## During the wind-up the upper body follows this stiff spring (Hz) instead of the
## loose one, so the wind-up lands as a clear key pose.
@export var wind_spring_freq: float = 3.2
## Ghosts of the forearm left along the strike (a motion streak): jab, heavy.
@export var jab_streak: int = 0
@export var heavy_streak: int = 0
## The stretch frame: the forearm stretches this much along its length for the last
## smear_frames of startup.
@export var smear_frames: int = 2
@export var smear_stretch: float = 1.4
## How far the body drives into a punch: (forward, down) in metres.
@export var jab_body_shift: Vector2 = Vector2(0.07, 0.02)
@export var heavy_body_shift: Vector2 = Vector2(0.16, 0.06)

@export_group("Barrage")
## Frames per punch; arms alternate each punch.
@export var barrage_period: int = 0
## Frames each punch stays out before it pulls back.
@export var barrage_out_frames: int = 0
@export var barrage_pose: Dictionary = {}
## Random aim per fist (degrees up/down, in/out), so the fists and afterimages fan out.
@export var barrage_spread: Vector2 = Vector2.ZERO
## Frames each fist holds at full reach, then frames it eases back toward the chamber.
@export var barrage_contact_frames: float = 1.0
@export var barrage_back_frames: float = 3.0
## Rhythm stutter: frames each punch's timing is nudged by an uneven repeating pattern.
@export var barrage_rhythm: float = 1.0
## How much shorter (0..1) the shortest punches are; short ones keep a bent elbow (hooks).
@export var barrage_reach_var: float = 0.25
## Degrees the chest turns and rolls toward the punching arm (hips and head counter it).
@export var barrage_rock: float = 9.0
## Degrees the head dips with each landing fist.
@export var barrage_head_bob: float = 4.0
## How much of the chest's barrage turn the head cancels, so the eyes stay on the
## target (0 = head turns with the chest, 1 = head holds still).
@export_range(0.0, 1.0) var barrage_head_steady: float = 0.8
## Lean into range: within this distance (m, to the opponent) the fists land without
## leaning; further out the body drives forward up to barrage_max_lean metres and the
## chest pitches this many degrees per metre of lean (the head stays on the target).
@export var barrage_contact_range: float = 0.85
@export var barrage_max_lean: float = 0.1
@export var barrage_lean_pitch: float = 0.0
## How far (0..1) each barrage fist pulls back between punches (1 = all the way to the
## chamber); low keeps the arms mostly punched out, pistoning.
@export var barrage_retract: float = 0.5
## Wall of fists: detached ghost fists per 60 fps frame, their life (frames), opacity,
## the wall's half-size (m, across and up), depth (m), how far below the shoulders its
## centre sits (m), and how far each ghost drives forward per frame (m).
@export var barrage_wall_rate: float = 3.0
@export var barrage_wall_life: float = 7.0
@export var barrage_wall_alpha: float = 0.7
@export var barrage_wall_size: Vector2 = Vector2(0.42, 0.32)
@export var barrage_wall_depth: float = 0.3
@export var barrage_wall_drop: float = 0.08
@export var barrage_wall_drive: float = 0.025
## Metres the punching shoulder slides forward at full barrage reach (no collarbone bone).
@export var barrage_shoulder_reach: float = 0.06
## Spring (Hz) the chest, head and hips follow the flurry on, so they drag behind the arms.
@export var barrage_body_freq: float = 14.0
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
## Heavy hits: recoil size multiplier and frames.
@export var hit_heavy_scale: float = 1.35
@export var hit_heavy_frames: int = 30
## Chest twist (degrees), alternating left and right hit to hit.
@export var hit_twist: float = 10.0
## A body hit (knee, heavy, gut shot) laid on instead of hit_pose: the chest folds forward
## over the blow, the chin drops, the arms pull in. X is flipped for hits from behind.
@export var hit_body_pose: Dictionary = {}
## A hit that lands on the chest (HitSpot): the chest rocks back from the blow, the head
## follows less (degrees added, back = +x, like hit_pose).
@export var hit_chest_pose: Dictionary = {}
## A hit that lands on the legs (a low kick): the lead knee buckles and the body dips
## toward it (degrees added, like hit_pose). The hips sink hit_legs_sink metres and are
## pushed back hit_legs_push_scale times as far as a head hit.
@export var hit_legs_pose: Dictionary = {}
@export var hit_legs_sink: float = 0.06
@export var hit_legs_push_scale: float = 0.4
## Added to a jab's or heavy's strike pose (right hand; mirrored for the left) when the
## move lands on the head or the gut (MoveData.hit_zones): the fist rises to the face or
## sinks into the body. The authored poses land on the chest.
@export var aim_head_pose: Dictionary = {}
@export var aim_gut_pose: Dictionary = {}
## The turned takes of a hit (see RigAnimator.hit_by) tilt the head this far sideways
## (degrees) and play the zone's pose at this size.
@export var hit_variant_roll: float = 8.0
@export var hit_variant_scale: float = 0.85
## Body hits drive the hips back this much more (times the push) and sink them (metres).
@export var hit_body_push_scale: float = 1.3
@export var hit_body_sink: float = 0.04
## The hips are shoved (back, down) in metres, light and heavy.
@export var hit_push: Vector2 = Vector2(0.06, 0.02)
@export var hit_heavy_push: Vector2 = Vector2(0.14, 0.06)
## Side-to-side shiver of the struck body during hitstop (m).
@export var hitstop_shake: float = 0.012
## A blocked hit shoves the guard: pose added, frames, hips pushed back (m).
@export var block_pose: Dictionary = {}
@export var block_frames: int = 12
@export var block_push: float = 0.035

@export_group("Dash")
## The dash pose (forward and sideways) and the backstep pose, held for the dash.
@export var dash_pose: Dictionary = {}
@export var dash_back_pose: Dictionary = {}
## Frames when the caller doesn't say; skid frames easing out after.
@export var dash_frames: int = 16
@export var dash_skid_frames: int = 10
## How low the hips drop in the dash (m).
@export var dash_drop: float = 0.0

@export_group("Air")
## Rising (tucked) and falling (reaching down) poses, blended by vertical speed.
@export var air_rise_pose: Dictionary = {}
@export var air_fall_pose: Dictionary = {}
## Landing: frames and how far the hips dip (m) on a hard landing.
@export var land_frames: int = 12
@export var land_dip: float = 0.09

@export_group("Combat reactions")
## Perfect block: the lead arm slaps the attack aside. Laid over the guard, held, eased out.
@export var deflect_pose: Dictionary = {}
@export var deflect_frames: int = 16
@export var deflect_hold_frames: int = 5
## Parried attacker: thrown open, arms up and back, leaning away.
@export var stagger_pose: Dictionary = {}
@export var stagger_hold_frames: int = 14
## Stagger shove of the hips (back, down), metres, easing out over the stagger.
@export var stagger_push: Vector2 = Vector2(0.08, 0.03)
## Dash jab: a long lunging straight (right-hand pose, mirrored for the left).
@export var dash_jab_pose: Dictionary = {}
## Barrage finisher: a power straight (right-hand pose, mirrored), and its wind-up
## (empty: the heavy's). Mockup options: tools/clip_moves/finisher_options.gd.
@export var finisher_chamber_pose: Dictionary = {}
@export var finisher_pose: Dictionary = {}
## Knocked down and still flying back: how far the body leans back (degrees), before it
## lands and falls flat.
@export var knockdown_fly_lean: float = 35.0
## Flying knee: the rear knee drives up while the hands pull down; the body hops (m).
@export var knee_chamber_pose: Dictionary = {}
@export var knee_pose: Dictionary = {}
@export var knee_hop: float = 0.1
## The crouch before the knee leaves the ground (metres the hips sink in the chamber).
@export var knee_dip: float = 0.05
## Kicks (the right leg; mirrored for the left): the knee chambers up, then the leg snaps
## out. Front kick: a push kick, heel into the gut. Low kick: a round kick, the hips turn
## over and the shin swings into the thigh. The kicking leg runs on the arm's clock.
@export var front_kick_chamber_pose: Dictionary = {}
@export var front_kick_pose: Dictionary = {}
@export var low_kick_chamber_pose: Dictionary = {}
@export var low_kick_pose: Dictionary = {}
## How far the hips travel forward (x) and down (y) into a kick, metres (like heavy_body_shift).
@export var kick_body_shift: Vector2 = Vector2(0.06, 0.0)
## After contact the kicking leg snaps back to a re-chambered knee (the recoil pose) over
## kick_recoil_frames, then sets down, done by kick_recoil_end of the recovery. Empty: the
## leg drops straight back to the stance.
@export var front_kick_recoil_pose: Dictionary = {}
@export var low_kick_recoil_pose: Dictionary = {}
@export var kick_recoil_frames: float = 5.0
@export var kick_recoil_end: float = 0.75
## Frames a kick holds at full extension after its active frames (punches: follow_frames).
@export var kick_follow_frames: int = 4
## The round kick's speed curve (Elijah 2026-12-18: slow wind-up, readable chamber, fast
## whip, snap back, heavy settle). Startup frames 0..chamber_frames carry the track from
## u 0 to round_kick_chamber_u (wind-up), the knee then holds for chamber_hold frames
## (to round_kick_chamber_end_u) and the rest of the startup whips to contact (u 1).
## After the active frames the first round_kick_snap_frames of recovery cover
## round_kick_snap_u of the track (the leg snapping off), the rest settles slowly.
@export var round_kick_chamber_frames: int = 12
@export var round_kick_chamber_hold: int = 3
@export var round_kick_chamber_u: float = 0.55
@export var round_kick_chamber_end_u: float = 0.6
@export var round_kick_snap_frames: int = 6
@export var round_kick_snap_u: float = 0.35
## Frames the round kick holds at full extension after its active frames (kick_follow_frames
## is the other kicks' value).
@export var round_kick_follow_frames: int = 0
## The round kick's foot stops at the opponent's body: how far in front of the hips it
## reaches at contact unpulled (metres, measured), how deep the body's front is from the
## opponent's centre, and the most the hips may draw back to make room.
@export var round_kick_foot_reach: float = 1.0
@export var round_kick_contact_depth: float = 0.18
@export var round_kick_pull_max: float = 0.35
## Degrees added to the kicking side's arm while the knee re-chambers after contact, so
## the hand stays clear of the shin (right side; mirrored for the left).
@export var round_kick_arm_clear: Vector3 = Vector3(-15, 0, 0)
## The front kick's speed curve, foot stop and hold: the same tunables as the round kick's
## above (Elijah 2026-12-18: the front kick plays the CMU 135_04 mocap with the round kick's
## snap). Its track chambers at u 0.78 (knee up, shin folded), so the whip from there
## to contact is the shin opening.
@export var front_kick_chamber_frames: int = 7
@export var front_kick_chamber_hold: int = 2
@export var front_kick_chamber_u: float = 0.75
@export var front_kick_chamber_end_u: float = 0.8
@export var front_kick_snap_frames: int = 5
@export var front_kick_snap_u: float = 0.3
@export var front_kick_follow_frames: int = 2
@export var front_kick_foot_reach: float = 1.1
@export var front_kick_contact_depth: float = 0.18
@export var front_kick_pull_max: float = 0.35
## The low kick's (CMU 141_14 lowered to the thigh): the knee re-chambers at u 0.77 and
## the whip opens it, so the curve is the same shape at its 10-frame startup.
@export var low_kick_chamber_frames: int = 6
@export var low_kick_chamber_hold: int = 1
@export var low_kick_chamber_u: float = 0.72
@export var low_kick_chamber_end_u: float = 0.78
@export var low_kick_snap_frames: int = 4
## Power on the whip into contact: 1 = even, above 1 = speeds up into the hit.
@export var low_kick_whip_ease: float = 1.5
## Power on the wind-up to the chamber: 1 = even, below 1 = fast start, slow into the chamber.
@export var low_kick_windup_ease: float = 0.6
@export var low_kick_snap_u: float = 0.55
@export var low_kick_follow_frames: int = 1
@export var low_kick_foot_reach: float = 1.1
@export var low_kick_contact_depth: float = 0.18
@export var low_kick_pull_max: float = 0.35
## Share of a kick's wind-up spent rising into the chamber (the rest is a slow creep).
## High, so the knee keeps travelling up instead of parking in the chamber.
@export var kick_wind_share: float = 0.85
## Keyframe tracks for the kicks (right leg; mirrored for the left). When set, the kick
## plays this track instead of the chamber/strike/recoil poses: every part follows one
## smooth curve through the keys and lands exactly on it. Each key: {"u": time (0..1
## startup, 1..2 active + hold, 2..3 recovery), "pose": {part: degrees, absolute like
## stance_pose}, "hips": Vector3 metres the hips move (x right, y up, z back), "heel":
## 0..1 the support heel lifts, "turn": degrees the support foot turns out}.
## The front kick is CMU mocap 135_04 aimed at the gut (tools/mocap/retarget.py
## front_kick_gut_135_04, data/animation/mocap/front_kick_gut_135_04.tres).
@export var front_kick_keys: Array = []
@export var low_kick_keys: Array = []
## The heavy round kick (stick forward + kick), made from CMU mocap 135_07 by
## tools/mocap/retarget.py round_kick_135_07 (data/animation/mocap/round_kick_135_07.tres).
@export var round_kick_keys: Array = []
## Metres the support ankle rises at heel 1 (up onto the ball of the foot).
@export var kick_heel_lift: float = 0.06
## Barrage clash: braced legs and a lean into the other barrage, laid over the barrage.
@export var clash_pose: Dictionary = {}
@export var clash_drop: float = 0.08
@export var clash_lean_in: float = 0.06
## In a clash every fist drives at one point between the fighters (spread, degrees).
@export var clash_spread: Vector2 = Vector2(4, 3)

@export_group("Grab")
## Grab poses by name (absolute part rotations, like the other poses), and the keyframe
## tracks that play them: [frame, pose name ("" = the normal stance), open hands].
## Frames count from the start of the grab / of the catch. Parts ease between keys.
@export var grab_poses: Dictionary = {}
## The reach (open lead hand), then the whiff if nothing was caught.
@export var grab_track: Array = []
## The thrower from the catch: hold by the collar, knee, headbutt.
@export var throw_track: Array = []
## The caught fighter from the catch: hauled up, folded by the knee, head snapped back.
@export var grabbed_track: Array = []
## The caught fighter hangs from the thrower's lead hand: the grip sits this far past the
## wrist, the collar this far in front of and below the head's pivot (metres). The pin
## eases in and out at these rates (weight per second).
@export var pin_grip_reach: float = 0.06
@export var pin_collar_forward: float = 0.2
@export var pin_collar_drop: float = 0.1
@export var pin_in_rate: float = 20.0
@export var pin_out_rate: float = 6.0
## Donut (experimental special): the attacker's lunge, chamber and straight punch, then
## whiff if nothing was caught (frames from the start of the move).
@export var donut_track: Array = []
## The attacker from the catch: the fist goes through, lifts them, rips back out.
@export var donut_hold_track: Array = []
## The impaled fighter from the catch: doubled over the arm, hanging, then torn off.
@export var impaled_track: Array = []
## Impaled, the attacker's wrist sits this far past the middle of the hole (metres), so
## the forearm fills the hole and the fist is out of the back. Less puts the body farther
## out along the arm, away from the attacker.
@export var impale_fist_out: float = 0.12
## Donut: how far (degrees) the impaled body may tilt to lie along a raised or lowered
## punching arm. It always turns fully round the vertical to face along the arm.
@export var impale_max_tilt: float = 12.0
## Donut: the attacker's drawn hold frame (see CombatTuning.donut_draw_frame) from which
## the impaled body stops following the arm and stays where it is while the fist tears
## back out of it, until the rip flings it. Must be no later than the frame
## donut_hold_track starts pulling the fist back (27), or the body is dragged back
## through the attacker.
@export var impale_release_frame: int = 27
## Donut: the blow shoves the body this far (metres) out along the arm on the contact
## frame (so the freeze holds it), peaking impale_knock_peak drawn frames on, then it
## settles back onto the fist.
@export var impale_knock: float = 0.2
@export var impale_knock_peak: float = 3.0
## Donut: the impaled body's limbs chase their pose through a damped spring per part
## (stiffness, damping), so they lag, overshoot and settle; stiffer once on the ground.
## Drawing only.
@export var impale_limb_k: float = 70.0
@export var impale_limb_damp: float = 7.0
@export var impale_limb_k_ground: float = 140.0
@export var impale_limb_damp_ground: float = 13.0
## Donut: while hanging, a slow sway (degrees) that fades to this fraction over
## impale_sway_fade frames, and weak leg twitches on these drawn frames after the catch.
@export var impale_sway: float = 1.0
@export var impale_sway_fade: float = 40.0
@export var impale_twitch_frames: PackedInt32Array = PackedInt32Array([22, 35])
## Donut: flung off the arm, the body bounces once this high (metres) over this long
## (seconds) when it first lands.
@export var impale_bounce_height: float = 0.04
@export var impale_bounce_time: float = 0.14
## Body height (metres) the Donut hole's height fraction is taken of.
@export var impale_body_height: float = 1.9

@export_group("Weight")
## Successive breaking: as a reaction settles, each link down the chain (hips, torso,
## arms, head and forearms, hands) lets go this many frames after the one before, so
## parts never all settle together.
@export var overlap_frames: float = 1.2
## Ease-out warp (<1): reactions leave fast and settle slowly.
@export var reaction_tail_warp: float = 0.6
## The head snaps past its pose after the body stops, then settles (fraction of the pose).
@export var head_snap_overshoot: float = 0.3
@export var head_snap_frames: float = 6.0
## Frames the hit pose holds at full strength before easing out.
@export var hit_hold_frames: int = 3
## Through a reaction's hold the pose keeps carrying this much further (fraction).
@export var reaction_creep: float = 0.1
## Impact squash: the struck torso and head flatten along the hit (fraction of depth),
## bulge a little sideways, then rebound past rest and settle (a damped wobble).
@export var hit_squash_torso: float = 0.2
@export var hit_squash_head: float = 0.12
@export var hit_squash_heavy_scale: float = 1.5
@export var hit_squash_bulge: float = 0.4
@export var hit_squash_frames: float = 14.0
@export var hit_squash_wobble_hz: float = 5.0
## Stagger: a quick catch step back with the rear foot (metres the hips sink on the catch).
@export var stagger_catch_dip: float = 0.04
## Open hands only in relaxed, out-of-fight idle. Off: fists all the time.
@export var open_hands_idle: bool = false

@export_group("Motion between poses")
## Strikes whip out on a fast spring instead of jumping to the pose (Hz at the hips; each
## link down the chain is divided by 1 + whip_trail * its rank, so the fist trails).
@export var whip_freq: float = 20.0
@export var whip_trail: float = 0.18
## Below 1 overshoots: the arm snaps a little past full reach and settles back.
@export var whip_damping: float = 0.6
## Arcs: in the strike, the upper arm swings out first and the elbow opens late, so the
## fist travels a curve up and out of the chamber instead of a straight line (power on the
## forearm's blend weight; 1 = no arc).
@export var elbow_lag: float = 2.2
## The jab's arc (1 = the fist goes straight out from the guard).
@export var jab_elbow_lag: float = 1.0
## Recovery: powers on the forearm's and upper arm's return weights (>1 returns sooner).
@export var back_fore_lag: float = 1.5
@export var back_arm_lag: float = 1.0
## Moving hold in a wind-up: after reaching the chamber, keep coiling this much further
## (fraction of the chamber pose) until the strike.
@export var wind_creep: float = 0.12
## Contact: the strike pose keeps pushing this much further (fraction) through the hold.
@export var contact_creep: float = 0.06
## Recovery: in the first recoil_frames the strike drops this share of the way home fast,
## then the rest settles with an ease in and out.
@export var recoil_frames: float = 3.0
@export var recoil_share: float = 0.4
## Soft IK: over the last this-fraction of a leg's reach, the knee eases toward straight
## instead of popping straight (the foot may stop a few mm short).
@export var ik_soft: float = 0.08
## Moving holds: a slow drift (degrees) on the chest, head and arms so a held pose never
## freezes.
@export var hold_drift: float = 1.5
@export var hold_drift_hz: float = 0.35
