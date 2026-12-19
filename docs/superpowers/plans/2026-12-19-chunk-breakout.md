# Chunk Breakout Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** A hit crushes a small crater, cracks a ring around it, and breaks 1 to 3 real chunks of the wall's own voxels out of that ring. Cracked stone weakens the strain solver, so damage builds up and fails gradually. Summoned debris drops from 70 cubes per hit to about 8.

**Architecture:** Every change lives inside the existing host-command pipeline (`CMD_CARVE` → `_carve_work` on a worker → strain solve → islands → meshing → `_commit`). The carve is split into crush and crack. Breakout reuses `VoxelGrid.noise_at` and `interlock`-style noise to cut the cracked ring, then hands freed parts to the existing island path, so meshing, colliders and spawning are unchanged. The crack weakness rides on the existing `VoxelGrid.CRACKED` voxel bit, which strain reads in `_count_cell`.

**Tech Stack:** Godot 4.8, GDScript (static typing), Jolt physics, headless tests (`godot --headless --script res://tests/<file>.gd`).

**Spec:** Claude Doc "Destruction plan: real chunks, better damage" (https://claude.ai/artifact/93LwhYEag3a79X8PAgvdpG). The executor reads both.

## Global Constraints

- All numbers are tunables in `scripts/destruction/voxel_destruction_tuning.gd` (`@export`), never hardcoded.
- Everything is derived from the host command and its seed: host and client checksums must match (`VoxelStructure.checksum()`).
- Hinged sag halves keep clean edges: no breakout or interlock on pieces with a hinge.
- Debris: at most about 8 chips per hit, coloured and lit like the stone.
- Budget on Elijah's PC (all_columns lab, 2 runs): worst frame < 33 ms, p95 < 16.7 ms, median hit-to-break < 200 ms, slowest hit-to-break no worse than 598 ms, peak bodies ≤ 120.
- The gallery bay must still "bow, hold, and more damage drops it" (`tests/test_voxel_sag.gd` stays green).
- Lab only: the arena still spawns no voxel structures.
- Each task ends with all four voxel suites + `tests/run_tests.gd` green, then a commit on `claude/voxel-walls`.

## Review Focus

1. **A hit on a hinged sag half.** Expect no breakout and no jam. Test in Task 3.
2. **Hits at the grid edge or on the floor slab.** Expect no chunk from anchored voxels, and no index past the grid. Test in Task 3.
3. **Many hits on one spot.** The crack ring keeps growing but crush stays small: after 20 hits the wall has a hole, not a tunnel through the room. Test in Task 2.
4. **A quiet (client catch-up) replay.** Expect the same chunks and no chips. Checksum test in Task 3.
5. **A thin wall (one cell).** A heavy hit punches a chunk through, and no body is smaller than `sliver_voxels`. Test in Task 3.

---

### Task 1: Debris garnish

**Files:**
- Modify: `scripts/destruction/voxel_destruction_tuning.gd`, `scripts/destruction/voxel_debris.gd`, `scripts/destruction/voxel_structure.gd` (`_spawn_chips`)
- Test: `tests/test_voxel_damage.gd` (new; same `check()` / `quit(failures)` pattern as `tests/test_voxel_shapes.gd`)

**Interfaces:**
- Produces: `tuning.debris_per_carve` default 8; `VoxelDebris` uses the stone's shader look (or matches the hall's ambient), not a plain `StandardMaterial3D`.

- [ ] Step 1: First confirm the blue chips' cause (systematic-debugging): render one frame with chips only and the hall's `ambient_light_color` set to neutral grey. Record the result in the commit message.
- [ ] Step 2: Failing test `test_chips_capped`: one 35-damage carve on a 1 m stone wall spawns a `VoxelDebris` with `multimesh.instance_count <= 8`.
- [ ] Step 3: Set `debris_per_carve` to 8. Fix the chip material according to Step 1.
- [ ] Step 4: Run all voxel suites. Expect PASS.
- [ ] Step 5: Commit `Debris: 8 chips per hit, lit like the stone`.

### Task 2: Crush and crack

**Files:**
- Modify: `scripts/destruction/voxel_grid.gd` (`carve`), `scripts/destruction/voxel_structure.gd` (`_carve_work`, `_radius_for` at line ~865), tuning
- Test: `tests/test_voxel_damage.gd`

**Interfaces:**
- Produces: tuning `crush_fraction: float = 0.33` (crush radius / today's carve radius) and `crack_ring: float = 1.0` (ring outer radius / today's carve radius). `VoxelGrid.carve(...)` removes only `r * crush_fraction` and sets `CRACKED` out to `r * crack_ring`. Returns `{"removed", "old", "cracked": PackedInt32Array}`.

- [ ] Step 1: Failing tests:
  - `test_crush_small`: a 35-damage hit removes ≤ 15% of the voxels today's carve removes (measure today's first and assert against that number), and marks ≥ 300 voxels `CRACKED`.
  - `test_many_hits_one_spot`: 20 hits at one point leave the wall voxels behind the hit at depth ≥ 0.6 m solid.
- [ ] Step 2: Run. Expect FAIL.
- [ ] Step 3: Implement it in `VoxelGrid.carve`, keeping `carve_jag` for the crater edge.
- [ ] Step 4: Run all suites. `test_voxel_shapes` assertions about hole size may need their hit counts raised. Name each changed assertion in the commit.
- [ ] Step 5: Commit.

### Task 3: Chunk breakout

**Files:**
- Modify: `scripts/destruction/voxel_structure.gd` (new `_breakout(job: Dictionary, center: Vector3, push: Vector3, seed: int) -> void`, called from `_carve_work` after the carve and before the strain solve), `scripts/destruction/voxel_grid.gd` (new `crack_cut(lo: Vector3i, hi: Vector3i, center: Vector3, count: int, seed: int, scale: int) -> Array[PackedInt32Array]`), tuning
- Test: `tests/test_voxel_damage.gd`

**Interfaces:**
- Consumes: the `cracked` index list from Task 2; `_components`, `_fold_slivers`, `_take_island` and `trimmed` (existing).
- Produces: tuning `chunk_count_min: int = 1`, `chunk_count_max: int = 3`, `chunk_force_per: float` (damage for each extra chunk), `spall_depth: float = 0.15` (m), `chunk_push: float`. Each freed part is appended to `job.new_pieces` exactly like an island, with `chips: false`.
- Algorithm: `crack_cut` splits the cracked voxels into `count` noisy Voronoi groups around seeds placed on the hit's face (noise_at, `crack_scale`). A group is freed when `_components` finds no path from it to anchored or uncracked stone that doesn't cross another group. A glancing hit (depth into the wall < `spall_depth`) only frees voxels within `spall_depth` of the face.

- [ ] Step 1: Failing tests:
  - `test_breakout_real_voxels`: after one 35-damage hit, `s.pieces.size()` is between 1 and 3, and every piece voxel's world position was solid in the grid before the hit.
  - `test_breakout_deterministic`: two structures given the same command give equal `checksum()`, and one replays it quiet.
  - `test_no_breakout_hinged`: a hit on a hinged sag half adds no piece.
  - `test_no_breakout_anchored`: a hit on the floor slab frees no anchored voxel.
  - `test_thin_wall_punch`: a 70-damage hit on a 0.4 m wall makes a piece that spans the wall's full depth, and no piece is under `sliver_voxels`.
- [ ] Step 2: Run. Expect FAIL.
- [ ] Step 3: Implement `crack_cut` and `_breakout`.
- [ ] Step 4: Run all suites. Expect PASS, `test_voxel_sag` included.
- [ ] Step 5: Commit.

### Task 4: Cracks weaken strain

**Files:**
- Modify: `scripts/destruction/voxel_strain.gd` (`_count_cell`), tuning
- Test: `tests/test_voxel_damage.gd`, `tests/test_voxel_sag.gd` (must stay green)

**Interfaces:**
- Produces: tuning `cracked_strength: float = 0.5`. A `CRACKED` voxel adds `cracked_strength` instead of 1 to the cell's strength sums (`st`, `ar`, `bm`), not to its mass.

- [ ] Step 1: Failing test `test_wears_down`: hits spaced 0.5 m apart on a free-standing stone column. No single hit drops it, and it bows (`sag_stage > 0`) before it falls, within 12 hits.
- [ ] Step 2: Run. Expect FAIL.
- [ ] Step 3: Implement it in `_count_cell`.
- [ ] Step 4: Run all suites. If `test_voxel_sag` "bows and holds" fails, lower the effect (raise `cracked_strength`) instead of changing the sag test. Report the value.
- [ ] Step 5: Commit.

### Task 5: Measure, clip, document

**Files:**
- Modify: `docs/progress.md`. Create: `changes/chunk-breakout.md`.

- [ ] Step 1: Use godot-optimization. Run the lab headless in the cloud, then on Elijah's PC via Remote Control (check the machine first, run twice). Compare against the Global Constraints budget.
- [ ] Step 2: Render the wall doorway clip (`tools/destruction_lab.sh <out> --schedule=wall --seconds=16 --cam=wall`). Make the half-speed version and the storyboard, and copy all three to `/mnt/project-files/art/previews/walls/`.
- [ ] Step 3: Use verification-before-completion. Re-run every suite and confirm the numbers before reporting.
- [ ] Step 4: Write the changes note (`Changed: Hits now crack real chunks out of walls instead of spraying cubes.`). Add a progress note.
- [ ] Step 5: Commit and push to PR 48.

Feel tuning (one tunable at a time, named) follows Elijah's review and is not a task here.
