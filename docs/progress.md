# Progress

## Works
- M1 step 1 (branch `m1-network-movement`): host/join menu (name + IP, port 7000), versioned join handshake, one walled arena with two spawn points, placeholder capsule players.
- Walk, sprint, jump; third-person camera on mouse and right stick; every control is an input action with keyboard and controller bindings.
- Netcode: host-authoritative movement from client inputs. The client predicts its own movement, compares each host update with what it predicted for that input, and only rewinds and replays on a mismatch over 2 cm, inside the physics tick. Corrections fade out of the visual instead of snapping. The other player is interpolated 100 ms behind.
- Ping for each player in the HUD.
- Headless bot test (host + client on 127.0.0.1, `--bot`): 0 corrections at 0, 100 and 200 ms simulated latency once players stopped colliding with each other.
- Tunables: `data/movement_tuning.tres`, `data/camera_tuning.tres`, `data/net_tuning.tres`.

- Playtest builds: `Build Playtest.bat` (Windows) or `tools/build_windows.sh` makes `build/StandGame-<commit>.zip` with a double-click exe. Menu shows your Tailscale IP with Copy and remembers your name and last join IP. Optional local character pack bundled next to the exe. See `docs/playtest-builds.md`.

- Fight loop, Souls-like pacing at JoJo speed: 3-hit jab chain (LMB / X), heavy that breaks guard (R or RMB / Y), hold-to-barrage with cooldown (E / RB), hold guard (F / LB, blocks from the front), quickstep dash with i-frames (Q / B, back-dash with no stick, cancels an attack's recovery), lock-on toggle (Tab or middle mouse / R3). Stamina for attacks, dashes, sprinting and blocked hits; an empty bar breaks your guard. Swings commit after a few tracking frames. 100 HP, hitstun, knockback, knockout, next round 3 s later, score per player.
- Fight netcode: `FighterSim` (scripts/combat/) steps the fight state from inputs, so the client predicts its own moves exactly like movement and rewinds only when the host disagrees (in bot tests: when it gets hit, when a new round teleports it, and small fixes near the other fighter). The host checks hits with lag compensation: the target is rewound by the attacker's round trip (capped at `lag_comp_max`, 0.15 s) plus the 100 ms interpolation delay. Hits are broadcast to every peer for effects.
- Hits connect at once on the attacker's own screen: spark, placeholder punch sound (made in code until `assets/audio/hit_light.wav`, `hit_heavy.wav`, `block.wav` exist), hitstop and shake. Damage, recoil and blocks follow the host's ruling.
- HUD: your health on the left with stamina under it, opponent on the right, score and round, K.O. and FIGHT! banners, a small lock-on dot on the opponent's chest. The camera slides aside while locked on.
- Players animate with `RigAnimator` driven by fight state (punch timing matches each move's frame data). Fighters stop at each other's body (`personal_space`) but never push.
- Characters: the menu lists every model (character pack, `user://characters/`, built-in) by display name; `Lobby.characters` sends each pick to everyone (`--character=ID` on the command line). `CharacterModel` looks in the character pack next to the exe first. Exports now include `assets/characters/*` (they were left out before, so builds showed capsules).
- All fight numbers: `data/combat/combat_tuning.tres` and one file per move in `data/combat/`.
- Attacks step in: each move has a `lunge` (jabs 0.5 m, third jab 0.7 m, heavy 0.9 m) that carries you forward over its startup and stops at the other fighter's body, so the fist lands on them instead of in the air. Reach and radius were shortened to match, so the range from where you start the swing is about what it was (jab 2.3 m, heavy 2.8 m), but the gap at the moment of impact is much smaller.
- Hamon (M1): hold breathe (C / left trigger) to fill a Hamon meter (50 a second, slow walk, no jumping). A hit cuts it off, and holding past 2.5 s runs you out of breath (1 s before you can breathe again). The meter fades slowly when you stop. Breathe + jab spends 35 on a Hamon strike (15 damage, chips through guard); breathe + heavy spends 70 on the Hamon special (30 damage, breaks guard, big step in). Numbers in `data/combat/combat_tuning.tres` (Hamon group), `hamon_strike.tres`, `hamon_special.tres`. No HUD meter (Elijah: show it as an effect). `HamonFx` (scripts/fx/) draws it on the body: crackle over the skin and ripples at the feet while breathing, burning fists with gold light at 35, crackle up the arms and embers at 70, a trail on Hamon swings and on the hit a flash, light burst, heat-haze shockwave, ripples across the target and current that keeps crawling. The special also flashes the 3-tone impact frame. Look "Mix" (smooth bolts and ripples, cube sparks and debris) is the default; Smooth and Voxel are in `data/fx/hamon_fx_default.tres`. The arena's environment now has glow on (the effect needs it). Clip tool: `tools/hamon_fx_clip.gd`.
- Feet stay planted: `RigAnimator` measures each model's legs and sets the walk/run cycle speed so the planted foot moves back exactly as fast as the body moves forward (before: a fixed formula). Past `max_cadence` the thigh swing widens instead. Legs and hip bob follow their keys tightly while moving. Measured on Dio: average foot slide went from 28-63% of move speed to under 1%; the remaining 8-20% wobble comes from the shape of the leg keys and would need IK to remove.
- Animation quality (branch `claude/anim-quality`): the legs follow the real direction of travel, so strafing and backpedalling under lock-on step sideways and backward instead of playing the forward run (measured foot slide while backpedalling: 8.6 m/s before, under 1 m/s after). Feet plant with two-bone leg IK: a walking foot locks where it lands; standing, feet stay put and take quick steps when the stance moves (turning, attack step-ins, where the back foot drags and the front foot steps ahead); knockback skids them. Punches start in the hips and finish in the arm (`punch_lead`), the heavy has its own coiled wind-up, the forearm stretches on the frame before the hit, and the upper body follows through a spring so it overshoots and settles. New poses: dash (lean and swept-back arms; backstep leans back), jump (tuck rising, reach falling, landing dip), blocked-hit shove, heavier hit recoil with a hitstop shiver. Locked on, fighters look at each other: the head aims at the opponent from wherever the chest is (neck limits 70° yaw, 35° pitch) and the chest turns up to 25°; other players look at their nearest opponent within 12 m, since their lock-on isn't sent. All numbers in `data/animation/rig_animation_default.tres`. Review clip: `tools/anim_clip.gd` (records the same moves on any branch; `CLIP_SLIDE=1` prints foot slide per move).

## How to run
- Friends: unzip a playtest build and run `StandGame.exe` (see `docs/playtest-builds.md`).
- Editor: open the project in Godot 4.8 and press Play, twice if you want two windows (Debug > Customize Run Instances can launch two).
- Command line (after `--`): `--host`, `--join=IP`, `--name=NAME`, `--character=ID`, `--sim-latency=MS` (set on both instances for that much round trip), `--bot` (locks on, closes in and throws every move), `--net-debug` (prints large corrections and missed hits).
- Tests: `godot --headless --import`, then `godot --headless --script res://tests/run_tests.gd`.

## Decisions
- Players don't physically block each other (collision layer 2, mask 1 = world only). Hard player-to-player collision made the client's prediction disagree with the host (up to 1 m corrections), because the client sees the other player slightly in the past. A soft push-apart can be added later if bodies overlapping looks wrong.
- Players are spawned by RPC from the arena, not MultiplayerSpawner, so a client never receives a spawn before its arena has loaded.

## Next
- Playtest the fight test with two machines and tune feel from `data/combat/`.
- Elijah to try the Hamon effect in game; then a breathing pose.
- Soft push-apart if fighters overlapping looks wrong.

## Known bugs
- Not yet tested on two real machines or with a controller.
- Lunging into someone at 200 ms gives small (0.1-0.24 m, smoothed) corrections, because the client sees the other fighter slightly in the past and stops its step at a different spot. Same kind as walking into them.
