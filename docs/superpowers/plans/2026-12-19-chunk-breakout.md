# Chunk Breakout Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** A hit crushes a small crater and adds stress to the stone around it. Stress opens cracks that run along organic, irregular borders (never the voxel grid) and grow across hits. A chunk of the wall's own voxels breaks off wherever cracks join up and cut it free: there is no fixed chunks-per-hit number. Cracked stone weakens the strain solver, so damage builds up and fails gradually. Summoned debris drops from 70 cubes per hit to about 8.

**Architecture:** Every change lives inside the existing host-command pipeline (`CMD_CARVE` → `_carve_work` on a worker → strain solve → islands → meshing → `_commit`). Each structure has one fixed crack pattern: the borders of a noisy 3D Voronoi field seeded once per structure (like grain or mortar lines in the stone). A hit adds stress to a per-voxel stress field that falls off with distance. Where stress passes a threshold on a crack border, that border voxel opens. Because every hit opens the same borders, cracks from separate hits join into one network. Any region the opened borders fully enclose is cut free and goes down the existing island path, so meshing, colliders and spawning stay the same. Weakness rides on the existing `VoxelGrid.CRACKED` bit, which strain reads in `_count_cell`.

**Tech Stack:** Godot 4.8, GDScript (static typing), Jolt physics, headless tests (`godot --headless --script res://tests/<file>.gd`).

**Spec:** Claude Doc "Destruction plan: real chunks, better damage" (https://claude.ai/artifact/93LwhYEag3a79X8PAgvdpG). The executor reads both.

## Global Constraints

- All numbers are tunables in `scripts/destruction/voxel_destruction_tuning.gd` (`@export`), never hardcoded.
- Everything is derived from the host command and its seed: host and client checksums must match (`VoxelStructure.checksum()`).
- Hinged sag halves keep clean edges: no breakout or interlock on pieces with a hinge.
- Debris: at most about 8 chips per hit, coloured and lit like the stone.
- Cracks follow organic borders (noisy Voronoi), never cell or voxel grid lines. No fixed chunk count: chunks form only where cracks enclose a region (Elijah, 2026-12-19).
- **Acceptance (Elijah, 2026-12-19):** punching one spot opens a walkable hole after about one heavy (`heavy.tres`, 18 damage) or one jab combo (`jab_1..3`, 6 + 6 + 10). Measured on the east wall's thickness (`WALL_T` 0.6 m stone): afterwards a player capsule passes through the wall at that spot. Today's crater from a heavy is about 0.02 m³; a doorway through 0.6 m is about 0.8 m³ (about 40x), so this has to come from breakout freeing big pieces, not from the crush.
- Damage is dramatic, anime-scale, for all stone, columns included (Elijah, 2026-12-19). "Gradual" means a column that has lost about half its cross-section cracks and gives way under the load it can no longer carry, over a few seconds after the hits. It does not mean columns resist hits.
- A mild, tunable split (Elijah: "a little split is good"): stone carrying load is somewhat tougher than stone that only holds itself up. Tuning `load_toughness: float = 1.5` multiplies `crack_open` for voxels in cells whose strain load is above `load_toughness_from: float = 0.3` of their strength. 1.0 = no split.
- Chunks stay for the round as rubble (existing freeze-to-rubble). Opened cracks show as visible dark lines on the surface (default; Elijah didn't object).
- Budget on Elijah's PC (all_columns lab, 2 runs): worst frame < 33 ms, p95 < 16.7 ms, median hit-to-break < 200 ms, slowest hit-to-break no worse than 598 ms, peak bodies ≤ 120.
- The gallery bay must still "bow, hold, and more damage drops it" (`tests/test_voxel_sag.gd` stays green).
- Lab only: the arena still spawns no voxel structures.
- Each task ends with all four voxel suites + `tests/run_tests.gd` green, then a commit on `claude/voxel-walls`.

## Review Focus

1. **A hit on a hinged sag half.** Expect no breakout and no jam. Test in Task 3.
1b. **Cracks along the grid.** Open crack voxels must not line up with 40 cm cell faces. Test in Task 2: under 20% of opened crack voxels may sit on a cell-face plane.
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
- Produces:
  - Tuning: `crush_fraction: float = 0.33` (crush radius / today's carve radius), `stress_reach: float = 3.0` (stress falloff radius / crush radius), `crack_open: float = 1.0` (stress at which a border voxel opens), `crack_cell: float = 0.25` (m, Voronoi cell size), `crack_width: float = 0.6` (voxels, border thickness).
  - `VoxelGrid.stress: PackedFloat32Array` (per voxel), plus a `crack_seed: int` fixed per structure.
  - `static func VoxelGrid.on_crack_border(x: int, y: int, z: int, seed: int, cell: float, width: float) -> bool`: true when F2 − F1 of the noisy Voronoi distance is under `width`.
  - `VoxelGrid.carve(...)` removes only `r * crush_fraction`, adds stress out to `r * crush_fraction * stress_reach`, and opens border voxels whose stress passes `crack_open`: they are removed and their neighbours are set `CRACKED`. Returns `{"removed", "old", "opened": PackedInt32Array}`.

- [ ] Step 1: Failing tests:
  - `test_crush_small`: a 35-damage hit removes ≤ 15% of the voxels today's carve removes (measure today's first and assert against that number).
  - `test_cracks_organic`: after 6 hits, under 20% of opened voxels lie on a 40 cm cell-face plane, and the opened set is not a single straight line (its bounding box is ≥ 3 voxels in two axes).
  - `test_cracks_join`: two hits 0.5 m apart open more border voxels between them than either hit alone.
  - `test_many_hits_one_spot`: 20 hits at one point leave the wall voxels behind the hit at depth ≥ 0.6 m solid.
- [ ] Step 2: Run. Expect FAIL.
- [ ] Step 3: Implement it in `VoxelGrid.carve`, keeping `carve_jag` for the crater edge.
- [ ] Step 4: Run all suites. `test_voxel_shapes` assertions about hole size may need their hit counts raised. Name each changed assertion in the commit.
- [ ] Step 5: Commit.

### Task 3: Chunk breakout

**Files:**
- Modify: `scripts/destruction/voxel_structure.gd` (new `_breakout(job: Dictionary, opened: PackedInt32Array, push: Vector3) -> void`, called from `_carve_work` after the carve and before the strain solve), tuning
- Test: `tests/test_voxel_damage.gd`

**Interfaces:**
- Consumes: `opened` from Task 2; `_components`, `_fold_slivers`, `_take_island` and `trimmed` (existing).
- Produces: tuning `chunk_max_voxels: int = 9000` (big enough for a doorway panel of 0.7 × 1.9 × 0.6 m ≈ 6400 voxels; larger freed regions are left to the strain solver) and `chunk_push: float`. Each freed part is appended to `job.new_pieces` exactly like an island, with `chips: false`.
- Algorithm: flood-fill the solid voxels within `stress_reach` of the hit, without crossing removed or opened voxels. A component that touches no anchored voxel and no solid voxel outside that region is enclosed, so it is cut free. A component under `sliver_voxels` folds into its neighbour (`_fold_slivers`). There is no count cap: the crack network decides.

- [ ] Step 1: Failing tests:
  - `test_breakout_real_voxels`: hits on one spot until a piece forms (≤ 8 hits). Every piece voxel's world position was solid in the grid before the first hit.
  - `test_first_jab_no_chunk`: one 6-damage hit (jab_1) on a fresh 0.6 m wall makes no piece, but opens some cracks.
  - `test_walkable_hole_heavy`: one 18-damage hit at 1.2 m height on a fresh 0.6 m stone wall (4 m wide, 3 m tall, anchored at the floor and top), then 3 s of settling. Afterwards a capsule the player's size, swept straight through the wall at the hit point, touches no solid voxel and no piece.
  - `test_walkable_hole_combo`: the same with three hits on one spot (6, 6, 10), 0.3 s apart.
  - `test_column_big_bite`: one 18-damage hit on a 0.8 m stone column under load removes or frees at least 20% of its cross-section at the hit height, and a jab combo on the same spot at least 25%.
  - `test_split_is_mild`: the same heavy on the 0.6 m free-standing wall frees at least 1.5 times as many voxels as on the loaded column, and setting `load_toughness` to 1.0 brings the two within 20% of each other.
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

- [ ] Step 1: Failing test `test_half_cut_column_fails`: cut about half a loaded column's cross-section at 1.2 m (two heavies on one side). With no more hits, creep cracks it within 5 s and it falls within 10 s, visibly bowing or cracking first (`sag_stage > 0` or opened cracks grow between creep steps). A column cut by only 20% stands for 20 s.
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
- [ ] Step 4: Write the changes note (`Changed: Hits now crack the stone, and chunks of the wall itself break off where the cracks meet, instead of spraying cubes.`). Add a progress note.
- [ ] Step 5: Commit and push to PR 48.

Feel tuning (one tunable at a time, named) follows Elijah's review and is not a task here.
