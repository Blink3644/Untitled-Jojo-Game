# Project: Stand Game (working title)

## What This Is
A personal 3D multiplayer action game inspired by JoJo's Bizarre Adventure, made for me and a few friends. It will never be published or sold. You start in Part 1 (Hamon and hand-to-hand), then a bloodline time skip leads to the Stand era. Claude Code writes almost all of the code; I playtest and give feedback on feel. Small and polished beats big and unfinished.

## Tech Stack
- Godot 4 (latest stable), GDScript only
- Multiplayer: Godot high-level multiplayer (ENetMultiplayerPeer, RPCs, MultiplayerSpawner, MultiplayerSynchronizer)
- Personal worlds: each player hosts their own world (listen server). The host is authoritative for hits, damage, health, cooldowns, stat growth and world destruction. Clients send inputs and play effects.
- Friends connect over Tailscale or a port-forwarded host IP. Default port 7000.
- Art style: fine, Teardown-level voxels with a destructible world, pending the voxel tech test (M1b). Use placeholder capsules in M1.
- Assets: glTF (.glb) models and animations.
- Input: mouse + keyboard and controller, both first-class. Use Godot input actions for every control, so each one works on both.
- Targeting: hard lock-on.

## Current Milestone
**M1: Two-player hand-to-hand + Hamon duel.**
- Host or join from a simple menu (name + IP field)
- One small arena, two players, third-person camera
- Movement: walk, sprint, jump, dash with cooldown, hard lock-on
- Hand-to-hand: light combo, heavy attack, block, guard break
- Hamon: breathing meter (hold to charge, interrupted by hits), one Hamon-charged strike, one Hamon special
- Health bars, knockout, respawn
- Hit feedback: hitstop, screen shake, knockback, hit flash, damage numbers

Done when: a host and a client on two machines fight with no visible desync, and I sign off on feel. Finish and polish M1 before starting anything on the roadmap below.

## Roadmap (later, in order)
- M1b Voxel tech test: destructible room, 50 then 200 voxel zombies, one animated voxel character. Report to `docs/tech-test.md`. If voxels don't work, we switch approach
- M2 Character + world save split, character creation (main or original character, personality traits), six character grades with grow-by-doing, start logging trait and awakening data
- M3 Part 1 open area (Joestar Mansion grounds, Ogre Street, roads): zombie enemies, day/night, rest points and the death penalty, money, shops, trading
- M4 Part 1 story missions, Zeppeli Hamon kit, poses
- M5 Vampire path (sunlight, feeding, small minion squads, cure quest)
- M6 Horde system: hundreds of minions with a stress test
- M7 Bloodline time skip: inheritance, money and assets across the skip, cross-era visits
- M8 Part 2 era: Caesar and Lisa Lisa kits, Pillar Men raid bosses
- M9 Pillar Man path
- M10 Part 3 era: Stand combat with the first canon Stands
- M11 Stand Awakening (`docs/stand-awakening.md`)
- M12 Stand evolutions
- M13 Part 4 era with a second awakening

All design decisions: `docs/game-design.md`, organized by milestone. Before starting a milestone, read the Global Rules and that milestone's section. Ask me about anything listed under Open Questions.

## Netcode Rules
- The host is authoritative. Clients send inputs, never results.
- Clients predict their own movement and play their own attack startup animations immediately, so controls never feel delayed.
- The host does hit detection with lag compensation: rewind targets by the attacker's latency (capped at ~150 ms) before checking hits.
- Hits, damage and hitstop are confirmed by the host and broadcast; clients reconcile smoothly, never by snapping.
- Show each player's ping in the HUD.
- Test multiplayer with two local instances (host + client on 127.0.0.1), and test every combat change with simulated latency of 100 ms and 200 ms as well as zero.
- Version every save format and network message from the start.
- Network compatibility needs no hand-bumped number: `NetFingerprint` (scripts/net/) hashes the game's scripts, scenes and data, and a join is refused when host and client differ. Never add a protocol version constant back.

## Code Conventions
- Static typing everywhere (`var hp: int`, typed function returns)
- snake_case files, functions and variables; PascalCase class_name and nodes
- Moves are data-driven (damage, startup, active, recovery, cooldown, knockback). Hamon, vampire, Pillar Man and Stand moves share one move system.
- Each Stand is its own scene + script extending a shared `Stand` base class, and gets a trait profile as soon as it is implemented
- All combat and growth numbers live in Resource files under `data/`. Code reads them and never hardcodes them, so feel can be tuned without touching logic.
- Use signals for UI and effects. Gameplay state changes happen on the host only.
- Validate every client RPC on the host (range, cooldown, alive), then broadcast results.
- Keep scenes small and composed; prefer child nodes and components over deep inheritance.

## Combat Feel Rules
- Inputs respond on the first frame; buffer inputs for ~100 ms
- Every hit gets hitstop (start ~60 ms) and a sound placeholder
- Moves have readable startup and punishable recovery
- Blocking reduces damage and is broken by specific guard-break moves
- When I say something "feels off," change one tunable at a time and tell me which value changed

## Standing Rules (from Elijah, the owner)
- Priorities: 1. quality, 2. token efficiency. Never trade the first for the second. The "Token Efficiency" section below has the how.
- Diagnose first, always: when something looks wrong, work out WHY, tell Elijah the diagnosis and the fix you'd make, then wait for his OK before changing anything.
- Use installed skills wherever they fit: `godot-optimization` (perf, destruction), `systematic-debugging` (any bug), `code-review` (before a PR), `verification-before-completion` (before saying "done"). Starting a thread with the right skill named is part of the job.
- Fresh threads: new work starts in a new thread with a short carried-over summary, not on top of a long one.
- Reviews are lean: one full-speed clip, one half-speed clip and one storyboard (key frames), numbers before renders. Onion skins are optional and never the main visual. Elijah often reviews on an iPhone, so keep images readable small.
- Every move or animation change: read `docs/animation-guide.md` first, compare against mocap (`/mnt/project-files/mocap/README.md`), run the anim lint (`lint=1`), measure the real contact height with `tools/clip.sh`, and make the `hit_zones` tag and flinch match it. Report the numbers with the review. Animation takes several rounds, so catch problems before he sees it.
- Learning rule: when a mistake or fix teaches something, add a row to the mistakes table in `docs/animation-guide.md` (or the relevant doc) before finishing the thread.
- Destruction goal: procedural, emergent destruction like THE FINALS. Columns bow deep and crack realistically, driven by load and stress, never scripted.
- Git: one `claude/<feature>` branch per piece of work, PR into `main`, assign Elijah as reviewer. Ask before adding systems, packages or addons. Keep `project.godot` edits minimal and name each one. Docs, tool and test PRs skip the `changes/` note.

## Workflow
- Before coding a feature, state the plan in a few bullets and the files you will touch
- After changes, run the project headless (`godot --headless`) to catch script errors, and run tests in `tests/`
- Commit after each working step with a clear message
- End each session by updating `docs/progress.md`: what works, what's next, known bugs
- Every PR a player could notice adds a note file in `changes/` (one plain sentence per line, `New:` / `Changed:` / `Fixed:`; see `changes/README.md`). Releases turn these into the in-game "What's new" card

## Token Efficiency
Elijah wants every session lean. Docs and tooling rules, not gameplay.
- Start cloud sessions with `eval "$(tools/cloud_setup.sh)"` (Godot cached in `/mnt/project-files/cache/`, models staged, project imported once). Don't set these up by hand.
- Numbers before pixels: run the headless tests, the `[contact]` check and `lint=1` first. Render only after they pass, and fix what they flag before showing anything.
- One review = one full-speed clip + one half-speed clip + one storyboard (Elijah asked for full speed too, 2026-12-18). Skip onion skins and extra variants unless asked. Look at the storyboard image once; open the videos only if motion between key frames is in question.
- Read line ranges (`Read` with offset/limit, or `grep -n` first), never whole big files. `docs/progress.md` and `docs/art-direction.md` are large: read the section you need.
- Use agents for the grunt work: searches, file reads, log scans and render-and-measure loops (run clip, report `[contact]`/lint numbers) go to a cheaper subagent (`Explore`, or `model: haiku`/`sonnet`). Keep the main model for judging animation and design, and for deciding what to change. Give agents exact questions and ask for a short answer; skip them for work that takes one or two tool calls.
- Character models are cached in `/mnt/project-files/art/models_anim_ready/characters_unzipped/` (josuke, dio; `characters_shoulderfix/` is the same plus PR 56's shoulder arms, use `cloud_setup.sh shoulderfix=1`). `cloud_setup.sh` copies them; never re-stage from the PC unless a model changed.
- Don't re-run what didn't change: no test/lint/render repeats when no file changed. After a failure, re-run only the failing tests or the one move.
- Batch independent tool calls in one turn. Keep replies short: result first, no replaying the work.
- Clip renders cost 20-40 s each; try the `compat` renderer first and use `renderer=forward` only for glow/HDR FX.
- Render only on approval: send numbers and one still first; film the clip once the diagnosis is right (rendering is the costliest step). Lint is a gate: a move doesn't reach Elijah while the checker flags anything unexplained.
- Cheap models for routine threads (setup, PR merges, releases, lint runs): Sonnet or Haiku. Opus stays for animation and design judgment.
- Cap replies at about 10 lines and link files instead of describing them.
- Keep one topic in one thread and resolve finished threads; each new thread re-reads the repo and memory. Merge approved PRs promptly so stacked branches don't need rebases and retests. Elijah can approve in batches ("OK to all three").
- Follow-up (not built): a shared render queue that films several moves in one Godot launch instead of one launch per clip.

## Mockup and Review Clips
Film moves with one command instead of writing a one-off recorder:
`tools/clip.sh move=heavy a=josuke b=dio react=block name=heavy_block`
- Writes `<name>_full_speed.mp4` (60 fps), `<name>_half_speed.mp4` and `<name>_storyboard.png` (labelled key frames + phase timeline) to `/mnt/project-files/art/previews/clips/` (`to=` changes it). About 20-40 s per clip on the cloud CPU.
- `move=` any game move (`jab`, `jabs`, `heavy`, `hamon_strike`, `hamon_special`, `dash_jab`, `knee`, `barrage`, `dash_barrage`, `clash`, `dash`), comma-chained, with frame data from `data/combat/`. `react=` hit, block, perfect, dash or none.
- A move the game can't play yet: extend `tools/clip_move.gd` (keyframe tracks over the stance, see `tools/clip_moves/grab.gd`) and pass `move=res://tools/clip_moves/<name>.gd`.
- `renderer=forward` for glow/HDR effects (slower). Needs pack models with parts; the script copies them from the project's models_anim_ready folder.
- Review the storyboard first (one image); open the video only when motion between key frames is in question.
- Contact-point check, for every move you add or change: `tools/clip.sh` prints a `[contact]` line per hit (striking limb height vs the victim's neck and waist). The move's `hit_zones` tag in `data/combat/` must match it (head: at the chin or higher, within ~10 cm of the neck joint; chest: the rest of the way down to about halfway between neck and waist; gut: from there to ~15 cm below the waist). If they disagree, re-aim the strike (`aim_head_pose` / `aim_gut_pose`) or fix the tag, never leave a flinch that doesn't match where the hit lands. Put the numbers in the PR.

## Output Preferences
- Short summaries: what changed, how to test it, what to try in-game
- Ask me before adding new systems, packages or addons
- Flag anything I must do by hand in the editor (importing art, input mapping checks)

## Boundaries
- Treat `assets/` source files as mine: import and reference them, and ask before replacing them
- Keep `project.godot` edits minimal and mention each one
- Keep secrets and personal IPs out of committed files; use `CLAUDE.local.md` for local notes and add it to `.gitignore`

## Quick Reference
- Entry scene: `scenes/main_menu.tscn`
- Arena: `scenes/arena.tscn`
- Player: `scenes/player/player.tscn`
- Stands: `scenes/stands/<stand_name>/`
- Tunables: `data/`
- Networking: `autoload/lobby.gd`
- Design decisions: `docs/game-design.md`
- Animation craft and checklist: `docs/animation-guide.md` (read it before adding or changing any pose, move, flinch or keyframe track)
- Traits and Stand Awakening spec: `docs/stand-awakening.md` (read it when touching traits, dialogue requirements, Stands or respec)
- Stand roster data: `docs/reference/stand-roster.md`; matching reference sim: `docs/reference/trait_sim/` (Python, for porting only)
- Progress log: `docs/progress.md`
- Playtest builds: `Build Playtest.bat` / `tools/build_windows.sh`, see `docs/playtest-builds.md`
