# What's new notes

Every change a player could notice gets a note file here. The release build turns them
into the in-game "What's new" card and the GitHub release text (`tools/make_changelog.gd`).

- One file per PR, named after the change: `changes/dummy-respawn.md`. New files never clash.
- One line per item, starting with `New:`, `Changed:` or `Fixed:`.
- Write for the player, not the code: what they'll see or feel, in one plain sentence.
  Good: `Fixed: Perfect blocks flash gold again.` Not: `Fixed: deflect_fx tint uses parry_style`.
- No note for changes players can't see (tests, tools, docs, refactors).
- Leave the file in place after a release. The build works out which release each note
  belongs to from git (the first `playtest-*` tag that contains the commit that added it).
- `Release: playtest-<commit>` pins a note to an older release (only used for the backfill).
- Lines starting with `#` are comments.
