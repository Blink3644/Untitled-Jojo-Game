# Mocap pipeline: BVH clip -> key-pose track for the voxel rig

Real motion capture as the starting point for a move, instead of hand-posed keys. The
front kick was rebuilt this way by hand (PR 51); these tools do the same in one command.

```
python3 tools/mocap/retarget.py round_kick_135_07     # a library clip -> data/animation/mocap/round_kick_135_07.tres
tools/mocap/view.sh round_kick_135_07 move=low_kick    # side-by-side review clip + storyboard
python3 tools/mocap/inspect_take.py 135_07 --from 0 --to 230 --every 6   # find the frames to cut
python3 tools/mocap/retarget.py --all                  # rebuild every library track
python3 tools/mocap/test_retarget.py                   # maths self-test
```

Needs python3 + numpy + Pillow. view.sh also needs what `tools/clip.sh` needs (Godot 4.8,
xvfb-run, ffmpeg, the character pack in user://characters). Takes download on first use
into `~/.cache/jojo-mocap` (`MOCAP_CACHE=` to move it), only the files asked for.

## What comes out

`data/animation/mocap/<name>.tres` is a `KeyTrack` (scripts/art/key_track.gd). Its
`keys` are in exactly the format of `front_kick_keys` / `low_kick_keys` in
`rig_animation_default.tres`, so a kick can use one by pasting the array there, or by
`tuning.front_kick_keys = (load(path) as KeyTrack).keys` (what
`tools/clip_moves/kick_options.gd` does for options). It also records the take, the four
cut frames, the motion's own timing, the licence and the credit line.

Nothing in the game reads these tracks yet. Only kicks play key tracks today
(`RigAnimator._apply_kick_keys`); punches, reactions, throws, knockdowns and get-ups
would need that hook first, which is a change to the moves and was left out on purpose.

## How a clip is mapped onto the rig

1. **FK.** `bvh.py` parses the BVH and gives each joint's world rotation per frame.
2. **Rest offset (T-pose vs our hanging arms).** Each rig part takes its mocap joint's
   rotation relative to the mocap rest pose, times a fixed turn that lays the rig's rest
   bone (from `rig_rest.json`: josuke's pivots) onto the mocap rest bone. So the T-pose
   arm becomes a hanging arm at rest, and every swing and twist after carries over.
3. **Hinges.** Knees and elbows only bend about their own X on the rig. Each limb is
   solved like two-bone IK: the thigh (upper arm) points where the mocap's does, turned
   about itself so its X lies across the mocap bend, and the shin (forearm) is one X turn.
   Near straight the hinge axis fades to the carried-over one, so a locked knee doesn't flip.
4. **Torso.** One rigid chest on the rig, a three-joint bending spine in the mocap: it is
   aimed along the whole back (lower back to neck) and turned with the shoulder line.
5. **Ankle and toe, hands.** Feet and hands keep the mocap's rotation relative to the
   shin/forearm (toes up at contact in a front kick, wrist turn in a punch).
6. **Facing.** `facing: target:foot_r` lays the rig's forward along hips-to-foot at
   contact (strikes aim at the opponent); `pelvis` uses the hips at the first frame.
7. **Euler angles.** Godot's YXZ `rotation_degrees`, chosen per frame so the curve is
   continuous and as untwisted as possible (a thigh passing horizontal could otherwise
   flip Y and Z by 180).
8. **Retime.** Four mocap frames, `frames: [start, contact, end of active, end]`, become
   u = 0, 1, 2, 3, the phases `RigAnimator._kick_u` plays on the move's own startup,
   active (+ follow hold) and recovery. The move's frame data keeps deciding speed; the
   report says how much it squeezes the real timing (e.g. front kick startup x0.43).
9. **Keys.** The dense curve is thinned to the fewest keys whose monotone cubic (the
   game's `_track_curve`) stays within `--tolerance` (4 deg) of the mocap, measured as
   real rotation error. Contact and end of active are always keys.
10. **Ends.** `ends: stance` makes the first and last keys `{}` (the game's stance), so a
    move starts and ends where the fighter really is. `start` / `end` do one side only
    (a knockdown ends lying down; a get-up starts lying down).
11. **Hips.** Hip travel keeps `travel` (0.35) of the forward/side motion, since the
    fighter's body doesn't move with the animation; rise and drop are kept whole.
    `support: l` adds the support heel lift and foot turn (`heel`, `turn`) for kicks.
12. **Left-handed clips** (`side: l`) are mirrored to the right, like `_side()` does.

Checks: `retarget.py` prints the worst key-thinning error; `view.gd` prints a `[fit]`
line, the worst angle between each rig bone and its mocap bone over the clip as Godot
poses it (this is what proves the Euler order and axes match the game).

## Review clip

`view.sh` writes `<name>_full_speed.mp4`, `<name>_half_speed.mp4`, `<name>_storyboard.png`
to `/mnt/project-files/art/previews/mocap/` (`to=` changes it): the orange mocap skeleton
beside the voxel character, blue mocap bones drawn over the character (they hang from its
hips), one clock for both. `move=<move>` plays on that move's frame data, otherwise the
mocap's own timing. `cam=front|three_quarter`, `model=dio`, `overlay=0`. The character is
posed straight from the track (stance + keys, no springs or foot planting), which is how
a kick plays its track in the game; feet can slide where the real game would plant them.

## Adding a clip

1. Find a take in the CMU index (`~/.cache/jojo-mocap/cmu-mocap/cmu-mocap-index-text.txt`
   after the first fetch) and run `inspect_take.py <take>`: it prints reach peaks
   (contact candidates) and hip lows/highs, and draws stick figures with frame numbers.
2. Add an entry to `library.json`: `name`, `category`, `take`, `description`, `frames`,
   `side` (striking side), `facing`, optional `support`, `move`, `parts` (all, legs,
   lower, upper, arms, or parts joined with +), `ends`, `travel`, `max_keys`, `license`.
3. `retarget.py <name>`, then `view.sh <name>`. Compare against the move before showing it.

Fields that bend a clip to the game (front_kick_gut_135_04 uses all three):
- `lower` (degrees): swings the striking leg down about the hip by up to that much, scaled
  by how high the thigh is (none at the stance), on the mocap itself. Aims a head-high kick
  at the gut without touching the posture (12 deg: 1.18 m -> 1.04 m contact).
- `settle` (0..1 of the recovery): the cut's last frame lands at u 3 - settle and the rest
  eases into the stance. Use it when a clip is cut mid-motion (a kick that steps through),
  else the last keys pop to the stance in a frame or two.
- `settle_keys`: hand keys inside that settle, `{"u", "pose", "heel", "turn"}`; whatever a
  key leaves out runs in a straight line from the last mocap key to `stance_pose`. The
  front kick's one key keeps the knee bent so the foot comes back in the air, not along
  the floor.

Fields for a noisy take (low_kick_141_14 uses all of them):
- `fixed`: `{part: {"pose", "in": [u0, u1], "out": [u2, u3]}}` holds a part at one pose
  (degrees) instead of the mocap, easing in from the stance over u0..u1 and back over
  u2..u3. For a joint the markers track badly (141_14's foot spins).
- `offset`: same shape (or a list of them for one part), but adds the pose to the mocap.
  141_14 starts turned ~55° from our stance, so its foot skims the floor on the way out;
  35° more knee early lifts it clear.
- `knee_lock` (degrees, <= 0): the most either knee may open (a take that snaps past
  straight would bend the rig's knee backwards).
- `smooth` (frames): averages each limb's upper bone over that window (as quaternions)
  and its hinge angle, for marker jitter (141_14's thigh twist jumped 20° a frame).
- `lead` (u): the mocap startup begins at that u, after a key at the stance, so the move
  eases out of our stance first.
- `pivot`: `{"turn": degrees, "heel": 0..1, "in", "out"}` added to the support foot's
  turn and heel lift, for a kicker who doesn't pivot on the standing foot (141_14: +60,
  heel +0.3, from the round kick 135_07's 77 deg).

A non-CMU BVH works too: `retarget.py file.bvh --frames a,b,c,d --side r --name x`, but
the joint names in `PARTS` are CMU's (cgspeed conversion); other skeletons need a name map.

## Licences

- **CMU Graphics Lab Motion Capture Database** (all library clips): "free for use in
  research and commercial projects worldwide" (mocap.cs.cmu.edu FAQ / READMEFIRST). If a
  clip's motion ends up in the game, credit: "The data used in this project was obtained
  from mocap.cs.cmu.edu. The database was created with funding from NSF EIA-0196217."
  Every track stores that credit. BVH files come from the GitHub mirror `sfd158/cmu-mocap`
  (the CMU site isn't reachable from the cloud); they are not committed.
- Left out on purpose (check before using): Ubisoft LaFAN1 and Bandai Namco's research
  motion dataset are CC BY-NC-ND 4.0, and "no derivatives" rules out retargeting them.
  Mixamo animations may be used in projects but not redistributed as files.

## Library (library.json)

| Clip | Category | Take | Notes |
|---|---|---|---|
| jab_144_13 | punches | 144_13 | left jab from a boxing guard, mirrored to the right |
| straight_144_20 | punches | 144_20 | right straight |
| big_punch_02_05 | punches | 02_05 | big wound-up right punch with a step (heavy reference) |
| hook_143_23 | punches | 143_23 | left punch with a long arc, mirrored |
| front_kick_135_04 | kicks | 135_04 | the current front kick's source |
| round_kick_135_07 | kicks | 135_07 | round kick, steps through |
| side_kick_135_11 | kicks | 135_11 | side kick, head high |
| knee_86_06 | kicks | 86_06 | knee strike |
| throw_113_24 | throws | 113_24 | overhand throw (follow-through reference) |
| shove_81_05 | throws | 81_05 | two-handed push of a heavy object (shove) |
| slap_throw_141_28 | throws | 141_28 | slap hands, push back off a partner |
| duck_77_09 | reactions | 77_09 | duck and cover under a flying object |
| fall_back_90_18 | knockdowns | 90_18 | feet pulled out, flat on the back |
| fall_forward_90_16 | knockdowns | 90_16 | falls forward onto hands and face |
| getup_back_140_08 | getups | 140_08 | from lying on the back |
| getup_front_140_01 | getups | 140_01 | from face down |
| getup_quick_139_16 | getups | 139_16 | quicker get-up |

Gap: CMU has no real hit reactions (being punched). `duck_77_09` is the nearest; flinches
stay hand-posed (hit zones) unless another permissive source turns up.
