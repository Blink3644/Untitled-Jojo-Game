class_name Changelog
extends RefCounted
## The player-facing changelog ("What's new").
##
## Source: one note file per change in res://changes/ (see changes/README.md), lines like
## "New: ...", "Changed: ...", "Fixed: ...". At build time tools/make_changelog.gd groups the
## notes into releases using git and writes changelog.json next to the exe (like version.txt).
## The game reads that file; entries are newest first:
## {"version": "playtest-abc1234", "title": "Update 8", "date": "2026-12-16",
##  "items": [{"kind": "new" | "changed" | "fixed", "text": "..."}]}

const FILE_NAME: String = "changelog.json"
const FORMAT_VERSION: int = 1
const KINDS: PackedStringArray = ["new", "changed", "fixed"]
## Name of the entry for a build that isn't a release yet (local and dev builds).
const UNRELEASED_TITLE: String = "This build"


## Parses one note file. Returns {"release": tag or "", "items": [{kind, text}], "errors": [..]}.
## "Release: playtest-x" pins old notes to a past release; "#" lines are comments.
static func parse_note(text: String) -> Dictionary:
	var items: Array[Dictionary] = []
	var errors: PackedStringArray = []
	var release: String = ""
	for raw: String in text.split("\n"):
		var line: String = raw.strip_edges()
		if line.is_empty() or line.begins_with("#"):
			continue
		var colon: int = line.find(":")
		var key: String = line.substr(0, colon).strip_edges().to_lower() if colon > 0 else ""
		var rest: String = line.substr(colon + 1).strip_edges() if colon > 0 else ""
		if key == "release":
			release = rest
		elif key in KINDS and not rest.is_empty():
			items.append({"kind": key, "text": rest})
		else:
			errors.append("Expected \"New:\", \"Changed:\" or \"Fixed:\" at the start of: %s" % line)
	return {"release": release, "items": items, "errors": errors}


## Reads changelog.json. Returns [] when it's missing or unreadable.
static func load_entries(path: String = default_path()) -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	if not FileAccess.file_exists(path):
		return out
	var parsed: Variant = JSON.parse_string(FileAccess.get_file_as_string(path))
	if not parsed is Dictionary or int((parsed as Dictionary).get("format", 0)) != FORMAT_VERSION:
		return out
	for e: Variant in (parsed as Dictionary).get("entries", []):
		if e is Dictionary and not (e as Dictionary).get("items", []).is_empty():
			out.append(e)
	return out


## This build's name: "Update 8", "Combat animations test", or "" for local builds.
## Written by tools/make_changelog.gd into changelog.json ("build": {"version", "title"}).
static func build_title(path: String = default_path()) -> String:
	if not FileAccess.file_exists(path):
		return ""
	var parsed: Variant = JSON.parse_string(FileAccess.get_file_as_string(path))
	if not parsed is Dictionary:
		return ""
	var b: Variant = (parsed as Dictionary).get("build", {})
	if b is Dictionary and str((b as Dictionary).get("version", "")) == build_version():
		return str((b as Dictionary).get("title", ""))
	return ""


## This build's version.txt (same as CrashReporter.build_version(), usable without autoloads).
static func build_version() -> String:
	var path: String = OS.get_executable_path().get_base_dir().path_join("version.txt")
	return FileAccess.get_file_as_string(path).strip_edges() if FileAccess.file_exists(path) else "dev"


static func default_path() -> String:
	return OS.get_executable_path().get_base_dir().path_join(FILE_NAME)


## The entries a player hasn't seen: everything newer than `last_seen`. If `last_seen` isn't
## in the list (first run with a changelog, or a very old build), only the newest entry.
static func unseen(entries: Array[Dictionary], last_seen: String) -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	for e: Dictionary in entries:
		if str(e.get("version", "")) == last_seen:
			return out
		out.append(e)
	return out.slice(0, 1)


## "Jan 5" from "2026-01-05"; the raw text if it doesn't look like a date.
static func short_date(iso: String) -> String:
	var parts: PackedStringArray = iso.split("-")
	if parts.size() != 3 or not parts[1].is_valid_int() or not parts[2].is_valid_int():
		return iso
	var months: PackedStringArray = ["Jan", "Feb", "Mar", "Apr", "May", "Jun", "Jul", "Aug", "Sep", "Oct", "Nov", "Dec"]
	var m: int = clampi(parts[1].to_int(), 1, 12)
	return "%s %d" % [months[m - 1], parts[2].to_int()]


## Release notes text for GitHub: one line per item, grouped New / Changed / Fixed.
static func to_markdown(entry: Dictionary) -> String:
	var lines: PackedStringArray = []
	for kind: String in KINDS:
		var heading_done: bool = false
		for item: Dictionary in entry.get("items", []):
			if item.get("kind", "") != kind:
				continue
			if not heading_done:
				if not lines.is_empty():
					lines.append("")
				lines.append("**%s**" % kind.capitalize())
				heading_done = true
			lines.append("- %s" % item.get("text", ""))
	return "\n".join(lines)
