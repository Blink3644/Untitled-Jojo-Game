# RigAnimator Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** A code-driven animator that poses the 15-part voxel rig (idle, guard, walk/run, punch, barrage, hit, hitstop), tuned from a Resource, viewable in the model viewer.

**Architecture:** `RigAnimator` (Node) holds a dictionary of part key -> Node3D (keys from `VoxelParts.PART_NAMES`). `step(dt)` builds a target pose (part -> Euler degrees, plus a hips offset in metres) from the current state and moves each part toward it (`min(rate*dt,1)`), except snapped poses. `_process` calls `step`, so tests can drive time by hand.

**Tech Stack:** Godot 4.8, GDScript, headless SceneTree tests.

**Spec:** `docs/superpowers/specs/2026-12-14-rig-animator-design.md`; numbers from `Rigid voxel character animation` report.

## Global Constraints
- GDScript only, static typing everywhere.
- All tunables in `data/animation/rig_animation_default.tres` (a `RigAnimationTuning` resource); code holds no animation numbers except the defaults of the exported vars.
- No changes to player, netcode, movement or `project.godot`.
- Rotation signs (verified): +X swings a hanging limb forward; +X on forearm bends the elbow; knee bend is -X on shin; toe down is -X on foot; +Y on hips/torso turns the right shoulder forward.

## Review Focus
- A model with missing parts (placeholder capsule, older 6-part files): the animator must skip absent parts, never error. Test: `test_missing_parts_are_skipped`.
- Speed 0 after walking: legs settle back to stance, phase stops. Test: `test_phase_stops_at_zero_speed`.
- A punch pressed during another punch or during a barrage: ignored until recovery ends (no restart jitter). Test: `test_punch_ignored_while_busy`.
- Very large `dt` (a frame hitch): smoothing factor clamps to 1, no overshoot. Test: `test_large_dt_does_not_overshoot`.
- `freeze` during a punch: the punch clock stops too, so active frames are not skipped. Test: `test_freeze_holds_pose_and_clock`.

---

### Task 1: Tuning resource and locomotion

**Files:**
- Create: `scripts/art/rig_animation_tuning.gd` (`class_name RigAnimationTuning extends Resource`)
- Create: `data/animation/rig_animation_default.tres`
- Create: `scripts/art/rig_animator.gd` (`class_name RigAnimator extends Node`)
- Test: `tests/test_rig_animator.gd`

**Interfaces:**
- Produces: `RigAnimator.setup(rig: Dictionary) -> void` (part key -> Node3D, absent keys allowed); `setup_from_model(model: CharacterModel) -> void`; `set_move_speed(mps: float) -> void`; `set_guard(on: bool) -> void`; `step(dt: float) -> void`; `var phase: float`; `var tuning: RigAnimationTuning`.

- [ ] Tests: `test_phase_advances_with_speed` (2 m/s for 0.5 s gives phase > 0; doubles distance -> larger phase), `test_phase_stops_at_zero_speed`, `test_left_thigh_forward_at_contact` (after settling at phase 0 walking, `leg_l.rotation_degrees.x > 15` and `leg_r` < 0), `test_knee_bends_in_swing` (shin_l x < -30 somewhere in the cycle), `test_guard_raises_fists` (forearm x > 60 after settling), `test_large_dt_does_not_overshoot`, `test_missing_parts_are_skipped`.
- [ ] Run, watch fail (no class). Implement. Run, pass. Commit.

### Task 2: Punch, barrage, hit, freeze

**Interfaces:**
- Produces: `play_punch(side: String, heavy: bool) -> bool` ("l"/"r"; false when busy); `start_barrage() -> void`; `stop_barrage() -> void`; `hit(from_front: bool) -> void`; `freeze(seconds: float) -> void`; `var afterimages: Array[Node3D]` (live copies); `func is_busy() -> bool`.
- Frame data from tuning (60 fps frames): jab 5/3/12, heavy 14/4/24.

- [ ] Tests: `test_punch_extends_on_active_frames` (arm_r x > 70 and forearm_r x < 20 during active), `test_punch_returns_after_recovery`, `test_punch_snaps` (on the first active frame the pose equals the target, no smoothing), `test_punch_ignored_while_busy`, `test_freeze_holds_pose_and_clock`, `test_barrage_alternates_and_leaves_afterimages` (both arms extend within 0.3 s; afterimages 2..4 with alpha falling), `test_hit_snaps_then_recovers`.
- [ ] Run, fail, implement, pass, commit.

### Task 3: Model viewer and preview

**Files:** Modify `tools/model_viewer.gd`.
- [ ] Keys: 1 idle, 2 guard, 3 walk, 4 run, F jab (alternating), H heavy, B hold for barrage, X hit, plus 0.15 s hitstop on punches. Headless smoke run of the viewer scene for 30 frames with no errors.
- [ ] Render a walk/run/punch contact sheet and an animated GIF of each converted model (scratch tooling, not committed); deliver to `/mnt/project-files/art/previews/animator/`.
- [ ] Docs: `docs/art-direction.md` short section; commit; push to PR 4.
