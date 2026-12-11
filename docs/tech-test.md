# M1b Voxel Tech Test

Status: **CPU, editing and network numbers done. GPU frame rate on a real PC still to measure.** Decision from Elijah still needed (see the end).

Prototype: `prototypes/voxel_test/` (its own Godot project, separate from the game). Raw results: `prototypes/voxel_test/results/*.json`.

## Short answer

Fine voxels with destruction work in Godot, but **not with a mesher written in GDScript at the art target of 0.05 m world voxels**. At 0.1 m the GDScript version is playable with small hitches. At 0.05 m it hitches badly (frames up to 130 to 150 ms on every few hits). Voxel Tools' C++ mesher is about 17x faster on the exact same chunks, which removes the main problem.

Hordes of 200 are fine if zombies move kinematically and are drawn with MultiMesh. They are not fine as physics bodies. Network cost is small. Rigid-part voxel characters animate cheaply and the pose and barrage read well, but the look needs your eyes.

**Recommendation:** keep voxels. Allow Voxel Tools as the one exception to "GDScript only" (it is an engine add-on; all gameplay code stays GDScript). Keep 200 kinematic zombies as the horde target for now.

## What was built

- Destructible room: 8 x 4 x 8 m interior, 30 cm walls (brick behind plaster), wood floor, two concrete pillars, crates, a window. Per-voxel colour noise (3 shades per material) so greedy meshing gets a realistic, not best-case, workload.
- Greedy mesher in GDScript, chunked (16^3 or 32^3), remeshing on worker threads, concave collision per chunk.
- Hits carve a sphere. After every hit a connectivity search finds pieces that no longer reach the ground; those become falling rigid-body debris instead of floating in the air.
- Zombies: six rigid voxel parts each, drawn with one MultiMesh per part (6 draw calls for the whole horde), steering toward the nearest player with grid-based separation. Optional physics-body mode for comparison.
- Animated hero: rigid voxel parts with a walk, a menacing pose and a barrage (alternating punches plus six afterimage arms).
- Network: ENet listen server. The host decides every hit and sends "carve at P, radius R" (reliable); every peer applies the same edit locally. Zombies go out in an 8-byte-per-zombie snapshot at 20 Hz. Late joiners get the full hit log (16 bytes per hit) and replay it.
- Scripted benchmark: two bots circle the room punching a wall every 0.25 s, barrage (14 hits a second) for 2 s every 10 s and pose, while zombies step through 0, 50, 200.

## Test machine and limits

All numbers below come from a cloud container: 4-thread Intel Xeon at 2.1 GHz, no GPU, Godot 4.8 headless. They measure CPU cost (meshing, collision, simulation, network). They do **not** measure rendering. The headless loop runs at about 144 Hz, so average frame times sit near 7 ms and the useful columns are the p99 and max (hitches). A gaming PC will be faster on CPU, and rendering cost is unknown until the benchmark runs on Elijah's PC.

## Results

### Meshing: GDScript vs Voxel Tools (same chunks, 16^3)

| World voxel | Chunks | Triangles | GDScript mesh | Voxel Tools mesh | Speed-up | Collision build (both) |
| --- | --- | --- | --- | --- | --- | --- |
| 0.10 m | 108 | 53k | 372 ms | 23 ms | 16.5x | 69 ms |
| 0.05 m | 726 | 210k | 1,678 ms | 92 ms | 18.3x | 225 ms |

Voxel Tools v1.7 (module build on Godot 4.7.2), `VoxelMesherCubes` with greedy meshing and a palette. Triangle counts match within 1%, so the GDScript mesher is correct and the gap is pure speed. Collision shapes cost the same either way, so after switching meshers collision becomes the biggest per-hit cost.

### Destruction while playing (GDScript mesher, threaded remesh)

Per hit, main thread = carve + debris search + queueing. Apply = creating the new mesh and collision on the main thread. Latency = hit until the hole is visible.

| Setup | Main thread per hit (avg / max) | Apply (avg / max) | Latency (avg / max) | Frame p99 | Frame max |
| --- | --- | --- | --- | --- | --- |
| 0.10 m, 16^3 chunks | 3 / 22 ms | 4 to 6 / 18 ms | 22 to 31 / 95 ms | 13 to 15 ms | 20 to 40 ms |
| 0.05 m, 16^3 chunks | 7.5 to 9.6 / 27 ms | 6 to 9 / 33 ms | 38 to 61 / 262 ms | 38 to 83 ms | 133 to 149 ms |
| 0.05 m, 32^3 chunks | 13 / 44 ms | 17 to 55 / 482 ms | 147 to 398 / 3,477 ms | 98 to 133 ms | 135 to 148 ms |

- 16^3 chunks beat 32^3 clearly for destruction. Use 16.
- The debris (connectivity) search costs 1 to 3 ms per hit at 0.10 m and up to 14 ms at 0.05 m in GDScript.
- A barrage carving 14 times a second is the worst case. At 0.05 m it can't keep up in GDScript.

### Zombies (0.10 m world, kinematic, MultiMesh)

| Zombies | Simulation (avg / max) | Animation upload (avg) | Draw calls for horde |
| --- | --- | --- | --- |
| 50 | 0.3 / 1.8 ms | 0.35 ms | 6 |
| 200 | 1.2 to 1.4 / 5.5 ms | 1.1 to 1.4 ms | 6 |

The same 200 zombies as `CharacterBody3D` against the voxel collision: frames go to about 133 ms (7.5 FPS) with both Godot Physics and Jolt. At 0.05 m even 50 physics zombies collapse with Jolt. **Zombies must move on the voxel grid directly (sample the grid for floor and walls), not as physics bodies.**

### Characters

| Model | Voxel size | Voxels | Triangles | Build once |
| --- | --- | --- | --- | --- |
| Hero | 0.05 m | 1,212 | 742 | 3 to 6 ms |
| Hero | 0.03 m | 6,324 | 1,746 | 10 ms |
| Zombie | 0.10 m | 181 | 316 | 1 ms |
| Zombie | 0.05 m | 1,202 | 912 | 3 ms |

Rigid-part animation never remeshes, so a pose or barrage costs the same as any other animated model. Even 0.03 m characters are cheap. The visual catch: rigid parts show gaps and overlaps at shoulders and hips when limbs swing far. Fixes are art-side (overlapping joint blocks, more parts) or skinning the voxel mesh, which bends voxels and loses the crisp look. This needs Elijah to look at it in motion.

### Network (host + client on 127.0.0.1, 0.10 m, 20 Hz snapshots)

| Zombies | Host upload per client | Client upload |
| --- | --- | --- |
| 0 | 10 kbit/s | 8 to 10 kbit/s |
| 50 | 77 kbit/s | about 10 kbit/s |
| 200 | 268 kbit/s | about 10 kbit/s |

- Destruction itself is almost free on the wire: each hit is one small reliable message. About 8 hits a second plus player state stays near 10 kbit/s.
- Late join: 16 bytes per hit in the log. Replaying 11 hits took 38 ms. A badly damaged world (1,000 hits) would be 16 KB.
- **Determinism checked:** after about 230 hits, including debris splitting off, the host and client voxel grids were byte-identical (hash match). Sending hit events instead of voxel data works.
- Debris pieces are simulated separately on each peer (cosmetic). If debris ever needs to hurt players, the host must sync it.

## Not tested yet

- **Frame rate with a real GPU** (host and client). Needs a run on Elijah's PC (instructions below).
- Simulated latency (100 / 200 ms). Destruction is reliable events, so latency only delays holes, but it should still be checked.
- Rooms with ceilings and multiple floors (more collapse, bigger debris searches).
- World repair on rest. Should be cheap: reload the original grid and clear the hit log.
- Zombies pathing through holes the players make.
- Voxel Tools' own terrain node (`VoxelTerrain`), which also threads collision building and has networking helpers. Only its mesher was compared.

## Running the prototype

From `prototypes/voxel_test/` with Godot 4.8:

```
godot --path .                                   # play solo: WASD, LMB punch, Q barrage, E pose, 1-4 zombie count
godot --path . -- --host                          # host on port 7000
godot --path . -- --join=127.0.0.1                # join
godot --path . -- --bench --stages=0,50,200       # benchmark, writes user://bench_solo.json
godot --path . -- --bench --voxel-size=0.05 --char-voxel-size=0.03 --zombie-voxel-size=0.05
```

Benchmark JSON lands in the Godot user folder for "Voxel Tech Test (M1b)" (on Windows: `%APPDATA%\Godot\app_userdata\Voxel Tech Test (M1b)`).

## Decisions for Elijah

1. Allow Voxel Tools (C++ add-on) as the one exception to "GDScript only"? Without it, the world has to stay at 0.10 m voxels, twice as coarse as the art direction's 0.05 m.
2. World voxel size: 0.05 m (needs Voxel Tools) or 0.10 m.
3. Horde target: 200 kinematic zombies looks fine on CPU and network. Confirm after the GPU run.
4. Character look: play the prototype, press E (pose) and Q (barrage), and say whether rigid voxel parts look good enough.
