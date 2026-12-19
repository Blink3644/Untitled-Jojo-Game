# Animation guide

How to make moves in this game look right on the first or second try. Read it before
you add or change any pose, move, flinch or keyframe track. It is written for Claude
sessions, which so far get animation wrong more than anything else.

Part 1 is the checklist. Part 2 explains the craft behind it. Part 3 maps the craft onto
our rig. Part 4 lists the mistakes this project has already made, so they are not made
again.

---

## Part 1: Checklist

Run through this before showing Elijah anything. Each line exists because we got it
wrong once (see Part 4).

**Before posing**
- [ ] Find real reference first. Use CMU mocap (`/mnt/project-files/mocap/README.md`) for
      any body movement: kicks, throws, shoves, grabs, steps. Measure the joint angles and
      timing from it before you key anything. Don't invent a kick from memory.
- [ ] Write the move as phases with frame numbers: anticipation, strike, contact/hold,
      recoil, recovery. Match them to the move's `startup / active / recovery` in
      `data/combat/`.
- [ ] Decide which body part leads, and in what order the rest follow (Part 2.4).
- [ ] Decide where the centre of mass goes and which foot carries it (Part 2.3).

**Each key pose**
- [ ] Torso: is the lean in the mocap's range? Our failed kick leaned back like a
      banana while the real kick leans about 16° at most.
- [ ] Support leg: straight or nearly straight under the body at contact, heel down,
      foot turning out steadily. It must not squat or wobble back.
- [ ] Striking limb: knee above the hip in a kick chamber; elbow behind the fist in a
      punch. The surface that hits (ball of the foot, knuckles) faces the target.
- [ ] Hips: turned toward the strike, and moving into it. A strike with still hips
      reads as an arm or a leg waving.
- [ ] Silhouette: freeze the frame and look at it as a dark shape. Can you tell what the
      move is? (Part 2.6)

**Between poses**
- [ ] No joint bends past its limit at any frame (knee and elbow never past straight,
      no bend backwards). Check every frame, not only the keys. Curves overshoot.
- [ ] No two-step motion: the parts overlap in time (Part 2.4). A held chamber followed
      by a snap reads as two separate moves.
- [ ] No pose holds still longer than it should. The weakest pose shouldn't be the one
      on screen longest.
- [ ] Arcs: the fist or foot path in the storyboard is a clean curve or a clean line, with
      no kinks or wobbles.

**Contact and reaction**
- [ ] `tools/clip.sh` prints a `[contact]` line for each hit. The move's `hit_zones` tag
      matches it (CLAUDE.md gives the bands). Put the numbers in the PR.
- [ ] The flinch moves the victim *away* from the hit. Head and chest go back. Only a
      real gut hit folds forward, and it must not be confused with a headbutt.
- [ ] The two bodies don't pass through each other at any frame, including sleeves,
      heads and the arm in a grab. Check from at least two camera angles.

**Review**
- [ ] Compare against the mocap side by side at matching phases before you show it.
- [ ] Film it with `tools/clip.sh`: half-speed clip plus storyboard. Onion skins are
      optional and never the main visual.
- [ ] Pick a camera and character that make the limb readable (light trousers against a
      dark coat, a 3/4 view for kicks).
- [ ] If you make variants, each one must differ in what the eye reads (path, timing,
      weight shift), not in small details (Part 4, "four kicks that looked the same").
- [ ] If something looks off, diagnose first and tell Elijah why. Wait for his OK
      before changing code.

---

## Part 2: The craft

### 2.1 Phases of a strike

Every attack is a short story told in poses:

1. **Anticipation (wind-up).** The body loads in the opposite direction: the hips coil
   and the weight drops or shifts back. Even one frame of it helps readability, and you
   "feel it" more than see it (Mariel Cartwright, Skullgirls, GDC 2014). Player moves get
   short anticipation so controls stay quick. CPU and enemy moves get longer, readable
   tells.
2. **Strike.** The fast part. Very few frames, often with a smear or afterimage.
3. **Contact.** The pose at the moment of the hit. It should be the clearest, strongest
   pose of the move, held for the hitstop. Hitstop freezes it, so it gets seen.
4. **Follow-through and overshoot.** The limb goes a little past the target and pulls back.
   A one-frame overshoot adds power (Skullgirls). It has to stay within the joint limits.
5. **Recoil / re-chamber.** The striking limb comes back the way it went out, like a knee
   pulling back in after a kick. A straight leg swinging down reads as a goose step.
6. **Recovery.** Return to the stance. This is the punish window, so it must be readable as
   "I am open". Weight lands back over the feet.

Our frame data (`startup / active / recovery` in `data/combat/*.tres`) maps onto this:
startup = anticipation + strike, active = contact, recovery = follow-through + recoil +
recovery. Gameplay owns the frame counts. Animation fits its phases inside them and never
changes them to look better without asking.

**Fast in, slow out.** A strike that starts and ends at the same speed looks light. Get
to contact fast, then add the weight in the follow-through and recovery (the 12
principles applied to games, Game Developer).

### 2.2 Timing vs real time

Real kicks take about 25 frames from lift to contact. Our gameplay startup is about 13.
Don't solve that by speeding up the whole thing evenly. Keep the shape and the
*order* of the real motion, squeeze the anticipation and the chamber, and keep the
snap-out fast. Fighting games exaggerate holds (the contact pose, the apex) and compress
the in-betweens.

### 2.3 Weight, centre of mass, support leg

- The centre of mass (roughly the hips) has to sit over the support foot, or move
  deliberately off it (a lunge that steps through). If it hangs behind the support foot
  while the body leans away, the strike looks like fending something off.
- In a push kick the hips drive *forward* into the target and rise a little (mocap:
  about 0.16 hip heights up, 0.5 forward by contact). The torso stays nearly upright.
- The support leg straightens toward contact (mocap: knee 75° → 34°), the heel stays
  down, and the foot pivots out steadily (about 25° by contact, 55° by the end). It doesn't
  pivot back.
- **Separation vs compensation** (Cascadeur): a strong strike *separates* phases. The legs
  and hips move the body, nearly stop, then the limb fires, one after the other. A fast but
  weaker strike *compensates*, with the body moving opposite to the limb at the same time.
  Pick one on purpose. The drive-through finisher (option C) is separation: step, then
  straight.
- A falling or knocked-back body follows constant gravity. Uneven acceleration in a fall
  looks jerky (Eiko Oba, Game Developer).

### 2.4 Overlap and the kinetic chain

Power comes from the ground up: foot → knee → hip → torso → shoulder → elbow → fist.
Each part starts a little after the one below it and arrives a little later. "All parts
starting or arriving at the same time" is the classic junior mistake (Game Developer).

At the same time, the *striking* limb's own joints must overlap. In a kick the thigh
lift and the knee opening overlap into one whip. Key them as separate held steps and you
get the "knee rises… then the shin flicks out" two-step look.

Head and hands trail the body slightly. The rig's spring (`trail_freq`) already does this
for idle and locomotion. Strikes snap, so keyed strikes need the trailing built into the
keys.

### 2.5 Arcs

Limbs rotate around joints, so their ends move in arcs. A straight punch is the exception:
the fist travels a near-straight line because shoulder, elbow and hip all work together to
cancel the arc. Look at the striking end's path in the storyboard. A kink or a wobble in
that path means a key is wrong or a curve overshoots.

### 2.6 Readability and silhouette

- Keep the silhouette clear on attacks and blocks (Skullgirls). The striking limb should
  stand out from the body, not overlap it from the camera's view.
- A strike should read in a thumbnail. If you can't tell a jab from a heavy as black shapes,
  the poses are too similar.
- Contrast helps: a dark leg in front of a dark coat disappears. Choose the review
  character and angle so the moving part is visible, and in-game prefer poses that open
  the limb away from the torso.
- Variants only help if they differ in what the eye reads: the path, the timing, the
  weight shift and the support leg. Arm or wrist details on a dark coat are invisible.

### 2.7 Hit reactions

- Snap straight into the hit pose with no blend in, then recover slowly. Quick start,
  slow end (Game Developer, "The role of animations in hit effects"). We already do this.
- Reactions push the struck part *away* from the attacker. Head hits snap the head back,
  chest hits rock the torso back, and gut hits fold forward around the fist. A forward fold
  next to an attacker at head height reads as a headbutt.
- The reaction is chosen by the attack's data (`hit_zones`), the way Tekken stores a
  reaction list per attack. But the tag must match where the strike visibly lands. A chest
  hit that folds over is wrong.
- Vary repeats. We cycle three takes per zone (straight, turned either way).
- Additive layers let a reaction play on top of a body that can't be interrupted.

### 2.8 Contact and clipping

- Two fighters at contact range overlap easily. Check spacing at the contact frame and
  during every grab or hold, from the side and from behind.
- When one body is pinned to another (Donut), pin it to the real posed point (the hole on
  the posed chest), not a guess from the feet. Lean the attacker *into* the hold so the
  victim hangs in front of them.
- Release a pinned body before the attacker's pose pulls the anchor back through their own
  body.

---

## Part 3: Our rig and tools

### 3.1 The rig

- 15 voxel parts (`VoxelParts.PART_NAMES`): hips, torso, head, arm/forearm/hand ×2,
  leg/shin/foot ×2. They are posed only by rotating each part at its joint, plus a hips
  offset.
- `scripts/art/rig_animator.gd` builds a target pose every frame. The upper body follows
  it through a spring (`spring_freq`, `spring_damping`, `trail_freq`), and the legs follow
  tightly (`leg_rate`). Strikes and hit recoil snap with no smoothing. Two-bone leg IK keeps
  planted feet on the ground last.
- Every number lives in `data/animation/rig_animation_default.tres`, documented in
  `scripts/art/rig_animation_tuning.gd`.

**Rotation signs** (from `rig_animation_tuning.gd`, get these right before anything
else): +X swings a hanging limb forward. +X on a forearm bends the elbow. **−X on a shin
bends the knee. −X on a foot points the toe down.** +X on the torso leans it back. +Y on
hips or torso turns the right shoulder forward.

**Known rig quirks**
- On some models the thigh sits 15–20° lower than the pose number says, so "90°" shows as
  about 70°. Measure the result in the clip and don't trust the number.
- Foot planting bends the ankle about 30° in stance and can bend the support knee hard
  (−44° in the first kick). That makes a kicker squat at contact. Free the legs a
  move needs (`_track_free`) or plan for the IK.
- Each part carries a hidden copy of the inside of the part above it to hide gaps at
  the joint. At the ankle that copy was sized from the whole boot, so it pokes out behind
  the shin when the ankle bends. If a block shows up behind a joint, suspect this first, not
  the pose.
- The idle fight stance has the feet close together and the rear boot overlapping the
  front one. Real kicks start from a long stance. Changing it affects every move, so ask
  first.

### 3.2 Two ways to animate a move

1. **Pose blend (punches, flinches).** The move eases into a wind-up pose and snaps to an
   extension pose (`*_pose` dictionaries, aims like `aim_head_pose`). This system was built
   for punches. On a leg it gives the two-step look, so don't use it for kicks.
2. **Keyframe tracks (kicks, grab, throw, Donut).** A list of key poses with times on the
   fight clock, played with `play_track` / `sync_track`. Between keys each axis follows a
   cubic Hermite curve. The kick branch (PR 51) switched it to **monotone tangents**
   (Fritsch–Carlson) so no curve swings past a key. Keep it that way. With plain
   Catmull-Rom the knee overshot 21° past straight after contact. Tracks are the right
   choice for anything mocap-derived. See `tools/clip_moves/grab.gd` for the shape of a
   track.

The animation is cosmetic. It is driven by the fight state's frame counter on every
machine, so it never touches netcode. Hit detection and hit zones come from move data on
the host, not from where the mesh is.

### 3.3 Tools

- `tools/clip.sh move=… a=… b=… react=… name=…`: half-speed and full-speed clips, a
  storyboard and `[contact]` lines. Use `renderer=forward` only for glow effects.
- `tools/motion_study.gd` / `motion_study.py`: our motion sampled for side-by-side
  comparison with mocap.
- `/mnt/project-files/mocap/scripts/`: `bvh.py` (parse + forward kinematics), `ang.py`
  (side-view joint angles and foot heights per frame), `stick.py` (stick figures),
  `compare_sheet.py` (mocap row over ours at matching phases).
- Esc > Dummy > HIT SPOTS (or `--hit-spots`): shows the zone each hit picked.
- `--film-donut[=angle]`: close camera plus `[donut-check]` spacing numbers (fist-to-hole
  error, head gap, part overlap) without rendering.

### 3.4 Working order for a new move

1. Find a mocap take (README has a list per move type). Measure angles and timing.
2. Write the phases and frame numbers, fitted to the move data's startup/active/recovery.
3. Key the track from the measurements (scale angles for height, for example ×0.75 thigh
   angles for a gut kick from a head kick).
4. Run the clip tool and check the `[contact]` numbers against `hit_zones`.
5. Make a compare sheet against the mocap at matching phases. Fix what differs.
6. Go through the checklist in Part 1.
7. Then show Elijah: half-speed clip, storyboard, contact numbers, and what you know is
   still off.

---

## Part 4: Mistakes we've made

Each entry is the symptom Elijah saw, the real cause, and the rule it gave us.

| Symptom | Cause | Rule |
|---|---|---|
| Front kick read as two steps (knee rises, then shin flicks) | Punch blend on a leg: held chamber, then snap | Kicks use keyframe tracks; thigh lift and knee opening overlap |
| Kick looked like fending off | Hips stayed over the back foot, body leaned away | Hips drive into the strike; centre of mass over or through the support foot |
| Kicker squatted at contact | Foot planting bent the support knee −44° | Support leg straightens toward contact; free it from IK if needed |
| Torso bent back like a banana | Invented lean, not checked against reference | Measure the lean in mocap (~16° max for a front kick) |
| Kick chamber was a march step | Knee only reached belly height; rig thigh offset hid 15–20° | Knee above the hip at the chamber; measure the result, not the number |
| Four kick variants looked the same | Changed arms, a 10° lean and foot angle, which can't be seen; path and timing identical | Variants must differ in path, timing or weight shift |
| Foot pointed wrong (hit with the top of the boot) | Mocap ankle angle misread; −X points the toe down | Ball of the foot or sole faces the target; foot near square to the shin |
| Knee bent backwards after contact | Catmull-Rom curve overshot a key by 21° | Monotone tangents; check joint limits on every frame |
| Support foot wobbled back | Pivot keyed out and then back | Support foot turns out steadily and never back |
| Block behind the ankle | Joint gap-fill sized from the whole boot | Suspect the part split before the pose |
| Barrage flinch looked like a headbutt | Barrage alternated head and *gut* reactions; gut folds forward | Barrages never use gut; reactions move away from the attacker |
| Heavy landed at chest but folded over | Zone tag didn't match contact height | `[contact]` line must match `hit_zones` |
| Re-aimed heavy at 0.95 m "too low, nobody would go that deep" | Aimed for variety, not for what a fighter would do | Punches stay at natural heights; low hits are kicks |
| Donut hole on the groin | Hole height taken from empty space in the model file | Use the posed body, not raw model bounds |
| Donut arm missed the hole; bodies clipped; victim ended behind the attacker | Victim pinned to a guess from the feet; attacker leaned back; anchor pulled back through the body at the rip | Pin to the real posed point; lean into the hold; release before the anchor moves back |
| Finisher looked like the heavy | Reused the heavy's swing | A new move gets its own silhouette |
| Victim fell, then slid with walking feet | Knockback played as a ground slide | Fly back through the air first, then land; feet don't step in a slide |
| Arms swung from below the shoulder ("no armpit"), punches looked short | The part split left the top 15 cm of Josuke's shoulder on the torso, and the pivot sat 15-22 cm under the shoulder's top (a real joint is ~5 cm under). Fixed in PR 56 | When a joint looks wrong, measure the pivot against the model and real anatomy before you touch poses. Moving a pivot changes every contact height: re-run the `[contact]` checks |
| Donut impale: arm flew over the head; the "jolt" fix changed nothing | Cause proposed from a guess (limb springs) without checking; the real cause was the grab "caught" pose (arm_l 70°) frozen in the 0.28 s hitstop, raised by the new shoulder pivot | Before proposing a cause to Elijah, check it cheaply: print the suspect part's angles per frame, or render one still with the suspect turned off |
| Low kick whip was weak: fastest in the wind-up (24 m/s), slowing into contact | Squeezing a 17 f mocap wind-up into 6 f put the take's chamber swing in ~2 frames, and the 3 f strike was mapped evenly onto mocap that was already slowing to full extension | Measure foot speed per frame (lint feet) before showing a kick: it must peak at contact. Front-load the wind-up and ease the strike in (`<kick>_windup_ease`, `<kick>_whip_ease`) |
| Low kick looked like a front kick with flat feet | 141_14's kicker swings the thigh straight forward (4° out vs the round kick's 75°) and never pivots the standing foot | Compare thigh abduction and support-foot turn at contact against an approved kick. Add them with `offset` and `pivot` |
| Kick foot dragged along the floor at the start and on the way back | The take starts ~55° turned from our stance, and it never sets the foot down (a double kick), so the end eased to stance along the floor | Print the track keys past u 2: a knee still up on the last mocap frame means a cut/settle problem. Bend the knee early (`offset`) and use `settle` + a knee-bent key |
| Victim "teleports" onto the fist | Pin moved the body 53 cm in one frame: fist arrived 43 cm high and 21 cm short | Print the pin correction on the catch frame; aim the strike and the spacing until it is under 5 cm |
| Impact had no oomph once the snap was fixed | Smoothstep keys braked the fist to ~0.7 m/s at contact; no wind-up; knock only after the freeze | Strikes ease IN to contact (fastest at impact), have a wind-up, and the victim reacts on the contact frame so the freeze holds it |
| Arm aimed low "for his stance" | Reached down with the arm instead of dropping the body | Drop to the target with the knees first, lean little (~10 deg), keep the arm near level or rising |
| Gut punch should come "up from below" (anime) | Straight arm from above | Body blows: upper arm down, elbow bent, forearm angled up into the target |
| Quoted drops of 35 deg and 25 cm were far too much | Estimated, not measured | Measure the needed drop with a print before quoting numbers |
| A longer impale freeze would skip the hang and jump to the rip | Game hitstop freezes only the drawing; the fight clock runs on, and the hold track syncs to it after | Key long holds on drawn frames and add the freezes to the fight clock (CombatTuning.donut_draw_frame) |
| Impact froze with the fist still low, 34 cm from the hole | The freeze held the last drawn pose, from a frame before the catch | Evaluate the hold track through the freeze so the contact pose is what holds |
| Victim snapped 30-56 cm onto the fist at the catch | The lunge stopped at personal_space (0.9 m), past the fist's reach | Let a grab's lunge stop exactly at its hold distance, then measure the pin on the catch frame |
| Mockup's "2 cm" snap was really 10 cm | Only forward and up were measured; 9 cm was sideways | Measure pin errors in 3D (forward, up, side) |
| `[donut-check]` said "overlap { }" and looked clean | The overlap dict is never filled | Don't cite overlap from that line; use the head and chest gaps or a still |

---

## Sources

- Mariel Cartwright, "Fluid and Powerful Animation within Frame Restrictions" (Skullgirls),
  GDC 2014: [GDC Vault](https://gdcvault.com/play/1020575/Animation-Bootcamp-Fluid-and-Powerful),
  [80.lv summary](https://80.lv/articles/tips-on-making-fluid-and-powerful-animations)
- Junya Motomura, "GuiltyGearXrd's Art Style: The X Factor Between 2D and 3D", GDC 2015:
  [GDC Vault](https://gdcvault.com/play/1022031/GuiltyGearXrd-s-Art-Style-The). The
  limited-animation idea (hold key poses, skip in-betweens) suits a voxel rig. Not read
  in full for this guide.
- [The 12 principles of animation in video games](https://www.gamedeveloper.com/production/the-12-principles-of-animation-in-video-games), Game Developer
- [The role of animations in hit effects](https://gamedeveloper.com/programming/the-role-of-animations-in-hit-effects), Game Developer
- [Anatomy of an enemy attack in Dark Souls 3](https://www.gamedeveloper.com/game-platforms/anatomy-of-an-enemy-attack-in-dark-souls-3), Game Developer (phases, tells of at least 340 ms, active frames of 2–4)
- [Center of mass: tools and techniques](https://gamedeveloper.com/design/center-of-mass-tools-and-techniques-for-animating-natural-human-movement), Eiko Oba, Game Developer
- [Separation and compensation in strike animation](https://cascadeur.com/blog/general/separation-and-compensation-principle-in-strikes-animation), Cascadeur
- [Sifu: the design of a Pak Mei master](https://www.unrealengine.com/en-US/developer-interviews/old-boy-john-wick-sifu-the-design-of-a-pak-mei-master), Unreal Engine (mocap reference with a real martial artist, hand-keyed after)
- [Tekken 8 reaction lists](https://tekkenmods.com/documentation/Tekken_8/Basic_Information/Overview/Moveset/Structures/Reaction_List/) (per-attack reactions)
- CMU Graphics Lab Motion Capture Database, mocap.cs.cmu.edu (via the `sfd158/cmu-mocap` mirror)
- This project's threads on kicks (PR 51), the barrage finisher and flinch (PR 46), hit
  zones (PR 49) and Donut (PR 47)
