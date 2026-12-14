# Progress

## Works
- M1 step 1 (branch `m1-network-movement`): host/join menu (name + IP, port 7000), versioned join handshake, one walled arena with two spawn points, placeholder capsule players.
- Walk, sprint, jump; third-person camera on mouse and right stick; every control is an input action with keyboard and controller bindings.
- Netcode: host-authoritative movement from client inputs. The client predicts its own movement, compares each host update with what it predicted for that input, and only rewinds and replays on a mismatch over 2 cm, inside the physics tick. Corrections fade out of the visual instead of snapping. The other player is interpolated 100 ms behind.
- Ping for each player in the HUD.
- Headless bot test (host + client on 127.0.0.1, `--bot`): 0 corrections at 0, 100 and 200 ms simulated latency once players stopped colliding with each other.
- Tunables: `data/movement_tuning.tres`, `data/camera_tuning.tres`, `data/net_tuning.tres`.

- Playtest builds: `Build Playtest.bat` (Windows) or `tools/build_windows.sh` makes `build/StandGame-<commit>.zip` with a double-click exe. Menu shows your Tailscale IP with Copy and remembers your name and last join IP. Optional local character pack bundled next to the exe. See `docs/playtest-builds.md`.

## How to run
- Friends: unzip a playtest build and run `StandGame.exe` (see `docs/playtest-builds.md`).
- Editor: open the project in Godot 4.8 and press Play, twice if you want two windows (Debug > Customize Run Instances can launch two).
- Command line (after `--`): `--host`, `--join=IP`, `--name=NAME`, `--sim-latency=MS` (set on both instances for that much round trip), `--bot` (walks in circles), `--net-debug` (prints large corrections).
- Tests: `godot --headless --import`, then `godot --headless --script res://tests/run_tests.gd`.

## Decisions
- Players don't physically block each other (collision layer 2, mask 1 = world only). Hard player-to-player collision made the client's prediction disagree with the host (up to 1 m corrections), because the client sees the other player slightly in the past. A soft push-apart can be added later if bodies overlapping looks wrong.
- Players are spawned by RPC from the arena, not MultiplayerSpawner, so a client never receives a spawn before its arena has loaded.

## Next
- Wire `CharacterPack.resolve()` into `CharacterModel` once the model loader (PR 6) merges.
- M1 step 2: dash with cooldown and hard lock-on.
- Then hand-to-hand moves (light combo, heavy, block, guard break) on a data-driven move system.

## Known bugs
- None known. Not yet tested on two real machines or with a controller.
