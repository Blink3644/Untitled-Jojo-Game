# RigAnimator design (art-side, approved 2026-12-14)

## Intent
Elijah wants converted voxel characters to move naturally (hands, feet, elbows, knees),
built from research on rigid-part animation (`Rigid voxel character animation` report).
He approved an art-side, code-driven animator shown in the model viewer, not wired
into the player until M1 wants it.

## Goals
- Drive a CharacterModel's 15-part rig with: idle (breathing), guard (fighting stance),
  walk/run (from move speed), punch (jab/cross with anticipation, snap, recovery),
  barrage (alternating arms with afterimages), hit reaction, hitstop freeze.
- All numbers in a Resource (`data/animation/rig_animation_default.tres`), per CLAUDE.md.
- Viewable in `tools/model_viewer.tscn` with keys.

## Non-goals
- No netcode, no player.tscn changes, no move-system integration (M1 owns that).
- No foot IK yet (next step once the phase-driven version works).

## Approaches considered
1. Godot AnimationPlayer clips keyed per model: rejected, every model has different
   pivots and the clips can't react to speed.
2. Code-driven poses (Veloren style): picked. Phase from distance, keyed curves per
   joint, per-part smoothing, unblended snaps for attacks. One script works on every
   converted model.

## Design
- `RigAnimator` (Node, child of a CharacterModel). Each frame builds a target pose
  (part -> Euler degrees, plus hips offset), then moves each part toward it with
  `min(rate * dt, 1)` (rate 15/s, head and hands slower so they trail). Attack and
  hit poses snap (no smoothing).
- Locomotion: `phase += speed^0.65 * 2.95 * dt` (Veloren). Legs follow keyed
  Contact/Down/Passing/Up angles from gait data (hip +30/-15, knee 10-15 bump and 60
  swing; run knee 125), interpolated Catmull-Rom; the other leg half a cycle behind.
  Arms opposite with a 0.1-cycle lag; bob at twice stride rate; pelvis yaw and chest
  counter-twist; head steadied. Walk-run blend by speed.
- Punch: stages from frame data (jab 5/3/12, heavy 14/4/24 at 60 fps): hips lead with
  ease-out, arm snaps ease-in over the last 2-3 startup frames, off arm to chin,
  recovery back to guard. Barrage: arms alternate every 3-4 frames, torso locked in a
  lean with jitter, 2-4 fading afterimage arms.
- Hitstop: `freeze(seconds)` holds the current pose.
- Hit reaction: snap to a recoil pose, ease back over ~15 frames.

## Left to the builder
Exact curve keys and amplitudes (start from the report; JoJo exaggeration 1.2-1.5x).
