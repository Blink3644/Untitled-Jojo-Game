# Playtest builds

A playtest build is a zip with `StandGame.exe` (the game, one file), `StandGame.console.exe` (same game with a log window), `HOW TO PLAY.txt` and `version.txt`. Friends unzip it and double-click the exe. No Godot, no git.

## Make one

**On Windows (Elijah's PC):** double-click `Build Playtest.bat` in the project folder. It finds Godot 4.8 (winget install, `godot` on PATH, or `$env:GODOT`), downloads the 4.8 export templates the first time (about 1.3 GB), runs the tests, exports, and opens `build\` with `StandGame-<commit>.zip` in it.

**On Linux / in the cloud:** `tools/build_windows.sh --godot /path/to/Godot_v4.8-stable_linux.x86_64`. Install the templates first: unzip the `windows_*_x86_64*.exe` files and `version.txt` from the 4.8 `.tpz` into `~/.local/share/godot/export_templates/4.8.stable/`.

Both scripts use the "Windows Desktop" preset in `export_presets.cfg` (committed; it holds no secrets). The pck is embedded in the exe. `docs/`, `tests/`, `tools/`, `build/` and `character_pack/` never go into the game.

## Publish to friends (GitHub Releases)

The repo is private, so friends need to be added as collaborators (repo Settings > Collaborators, read access is enough) before they can download a release.

- **Without the character pack (from anywhere):** push a tag named `playtest-<something>`. The "Playtest release" GitHub Action builds the zip on Linux and publishes it as a prerelease. Example: `git tag playtest-2026-12-14` then `git push origin playtest-2026-12-14`.
- **With the character pack (from Elijah's PC):** commit first, then run `Build Playtest.bat -Release`. It builds locally, pushes the branch and runs `gh release create playtest-<commit>` with the zip. The pack never goes into git, only into the release zip.

## What's new (changelog)

Every change a player could notice adds a note file in `changes/` (format in `changes/README.md`). The build runs `tools/make_changelog.gd`, which sorts the notes into releases using git: a note belongs to the first `playtest-*` tag that contains the commit that added it, and notes newer than every tag belong to the build being made. It writes `changelog.json` next to the exe (like `version.txt`) and `build/release_notes.md`, which `-Release` and the Action use as the GitHub release text. Releases are numbered by tag order ("Update 8"); the hover tip shows the tag. A note line with no `New:`/`Changed:`/`Fixed:` stops the build (and fails a test), so typos never ship.

In the game: the first launch of a new release shows a "What's new" card with every update since the version the player last saw (`last_seen_version` in `user://menu.cfg`). Brand new players and local builds skip the pop-up. The main menu corner and the Esc menu have an "Update 8 · What's new" link to the full history. Builds without `changelog.json` (the editor) show no link. Dev: `--menu-demo=2:whatsnew` opens it in a match.

## Auto-update

On launch an exported build asks GitHub for the newest `playtest-*` release (`autoload/updater.gd`). If its tag differs from this build's `version.txt`, it downloads the zip, unpacks it into `_update/` next to the exe, renames the running `StandGame.exe` / `StandGame.console.exe` to `*.old.exe` (Windows lets you rename a running exe but not overwrite it), copies the new files over, starts the new exe and quits. The next launch deletes the `.old.exe` files. Files the zip doesn't contain, like a pack the friend already had, are left alone.

- Works without login only while the repo is public. A private repo needs a GitHub token in `user://update.cfg` (`[github]` then `token="..."`).
- Only builds made for a release update themselves: `-Release` and the Action write the release tag into `version.txt`. Local builds write the commit and never update, so they can't be replaced by an older release. Skipped in the editor, headless and `--host`/`--join` runs.
- The same tag is never installed twice in a row (`user://update_state.cfg`). On a failed copy the old exes are restored.
- If the last run crashed, the crash-report question comes first, because updating restarts the game.

## Crash reports

`autoload/crash_reporter.gd` writes `user://running.lock` at startup, rewrites it every second from a background thread (pid + counter, a heartbeat) and deletes it on a clean exit. The game also starts a hidden copy of its own exe as a watcher (`--headless -- --crash-watch=<pid>`, logs to `user://logs/crash_helper.log`). When the heartbeat stops for 5 checks and the lock is still there, the watcher opens a small "The game crashed" window (`-- --crash-popup`) with a note box, so the report goes out right after the crash with that run's `user://logs/godot.log`. Ending the game in Task Manager also counts as a crash; a frozen game doesn't (the heartbeat thread keeps going). `--test-crash-watch` turns this on when running from the editor binary. Fallback when no watcher ran: if the lock is still there on the next launch, the menu asks whether to send the previous run's log (Godot's newest rotated `user://logs/godot*.log`). Reports go to the feedback relay (`tools/feedback_relay/`, see its README), which opens a GitHub issue; the relay holds the GitHub token, so none is in the game. Set `RELAY_URL` in `autoload/crash_reporter.gd` after deploying it (the URL is public and safe to commit), or override it with `crash_report.cfg` (`[report]` then `relay_url="https://..."`) next to the exe. Every report is saved to `user://feedback/` before sending, so a failed send never loses it. The in-match menu's Feedback button sends a note (plus this run's log if ticked) the same way. If there is no relay or the send fails, Send opens a prefilled GitHub issue and copies the full log to the clipboard. `project.godot` sets `flush_stdout_on_print` so the log survives a hard crash.

## Local character pack

Canon-named models and names stay on Elijah's PC and are never committed. They ride along in the zip instead:

- The pack must contain a `CREDITS.md` with each model's author and license, or the build stops (CC-BY requires credit).
- Put them in `character_pack/` at the project root (gitignored), or pass `-Pack C:\some\folder` / `--pack DIR`. `-NoPack` / `--no-pack` builds without it.
- The layout mirrors `user://`: `character_pack/characters/<id>.vox`, `<id>.json`, `<id>_head.vox`, `<id>_parts/`. The build script adds a `.gdignore` inside it so the editor doesn't import it, and leaves that file out of the zip.
- The build copies the folder next to the exe. At runtime `CharacterPack.resolve("characters/<id>.vox")` (`scripts/core/character_pack.gd`) returns the file's absolute OS path (read it with FileAccess, or `GLTFDocument.append_from_file` for .glb, not `load()`), or "" if the pack or file is missing. In the editor it always returns "", so the editor keeps reading `user://characters/`.
- Still to do when the character model loader merges (PR 6): make `CharacterModel` try `CharacterPack.resolve()` before `user://` and `res://`. The log prints `[pack] using local character pack at ...` when a pack is found.

## Test builds (Versions card)

- Publish a branch as a named test build: `tools\build_windows.ps1 -Test "Combat animations test"` (implies `-Release`). Tag `test-<slug>-<commit>` (`test-combat-animations-ab12cd3`), release title = the name, release text starts "Built on Update N." then the notes. The first note line is the card's one-line description, so put the headline note first.
- Players open **Versions** in the main menu corner and press Play: the game downloads that build and restarts into it. Main-release players are never moved onto a test; a test build follows the newest release of the same test. When every release of a test is deleted, its players move back to the main release on next launch.
- The branch must contain this switcher (merge main into it first), or the test build won't show its name or let players switch back.
- End a test: delete its releases (`gh release delete <tag> --repo Blink3644/untitled-jojo-game`). Builds older than the switcher only read playtest-* releases, so they never see tests.
- Main releases are titled "Update N" now (from the changelog), not "Playtest <commit>".

## Menu

- Shows your Tailscale IP (100.64.0.0/10) with a Copy button, or your LAN IP if Tailscale is off. Re-checked when the window regains focus. The host's HUD also shows it while hosting.
- Remembers your name and the last IP you joined in `user://menu.cfg` (versioned). Command-line `--host` / `--join` runs don't overwrite it.
- Enter in the IP box joins.

## Replay clips (F8)
- F8 (controller: Share) saves the last 15 s to `%APPDATA%\Godot\app_userdata\Untitled JoJo Game\clips\<date_time>\`: `replay.avi` (960x540 Motion-JPEG, 30 fps), `game.log`, `fighters.txt` (every fighter every tick: position, action, frame, hp, stamina, stun, Hamon) and `info.txt` (build, GPU, pings, how video frames line up with the log's `t=` clock). The newest 20 clips are kept.
- Cost: the GPU shrinks the screen into a small SubViewport, the copy back is async (`texture_get_data_async`), and JPEG runs on worker threads (~4 ms a frame on a slow cloud CPU, skipped if they fall behind). Main thread ~0.1 ms a frame. `--no-replay` turns it off.
- Off in Safe Mode (OpenGL has no RenderingDevice); F8 then says so.
- Dev: `--clip-test=S` saves a clip after S seconds and quits.

## Gotchas

- Windows SmartScreen warns about the unsigned exe: More info > Run anyway.
- The host's first Host press triggers a Windows Firewall prompt. Allow both Private and Public, since Tailscale's adapter often counts as public.
- Both players need the same build. Downloaded builds (playtest-*/test-*) must match exactly; the client is offered "Switch and join". Anything else (a local build, the editor, a cloud test run) must run the same game files: the join sends a network fingerprint, a hash of `project.godot`, `autoload/`, `scripts/`, `data/` and `scenes/` (`scripts/net/net_fingerprint.gd`). From source it is computed at start; the build scripts bake it into the export as `res://net_fingerprint.txt` (`tools/write_net_fingerprint.gd`) because exported scripts are binary tokens. A changed tuning value is enough to refuse a join, which is the point: the fight is predicted on both sides.
- Building inside OneDrive syncs about 140 MB of `build\` output each time. Pause OneDrive or exclude the folder if that's a problem.
- Release builds don't flush stdout, so headless smoke tests should end with `--quit-after N` rather than `timeout` to see their logs.
