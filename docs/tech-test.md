# M1b Voxel Tech Test

Status: **all measurements done, including GPU on Elijah's PC.** Decision from Elijah still needed (see the end).

Prototype: `prototypes/voxel_test/` (its own Godot project, separate from the game). Raw results: `prototypes/voxel_test/results/*.json`.

## Short answer

Voxels work. On Elijah's PC (Ryzen 5 7600X, RX 7900 XT) the destructible room at the art target of **0.05 m world voxels and 0.03 m characters runs at about 300 FPS with 200 zombies**, using only GDScript. Hits show up in about 10 ms. The worst single frames during heavy destruction were 35 to 45 ms; p99 frames were about 13 ms.

The weak spot is meshing speed in GDScript. On a slow 4-thread machine (the cloud test box) 0.05 m hitches badly, with frames up to about 150 ms. Voxel Tools' C++ mesher is about 17x faster on the same chunks, so it is the fix if weaker friend PCs or bigger areas struggle.

Hordes of 200 are fine if zombies move kinematically and are drawn with MultiMesh. They are not fine as physics bodies. Network cost is small. Rigid-part voxel characters animate cheaply; the look needs your eyes.

**Recommendation:** keep voxels at 0.05 m (world) and 0.03 m (characters), stay GDScript-only for now, and keep Voxel Tools as the planned fallback. Revisit when the M3 open area exists (bigger worlds load slower: the room takes 1.2 s to build at 0.05 m) or if a friend's PC hitches while hosting. Keep 200 kinematic zombies as the horde target.

## What was built

- Destructible room: 8 x 4 x 8 m interior, 30 cm walls (brick behind plaster), wood floor, two concrete pillars, crates, a window. Per-voxel colour noise (3 shades per material) so greedy meshing gets a realistic, not best-case, workload.
- Greedy mesher in GDScript, chunked (16^3 or 32^3), remeshing on worker threads, concave collision per chunk.
- Hits carve a sphere. After every hit a connectivity search finds pieces that no longer reach the ground; those become falling rigid-body debris instead of floating in the air.
- Zombies: six rigid voxel parts each, drawn with one MultiMesh per part (6 draw calls for the whole horde), steering toward the nearest player with grid-based separation. Optional physics-body mode for comparison.
- Animated hero: rigid voxel parts with a walk, a menacing pose and a barrage (alternating punches plus six afterimage arms).
- Network: ENet listen server. The host decides every hit and sends "carve at P, radius R" (reliable); every peer applies the same edit locally. Zombies go out in an 8-byte-per-zombie snapshot at 20 Hz. Late joiners get the full hit log (16 bytes per hit) and replay it.
- Scripted benchmark: two bots circle the room punching a wall every 0.25 s, barrage (14 hits a second) for 2 s every 10 s and pose, while zombies step through 0, 50, 200.

## Test machines

1. **Dragon (Elijah's PC):** Ryzen 5 7600X (6 cores / 12 threads), Radeon RX 7900 XT, 32 GB DDR5, Windows 10, Godot 4.8 Forward+ on Vulkan, windowed, VSync off. These are the real numbers.
2. **Cloud container:** everything else below comes from a cloud container: 4-thread Intel Xeon at 2.1 GHz, no GPU, Godot 4.8 headless. They measure CPU cost (meshing, collision, simulation, network). They do **not** measure rendering. The headless loop runs at about 144 Hz, so average frame times sit near 7 ms and the useful columns are the p99 and max (hitches). It is a good stand-in for a weak host PC.

## Results

### Real PC (Dragon), GDScript mesher, threaded remesh

| Setup | Zombies | Avg FPS | Frame p99 | Frame max | Hit until visible (avg / max) | Main thread per hit (avg / max) |
| --- | --- | --- | --- | --- | --- | --- |
| 0.10 m world, 0.05 m hero | 0 / 50 / 200 | 1370 / 858 / 484 | 1.4 / 1.7 / 3.7 ms | 27 / 25 / 17 ms | 6 to 8 / 37 ms | 1.2 to 1.5 / 3.6 ms |
| 0.05 m world, 0.03 m hero, 0.05 m zombies | 0 / 50 / 200 | 605 / 428 / 307 | 10 / 13 / 13 ms | 39 / 35 / 45 ms | 10 to 15 / 59 ms | 3.3 to 4.6 / 17 ms |
| Host, 0.10 m (two windows on one PC) | 0 / 50 / 200 | 788 / 760 / 350 | 8.3 / 1.9 / 8.3 ms | 27 / 17 / 61 ms | 7 to 8 / 40 ms | 1.4 to 2.0 / 19 ms |
| Client, 0.10 m (same PC) | 50 / 200 / 200 | 826 / 772 / 421 | 8.3 / 2.8 / 8.3 ms | 17 / 17 / 61 ms | 7 to 10 / 46 ms | 1.6 to 2.6 / 18 ms |

- 0.05 m room: 210k triangles, 1.2 s to build at load. 0.10 m room: 53k triangles, 0.26 s.
- The host and client runs shared one CPU and GPU, so their spikes (61 ms max) are partly from that. The client joined 3 s late, so its stages are shifted (first stage already had 50 zombies).
- Host and client worlds matched byte for byte at the end of the run.

### Meshing: GDScript vs Voxel Tools (same chunks, 16^3)

| World voxel | Chunks | Triangles | GDScript mesh | Voxel Tools mesh | Speed-up | Collision build (both) |
| --- | --- | --- | --- | --- | --- | --- |
| 0.10 m | 108 | 53k | 372 ms | 23 ms | 16.5x | 69 ms |
| 0.05 m | 726 | 210k | 1,678 ms | 92 ms | 18.3x | 225 ms |

Voxel Tools v1.7 (module build on Godot 4.7.2), `VoxelMesherCubes` with greedy meshing and a palette. Triangle counts match within 1%, so the GDScript mesher is correct and the gap is pure speed. Collision shapes cost the same either way, so after switching meshers collision becomes the biggest per-hit cost.

### Destruction while playing (GDScript mesher, threaded remesh)

These are the weak-machine numbers (cloud container). Per hit, main thread = carve + debris search + queueing. Apply = creating the new mesh and collision on the main thread. Latency = hit until the hole is visible.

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
| 200 | 268 to 273 kbit/s | about 10 kbit/s |

- At 200 zombies the snapshot was 1,662 bytes, above ENet's 1,392-byte MTU (Godot warned about packet loss). Fixed: snapshots now split into parts of 150 zombies (1,208 bytes). Same bandwidth, no warning, host and client still match.
- Destruction itself is almost free on the wire: each hit is one small reliable message. About 8 hits a second plus player state stays near 10 kbit/s.
- Late join: 16 bytes per hit in the log. Replaying 11 hits took 38 ms. A badly damaged world (1,000 hits) would be 16 KB.
- **Determinism checked:** after about 230 hits, including debris splitting off, the host and client voxel grids were byte-identical (hash match). Sending hit events instead of voxel data works.
- Debris pieces are simulated separately on each peer (cosmetic). If debris ever needs to hurt players, the host must sync it.

## Not tested yet

- Host and client on two separate PCs over Tailscale (only tested as two windows on one PC).
- A weaker PC as host. The cloud box suggests 0.05 m would hitch there without Voxel Tools.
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

Decided 2026-12-14: stay GDScript only. Voxel Tools stays a fallback for later; no full Voxel Tools port for now.

Still open:


1. Go with 0.05 m world voxels and 0.03 m characters, GDScript only, with Voxel Tools as the fallback if a friend's PC or the M3 open area struggles? (Recommended.) The alternative is 0.10 m voxels, which is lighter everywhere but twice as coarse as the art direction.
2. Horde target: 200 kinematic zombies ran at about 300 FPS on your PC at 0.05 m. Keep 200?
3. Character look: play the prototype, press E (pose) and Q (barrage), and say whether rigid voxel parts look good enough.
