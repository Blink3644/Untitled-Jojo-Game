extends SceneTree
## Builds the player-facing changelog from the note files in changes/ and git history.
## Each note belongs to the first playtest-* release tag that contains the commit that added it
## (or to the release named by its "Release:" line). Notes newer than every tag belong to the
## build being made now.
##
## godot --headless --path . --script res://tools/make_changelog.gd -- --out=FILE [--version=TAG] [--notes=FILE]
##   --version  release tag of this build (playtest-<commit>); leave out for a local build
##   --out      changelog.json to write (goes next to the exe)
##   --notes    also write this build's notes as Markdown, for the GitHub release text
##   --title    name of a test build ("Combat animations test"); its notes are the ones not in
##              any playtest-* release yet, and its text starts "Built on Update N."
## Exits 1 if a note file can't be read, so a typo never ships silently.

const TAG_PREFIX: String = "playtest-"
const NOTES_DIR: String = "res://changes"

var _root: String = ""


func _initialize() -> void:
	var args: Dictionary = {}
	for a: String in OS.get_cmdline_user_args():
		var eq: int = a.find("=")
		if a.begins_with("--") and eq > 0:
			args[a.substr(2, eq - 2)] = a.substr(eq + 1)
	if not args.has("out"):
		printerr("make_changelog: --out=FILE is required")
		quit(2)
		return
	_root = ProjectSettings.globalize_path("res://")
	var version: String = str(args.get("version", ""))
	var test_title: String = str(args.get("title", ""))
	var result: Dictionary = build(version, test_title)
	for e: String in result.errors:
		printerr("make_changelog: ", e)
	if not result.errors.is_empty():
		quit(1)
		return
	var entries: Array = result.entries
	var f := FileAccess.open(str(args.out), FileAccess.WRITE)
	if f == null:
		printerr("make_changelog: can't write ", args.out)
		quit(1)
		return
	var current: Dictionary = result.current
	f.store_string(JSON.stringify({"format": Changelog.FORMAT_VERSION,
		"build": {"version": version, "title": str(current.get("title", ""))}, "entries": entries}, "\t"))
	f.close()
	if args.has("notes"):
		var n := FileAccess.open(str(args.notes), FileAccess.WRITE)
		if n != null:
			var md: String = Changelog.to_markdown(current)
			if not test_title.is_empty():
				md = "Built on %s.\n\n%s" % [result.base, md]
			n.store_string(md)
			n.close()
	if current.get("items", []).is_empty():
		print("make_changelog: WARNING no notes for this build. Add a file in changes/ (see changes/README.md).")
	print("make_changelog: %d updates, %d notes in %s" % [entries.size(), current.get("items", []).size(), current.get("title", "")])
	quit(0)


## Returns {"entries": newest-first non-empty entries, "current": this build's entry, "errors": [...]}
func build(version: String, test_title: String = "") -> Dictionary:
	var errors: PackedStringArray = []
	var tags: PackedStringArray = []
	for t: String in _git(["tag", "--list", TAG_PREFIX + "*", "--sort=committerdate"]).split("\n", false):
		tags.append(t.strip_edges())
	# This build is a release that isn't tagged yet, or an untagged local build at the end.
	var current_key: String = version if not version.is_empty() else ""
	if current_key.is_empty() or not tags.has(current_key):
		tags.append(current_key)
	var buckets: Dictionary = {}
	for t: String in tags:
		buckets[t] = []

	var added_in: Dictionary = _note_add_commits()
	var contained_cache: Dictionary = {}
	var files: PackedStringArray = DirAccess.get_files_at(NOTES_DIR)
	files.sort()
	for file: String in files:
		if not file.ends_with(".md") or file.to_lower() == "readme.md":
			continue
		var note: Dictionary = Changelog.parse_note(FileAccess.get_file_as_string(NOTES_DIR.path_join(file)))
		for e: String in note.errors:
			errors.append("changes/%s: %s" % [file, e])
		var target: String = str(note.release)
		if not target.is_empty() and not buckets.has(target):
			# Usually just tags this clone hasn't fetched (git fetch --tags); release builds fetch them.
			print("make_changelog: WARNING skipping changes/%s: no tag %s here" % [file, target])
			continue
		if target.is_empty():
			target = current_key
			var best: int = tags.size()
			for commit: String in added_in.get("changes/" + file, []):
				if not contained_cache.has(commit):
					contained_cache[commit] = _first_tag_containing(commit, tags)
				var first: String = contained_cache[commit]
				if not first.is_empty() and tags.find(first) < best:
					best = tags.find(first)
					target = first
		(buckets[target] as Array).append_array(note["items"])

	var entries: Array[Dictionary] = []
	var current: Dictionary = {}
	for i: int in tags.size():
		var t: String = tags[i]
		var items: Array = buckets[t]
		items.sort_custom(func(a: Dictionary, b: Dictionary) -> bool:
			return Changelog.KINDS.find(a.kind) < Changelog.KINDS.find(b.kind))
		var entry: Dictionary = {
			"version": t,
			"title": test_title if t == current_key and not test_title.is_empty() \
				else ("Update %d" % (i + 1) if not t.is_empty() else Changelog.UNRELEASED_TITLE),
			"date": _tag_date(t),
			"items": items,
		}
		if t == current_key:
			current = entry
		if not items.is_empty():
			entries.push_front(entry)
	# A test build is "built on" the newest main release before it.
	var base: String = "Update %d" % (tags.size() - 1) if tags.size() > 1 else "the first release"
	return {"entries": entries, "current": current, "errors": errors, "base": base}


## path -> hashes of the commits that added it (merge commits included), for every file under changes/.
func _note_add_commits() -> Dictionary:
	var out: Dictionary = {}
	var commit: String = ""
	# -m also diffs merge commits against each parent: a note written inside a merge commit
	# ("merge main; add notes") is otherwise invisible, and lands in whatever build is made next.
	# Every candidate is kept; build() takes the one in the earliest release.
	for line: String in _git(["log", "-m", "--diff-filter=A", "--format=@%H", "--name-only", "--", "changes/"]).split("\n", false):
		line = line.strip_edges()
		if line.begins_with("@"):
			commit = line.substr(1)
		elif not line.is_empty():
			# Array, not PackedStringArray: packed arrays are copied on read, so appends would be lost.
			var list: Array = out.get_or_add(line, [])
			if not list.has(commit):
				list.append(commit)
	return out


## The earliest tag (in `order`) whose history has `commit`, or "".
func _first_tag_containing(commit: String, order: PackedStringArray) -> String:
	var containing: PackedStringArray = _git(["tag", "--list", TAG_PREFIX + "*", "--contains", commit]).split("\n", false)
	for t: String in order:
		if not t.is_empty() and containing.has(t):
			return t
	return ""


func _tag_date(tag: String) -> String:
	if tag.is_empty() or _git(["tag", "--list", tag]).strip_edges().is_empty():
		return Time.get_date_string_from_system()
	return _git(["log", "-1", "--format=%cs", tag]).strip_edges()


func _git(git_args: Array) -> String:
	var output: Array = []
	var full: PackedStringArray = ["-C", _root]
	full.append_array(git_args)
	var code: int = OS.execute("git", full, output, true)
	if code != 0:
		printerr("make_changelog: git %s failed: %s" % [" ".join(git_args), "".join(output)])
		return ""
	return "".join(output)
